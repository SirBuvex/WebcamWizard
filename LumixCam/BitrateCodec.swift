import CoreGraphics
import CoreImage
import Foundation

// MARK: - Low bitrate (since 1.7.12)

/// What a video call encoder does when it gets too little bitrate – no datamosh: keyframes come
/// and the encoder always predicts from what the receiver really decoded (closed loop). Written
/// from scratch on the CPU (no shaders), on the same building blocks as `CodecMosh`:
///
/// 1. The live picture is scaled to the working resolution the bitrate allows (encoders send
///    a smaller picture when the rate is low: 576 … 180 lines, switched at a keyframe).
/// 2. Keyframe (every 2–3 s, and when the resolution changes): every 8×8 block is coded from
///    nothing – at a low rate only its mean or four 4×4 means (macroblocks, flat areas).
/// 3. Delta frames: motion per 16×16 macroblock against the *decoded* last picture, then per
///    8×8 block the cheapest of skip / mean / four means / every pixel (rate–distortion with a
///    Lagrange factor λ). Skipped blocks keep their old content (washed-out, stale areas), moving
///    edges get only coarse corrections (smear, blocks), static areas get sharper frame by frame.
/// 4. Rate control: a budget per frame from the bitrate and a buffer. A keyframe costs a lot, the
///    following delta frames have to save (keyframe pumping: blurry, then sharper again).
/// 5. Output: lightly deblocked and scaled up bilinearly.
final class LowBitrateCodec {
    static let minKbps = 50.0, maxKbps = 3000.0
    /// Working heights (lines) the encoder steps through.
    static let tiers: [Int] = [576, 432, 360, 288, 216, 180]
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Bitrate for a slider position (strength) 0 … 1: 3 Mbit/s … 50 kbit/s, logarithmic.
    static func kbps(strength s: Double) -> Double { maxKbps * pow(minKbps / maxKbps, min(max(s, 0), 1)) }
    /// Inverse of `kbps(strength:)`.
    static func strength(kbps k: Double) -> Double {
        min(max(log(min(max(k, minKbps), maxKbps) / maxKbps) / log(minKbps / maxKbps), 0), 1)
    }

    /// "50 kbit/s", "380 kbit/s", "1,2 Mbit/s".
    static func label(kbps k: Double) -> String {
        if k >= 995 { return (k / 1000).formatted(.number.precision(.fractionLength(1))) + " Mbit/s" }
        let step = k < 100 ? 5.0 : 10.0
        return "\(Int((k / step).rounded() * step)) kbit/s"
    }

    /// Bitrate a call on a weak line sends at a picture height (lines): about 800 kbit/s at
    /// 720 lines, 260 kbit/s at 360, 60 kbit/s at 144 ("Schlechte Auflösung").
    static func kbps(height h: Double) -> Double { 800 * pow(max(h, 16) / 720, 1.6) }

    /// Working height for a bitrate (nearest tier of 180 · (kbps/50)^0.42).
    static func tierHeight(kbps k: Double) -> Int {
        let h = 180 * pow(max(k, minKbps) / minKbps, 0.42)
        return tiers.min { abs(Double($0) - h) < abs(Double($1) - h) } ?? 360
    }

    let rect: CGRect
    private(set) var width = 0, height = 0
    private var recon: [UInt8] = []
    private var current: [UInt8] = []
    private var predicted: [UInt8] = []
    private var lumaRef: [UInt8] = [], lumaCur: [UInt8] = []
    private var vectors: [(Int, Int)] = []
    /// Scratch of the block coder (see `encode`).
    private let scratch = UnsafeMutablePointer<Int32>.allocate(capacity: 400 * LowBitrateCodec.stripes)
    /// Stripes the block coder runs in parallel.
    static let stripes = 4
    private var rng: SplitMix64
    private var lambda = 120.0
    private var buffer = 0.0
    private var lastBudget = 0.0
    private var nextKeyframe = 0.0
    private var started = false
    /// Last frame was a keyframe; bits spent last frame (diagnostics, tests, renders).
    private(set) var lastWasKeyframe = false
    private(set) var lastBits = 0.0
    private(set) var keyframes = 0

    /// How much more a real codec (transform, entropy coding) gets out of a bit than this model.
    static let efficiency = 5.0

    init(rect: CGRect, seed: UInt64) {
        self.rect = rect
        rng = SplitMix64(seed: seed ^ 0xB17_0000_0000_0001)
    }

    /// The live picture `b` (covers `rect`) at `kbps` (≈ 30 frames a second). `height`: working
    /// height fixed by the caller ("Schlechte Auflösung": the rung, any value), else from the rate.
    func frame(_ b: CIImage, kbps: Double, now: Double, height fixed: Int? = nil) -> CIImage {
        let k = min(max(kbps, Self.minKbps * 0.5), Self.maxKbps * 1.5)
        let wantH = min(fixed.map { max($0 / 2 * 2, 16) } ?? Self.tierHeight(kbps: k), Int(rect.height))
        let wantTier = Self.tiers.firstIndex(of: wantH)
        let haveTier = Self.tiers.firstIndex(of: height)
        // A new resolution needs a keyframe: at the next one, or at once when far off.
        var keyframe = !started || now >= nextKeyframe || now < nextKeyframe - 4
        if wantH != height, fixed != nil || keyframe || wantTier == nil || haveTier == nil || abs(wantTier! - haveTier!) >= 2 {
            resize(height: wantH)
            keyframe = true
        }
        guard CodecMosh.render(b, rect, scale: 1, width: width, height: height, into: &current) else { return output(quantizer: 8) }
        let budget = k * 1000 / 30 * Self.efficiency
        if lastBudget > 0, abs(budget / lastBudget - 1) > 0.02 {
            // The rate changed: λ jumps with it (else the rate control lags behind for seconds).
            lambda *= pow(lastBudget / budget, 1.1)
        }
        lastBudget = budget
        if !started { lambda = Self.initialLambda(bitsPerPixel: budget / Double(width * height)) }
        let bits: Double
        if keyframe {
            predicted.withUnsafeMutableBufferPointer { p in p.update(repeating: 128) }
            bits = encode(lambda: lambda * 0.35, intra: true)
            nextKeyframe = now + 2 + rng.unit()
            keyframes += 1
        } else {
            CodecMosh.luma(current, width, height, into: &lumaCur)
            CodecMosh.luma(recon, width, height, into: &lumaRef)
            estimateMotion()
            compensate()
            bits = encode(lambda: lambda, intra: false)
            // Rate control: aim at the budget minus a part of the buffer (a keyframe overspent it).
            let target = max(budget - 0.12 * buffer, budget * 0.25)
            lambda *= min(max(pow(bits / max(target, 1), 0.8), 0.5), 2.2)
        }
        lambda = min(max(lambda, 0.3), 2e6)
        buffer = max(buffer + bits - budget, -2 * budget)
        lastBits = bits
        lastWasKeyframe = keyframe
        started = true
        return output(quantizer: Self.quantizer(lambda))
    }

    private static func initialLambda(bitsPerPixel bpp: Double) -> Double {
        min(max(6 * pow(1 / max(bpp, 0.001), 1.6), 0.3), 2e6)
    }

    /// Quantiser step (8-bit levels) that goes with λ (as in H.264, λ ∝ step²).
    static func quantizer(_ lambda: Double) -> Double { min(max(1.1 * sqrt(lambda), 1), 96) }

    private func resize(height h: Int) {
        let aspect = rect.width / max(rect.height, 1)
        height = max(h, 16)
        width = max(Int((Double(height) * aspect / 2).rounded()) * 2, 16)
        let n = width * height * 4
        recon = [UInt8](repeating: 128, count: n)
        current = [UInt8](repeating: 0, count: n)
        predicted = [UInt8](repeating: 128, count: n)
        lumaRef = []; lumaCur = []
        buffer = 0
    }

    private func output(quantizer q: Double) -> CIImage {
        guard width > 0 else { return CIImage.empty() }
        let img = CIImage(bitmapData: Data(recon), bytesPerRow: width * 4, size: CGSize(width: width, height: height),
                          format: .BGRA8, colorSpace: Self.space)
        // Deblocking: the coarser the quantiser, the more the block edges are smoothed.
        let radius = min(0.2 + q / 50, 0.75)
        let small = img.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        return small.transformed(by: CGAffineTransform(scaleX: rect.width / CGFloat(width), y: rect.height / CGFloat(height))
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
            .cropped(to: rect)
    }

    // MARK: Motion

    private var mbX: Int { (width + 15) / 16 }
    private var mbY: Int { (height + 15) / 16 }

    /// Three-step search (±7 luma px = ±14 working px) per 16×16 macroblock on the half-size luma
    /// against the decoded reference, zero vector preferred.
    private func estimateMotion() {
        let lw = width / 2, lh = height / 2, lb = 8
        let bx = mbX, by = mbY
        if vectors.count != bx * by { vectors = Array(repeating: (0, 0), count: bx * by) }
        guard lumaCur.count == lw * lh, lumaRef.count == lw * lh else { return }
        lumaCur.withUnsafeBufferPointer { cur in
            lumaRef.withUnsafeBufferPointer { ref in
                func sad(_ x0: Int, _ y0: Int, _ dx: Int, _ dy: Int, _ limit: Int) -> Int {
                    var s = 0
                    for y in y0 ..< min(y0 + lb, lh) {
                        let ry = min(max(y + dy, 0), lh - 1)
                        let c = y * lw, rr = ry * lw
                        for x in x0 ..< min(x0 + lb, lw) {
                            let rx = min(max(x + dx, 0), lw - 1)
                            s += abs(Int(cur[c + x]) - Int(ref[rr + rx]))
                        }
                        if s >= limit { return s }
                    }
                    return s
                }
                for j in 0 ..< by {
                    for i in 0 ..< bx {
                        let x0 = i * lb, y0 = j * lb
                        guard x0 < lw, y0 < lh else { vectors[j * bx + i] = (0, 0); continue }
                        var bestSad = sad(x0, y0, 0, 0, .max) - lb * lb
                        var cx = 0, cy = 0
                        if bestSad > 0 {
                            for step in [4, 2, 1] {
                                var nx = cx, ny = cy
                                for dy in [-step, 0, step] {
                                    for dx in [-step, 0, step] where dx != 0 || dy != 0 {
                                        let s = sad(x0, y0, cx + dx, cy + dy, bestSad)
                                        if s < bestSad { bestSad = s; nx = cx + dx; ny = cy + dy }
                                    }
                                }
                                cx = nx; cy = ny
                            }
                        }
                        vectors[j * bx + i] = (cx * 2, cy * 2)
                    }
                }
            }
        }
    }

    /// predicted ← the decoded picture with every macroblock moved by its vector.
    private func compensate() {
        let w = width, h = height, bx = mbX
        recon.withUnsafeBufferPointer { s in
            predicted.withUnsafeMutableBufferPointer { d in
                for j in 0 ..< mbY {
                    for i in 0 ..< bx {
                        let (vx, vy) = vectors[j * bx + i]
                        let x0 = i * 16, x1 = min(x0 + 16, w)
                        let inside = x0 + vx >= 0 && x1 + vx <= w
                        for y in (j * 16) ..< min(j * 16 + 16, h) {
                            let sy = min(max(y + vy, 0), h - 1)
                            let drow = y * w * 4, srow = sy * w * 4
                            if inside {
                                (d.baseAddress! + drow + x0 * 4).update(from: s.baseAddress! + srow + (x0 + vx) * 4, count: (x1 - x0) * 4)
                            } else {
                                for x in x0 ..< x1 {
                                    let sx = min(max(x + vx, 0), w - 1)
                                    let di = drow + x * 4, si = srow + sx * 4
                                    d[di] = s[si]; d[di + 1] = s[si + 1]; d[di + 2] = s[si + 2]; d[di + 3] = 255
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Coding

    /// Bits for a quantised level (in steps): about 0.6 for zero, growing with log2.
    private static let bitsTable: UnsafeMutablePointer<Double> = {
        let p = UnsafeMutablePointer<Double>.allocate(capacity: 256)
        for v in 0 ..< 256 { p[v] = v == 0 ? 0.6 : 3 + 2 * log2(Double(v) + 1) }
        return p
    }()

    @inline(__always) private static func coefBits(_ v: Int32) -> Double { bitsTable[Int(min(abs(v), 255))] }

    @inline(__always) private static func clamp(_ v: Int32) -> UInt8 { UInt8(truncatingIfNeeded: min(max(v, 0), 255)) }

    @inline(__always) private static func quant(_ v: Int32, _ step: Int32, deadZone: Int32) -> Int32 {
        let a = abs(v)
        if a * 2 < step + deadZone { return 0 }
        let l = (a + step / 2) / step
        return v < 0 ? -l : l
    }

    /// Codes every 8×8 block of `current` against `predicted` and writes the decoded picture into
    /// `recon`: per block the cheapest of skip (delta frames only), its mean, four 4×4 means, or
    /// every pixel, by squared error + λ · bits. Returns the model bits spent.
    private func encode(lambda: Double, intra: Bool) -> Double {
        let w = width, h = height
        let q = Self.quantizer(lambda)
        // Means get a finer step (like DC coefficients), else whole areas drift in colour.
        let qFull = Int32(q.rounded())
        let qMean = Int32(min(max((q * (intra ? 0.3 : 0.5)).rounded(), 1), intra ? 6 : 10))
        let qCell = Int32(min(max((q * 0.7).rounded(), 1), 16))
        let dz = Int32((Double(qFull) * (intra ? 0.33 : 0.6)).rounded())
        let dzMean = intra ? 0 : qMean, dzCell = intra ? 0 : qCell
        let inv = Int32((65536 + Int(qFull) - 1) / Int(qFull))
        // Motion vectors: a few bits per moving macroblock.
        let mv = intra ? 0 : vectors.reduce(0) { $0 + (($1.0 != 0 || $1.1 != 0) ? 9 : 0.5) }
        // Stripes of block rows in parallel (every block only reads `current`/`predicted` and
        // writes its own pixels of `recon`).
        let blockRows = (h + 7) / 8
        let stripes = min(Self.stripes, blockRows)
        let spent = UnsafeMutablePointer<Double>.allocate(capacity: stripes)
        defer { spent.deallocate() }
        current.withUnsafeBufferPointer { curB in
            predicted.withUnsafeBufferPointer { predB in
                recon.withUnsafeMutableBufferPointer { outB in
                    let cur = curB.baseAddress!, pred = predB.baseAddress!, out = outB.baseAddress!
                    DispatchQueue.concurrentPerform(iterations: stripes) { stripe in
                    // Scratch: differences (3 × 64), quantised pixels (3 × 64), means (3), cell means (3 × 4).
                    let d = scratch + stripe * 400
                    let lv = d + 192
                    let mean = d + 384
                    let cell = d + 388
                    var total = 0.0
                    let r0 = blockRows * stripe / stripes, r1 = blockRows * (stripe + 1) / stripes
                    for by in stride(from: r0 * 8, to: r1 * 8, by: 8) {
                        let y1 = min(by + 8, h), bh = y1 - by
                        for bx in stride(from: 0, to: w, by: 8) {
                            let x1 = min(bx + 8, w), bw = x1 - bx
                            var sse0 = 0, sse1 = 0, sse2 = 0, sse3 = 0
                            var bits1 = 1.0, bits2 = 1.0, bits3 = 1.0
                            for c in 0 ..< 3 {
                                let dc = d + c * 64, cc = cell + c * 4
                                cc[0] = 0; cc[1] = 0; cc[2] = 0; cc[3] = 0
                                var sum: Int32 = 0
                                for y in 0 ..< bh {
                                    let row = ((by + y) * w + bx) * 4 + c
                                    let half = (y >> 2) * 2
                                    for x in 0 ..< bw {
                                        let v = Int32(cur[row + x * 4]) - Int32(pred[row + x * 4])
                                        dc[y * 8 + x] = v
                                        sum += v
                                        sse0 += Int(v * v)
                                        cc[half + (x >> 2)] += v
                                    }
                                }
                                let m = Self.quant(sum / Int32(bw * bh), qMean, deadZone: dzMean)
                                bits1 += Self.coefBits(m)
                                mean[c] = m * qMean
                                for k in 0 ..< 4 {
                                    let cw = (k & 1) == 0 ? min(bw, 4) : max(bw - 4, 0)
                                    let ch = k < 2 ? min(bh, 4) : max(bh - 4, 0)
                                    let n = Int32(cw * ch)
                                    let l = n == 0 ? 0 : Self.quant(cc[k] / n, qCell, deadZone: dzCell)
                                    bits2 += Self.coefBits(l)
                                    cc[k] = l * qCell
                                }
                                let mv = mean[c]
                                let lc = lv + c * 64
                                for y in 0 ..< bh {
                                    let half = (y >> 2) * 2
                                    for x in 0 ..< bw {
                                        let v = dc[y * 8 + x]
                                        let e1 = v - mv, e2 = v - cc[half + (x >> 2)]
                                        // Quantise with a reciprocal (no division per pixel).
                                        let a = abs(v)
                                        let la = a * 2 < qFull + dz ? 0 : ((a + qFull / 2) * inv) >> 16
                                        let l = v < 0 ? -la : la
                                        let e3 = v - l * qFull
                                        lc[y * 8 + x] = l * qFull
                                        sse1 += Int(e1 * e1); sse2 += Int(e2 * e2); sse3 += Int(e3 * e3)
                                        bits3 += Self.coefBits(l)
                                    }
                                }
                            }
                            let j0 = intra ? Double.infinity : Double(sse0) + lambda
                            let j1 = Double(sse1) + lambda * bits1
                            let j2 = Double(sse2) + lambda * bits2
                            let j3 = Double(sse3) + lambda * bits3
                            var mode = 0, best = j0, cost = 1.0
                            if j1 < best { mode = 1; best = j1; cost = bits1 }
                            if j2 < best { mode = 2; best = j2; cost = bits2 }
                            if j3 < best { mode = 3; cost = bits3 }
                            total += cost
                            // Decoded block = prediction + what the chosen mode sends.
                            for y in 0 ..< bh {
                                let half = (y >> 2) * 2
                                let row = ((by + y) * w + bx) * 4
                                for x in 0 ..< bw {
                                    let i = row + x * 4
                                    switch mode {
                                    case 0:
                                        out[i] = pred[i]; out[i + 1] = pred[i + 1]; out[i + 2] = pred[i + 2]
                                    case 1:
                                        for c in 0 ..< 3 { out[i + c] = Self.clamp(Int32(pred[i + c]) + mean[c]) }
                                    case 2:
                                        let k = half + (x >> 2)
                                        for c in 0 ..< 3 { out[i + c] = Self.clamp(Int32(pred[i + c]) + cell[c * 4 + k]) }
                                    default:
                                        let k = y * 8 + x
                                        for c in 0 ..< 3 { out[i + c] = Self.clamp(Int32(pred[i + c]) + lv[c * 64 + k]) }
                                    }
                                    out[i + 3] = 255
                                }
                            }
                        }
                    }
                    spent[stripe] = total
                    }
                }
            }
        }
        return (0 ..< stripes).reduce(mv) { $0 + spent[$1] }
    }

    deinit { scratch.deallocate() }
}

// MARK: - Bitrate over time

/// "Schwankend": the bitrate wanders around the set value (random walk in log scale, about
/// ×0.5 … ×1.5) and now and then breaks in for a moment (×0.1 … ×0.3 for 0.4–1.5 s).
struct BitrateDrift {
    private var rng: SplitMix64
    private var x = 0.0
    private var at: Double?
    private var dipAt = 0.0
    private var dip: (start: Double, length: Double, depth: Double)?

    init(seed: UInt64) { rng = SplitMix64(seed: seed ^ 0xD81F_7000_0000_0001) }

    /// Mean pause between two dips: 20 s (selten) … 2.5 s (oft).
    static func dipInterval(frequency f: Double) -> Double { 20 * pow(2.5 / 20, min(max(f, 0), 1)) }

    /// Factor on the set bitrate now.
    mutating func factor(frequency f: Double, now: Double) -> Double {
        let dt = min(max(now - (at ?? now), 0), 0.25)
        at = now
        // Ornstein–Uhlenbeck in ln: time constant 2.5 s, spread ≈ ±0.4.
        let z = (rng.unit() + rng.unit() + rng.unit() - 1.5) * 2
        x += -x * dt / 2.5 + 0.38 * sqrt(dt) * z
        x = min(max(x, -0.9), 0.45)
        if dipAt == 0 { dipAt = now + Self.dipInterval(frequency: f) * (0.3 + 0.7 * rng.unit()) }
        if dip == nil, now >= dipAt {
            dip = (now, 0.4 + 1.1 * rng.unit(), 0.1 + 0.2 * rng.unit())
            dipAt = now + Self.dipInterval(frequency: f) * (0.5 + rng.unit())
        }
        var d = 1.0
        if let p = dip {
            let t = now - p.start
            if t >= p.length + 0.8 {
                dip = nil
            } else if t < p.length {
                d = p.depth
            } else {
                d = exp(log(p.depth) * (1 - (t - p.length) / 0.8))
            }
        }
        return exp(x) * d
    }
}

extension LowBitrateCodec {
    /// Burst "Bitrate-Einbruch": the rate at `t` of `duration` – down within 0.2 s from `from` to
    /// 400 kbit/s (0 %) … 40 kbit/s (100 %), stays down for a while (wobbling a little), then
    /// climbs back to 3 Mbit/s (the picture gets sharper block by block).
    static func dipKbps(t: Double, duration: Double, strength s: Double, from: Double, seed: UInt64) -> Double {
        let low = 400 * pow(0.1, min(max(s, 0), 1))
        let down = min(0.2, duration * 0.1), hold = duration * 0.42
        let start = max(from, low)
        if t < down { return exp(log(start) + (log(low) - log(start)) * t / down) }
        if t < hold {
            let wobble = 1 + 0.25 * sin(t * 5.3 + Double(seed % 97)) * sin(t * 2.1)
            return low * wobble
        }
        let u = min(max((t - hold) / max(duration - hold, 0.01), 0), 1)
        let e = u * u * (3 - 2 * u)
        return exp(log(low) + (log(maxKbps) - log(low)) * e)
    }
}
