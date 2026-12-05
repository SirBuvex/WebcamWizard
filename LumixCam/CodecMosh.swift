import CoreGraphics
import CoreImage
import Foundation

// MARK: - Codec emulation for datamosh (since 1.7.11)

/// A tiny block-based video decoder whose reference is wrong – the mechanism behind real
/// datamoshing (keyframe dropped, the following delta frames decode on a stale picture).
/// Modelled on how inter-frame codecs work, written from scratch (CPU, no shaders):
///
/// 1. The live picture is scaled to at most ~960 px and read back (BGRA).
/// 2. Motion estimation like an encoder: for each 16×16 macroblock a vector from a three-step
///    block search on a half-size luma copy against the *clean* previous live picture.
/// 3. Residual = live − motion-compensated previous live (what the encoder would send),
///    quantised with a dead zone (low bitrate: small corrections are lost, errors stay).
/// 4. Decoder: reference ← clamp(motion-compensated reference + residual). The reference started
///    as a wrong picture (the hung one, grey, or an old one), so old pixels are carried along
///    the motion in hard macroblocks while the residual paints the changes on top.
/// 5. "Overdelta" (`speed` > 1): every delta frame is decoded several times – the motion and
///    the residual are applied again and again, pixels keep flowing and bloom.
/// 6. Packet loss (since 1.7.14, `loss` …): a two-state loss process (good/bad, Gilbert–Elliott)
///    loses packets every frame – in bursts, never "clean for a while". A lost packet (a run of
///    macroblocks, or whole slices) is concealed by the decoder: frozen (copied, no update) or
///    with garbage vectors, optionally with a strong colour error. Nothing repairs it but a
///    keyframe, and keyframes may arrive damaged too (`keyframe(_:lost:)`). While packets are
///    missing the decoder also stalls now and then (the picture stutters, the skipped delta is
///    lost for good).
/// A keyframe (the caller just stops using it) makes the picture clean at once.
final class CodecMosh {
    struct Params: Equatable {
        /// Decodes per delta frame ("Overdelta"), 1 … 10.
        var speed = 1
        /// Packet loss 0 (none) … 1 (extreme): how often the line goes bad and how much is lost.
        var loss = 0.0
        /// How clustered the losses are, 0 … 1: longer bad stretches, more packets at a time.
        var lossBurst = 0.5
        /// Lost packets are whole slices (full-width macroblock rows) instead of runs of blocks.
        var lossSlices = false
        /// Share of lost packets concealed with garbage vectors (the rest freeze), 0 … 1.
        var lossVectors = 0.5
        /// Colour errors of lost packets, 0 (slight drift) … 1 (strong colour blocks).
        var lossColor = 0.3
        /// Residual quantiser step (dead zone) in 8-bit levels: 2 (high bitrate) … 40 (very low).
        var quantizer = 8
    }

    static let block = 16
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    let rect: CGRect
    /// Working size (BGRA, 4 bytes per pixel).
    let width: Int, height: Int
    private let scale: CGFloat
    private var reference: [UInt8]
    private var scratch: [UInt8]
    private var previous: [UInt8]?
    private var current: [UInt8]
    private var lumaPrev: [UInt8] = [], lumaCur: [UInt8] = []
    private var residual: [Int16]
    private var vectors: [(Int, Int)] = []
    private var rng: SplitMix64
    private(set) var frames = 0
    /// Loss process: in the bad state now; frames lost (diagnostics, tests).
    private var lineBad = false
    private(set) var lostPackets = 0
    private(set) var stalls = 0

    /// `reference`: the wrong picture the decoder starts from (nil: mid grey `grey`).
    init(rect r: CGRect, reference: CIImage?, grey: Double = 0.5, seed: UInt64) {
        rect = r
        let f = min(0.5, 1024 / max(r.width, r.height, 1))
        scale = f
        width = max(Int((r.width * f).rounded()), Self.block)
        height = max(Int((r.height * f).rounded()), Self.block)
        let n = width * height * 4
        rng = SplitMix64(seed: seed ^ 0xC0DE_C0DE_0000_0001)
        current = [UInt8](repeating: 0, count: n)
        scratch = [UInt8](repeating: 0, count: n)
        residual = [Int16](repeating: 0, count: n)
        if let reference {
            self.reference = Self.read(reference, r, scale: f, width: width, height: height) ?? [UInt8](repeating: 128, count: n)
        } else {
            let g = UInt8(min(max(grey, 0), 1) * 255)
            var buf = [UInt8](repeating: g, count: n)
            // Decoders fill a missing reference with grey, slightly green in YUV.
            for i in stride(from: 0, to: n, by: 4) { buf[i] = g &- 4; buf[i + 1] = g &+ 3; buf[i + 2] = g &- 4; buf[i + 3] = 255 }
            self.reference = buf
        }
    }

    /// The live picture `b` (covers `rect`) arrives as a delta frame: decode it on the reference.
    func frame(_ b: CIImage, params p: Params) -> CIImage {
        guard Self.render(b, rect, scale: scale, width: width, height: height, into: &current) else { return output() }
        frames += 1
        Self.luma(current, width, height, into: &lumaCur)
        guard let prev = previous, lumaPrev.count == lumaCur.count else {
            // First delta: nothing to compare against yet, the reference stays.
            previous = current
            swap(&lumaPrev, &lumaCur)
            return output()
        }
        estimateMotion()
        let lost = packetLoss(p)
        if lost.stall {
            // The decoder waits for a lost frame: the picture stands, this delta is gone for good.
            stalls += 1
            previous = current
            swap(&lumaPrev, &lumaCur)
            return output()
        }
        computeResidual(prev: prev, quantizer: max(p.quantizer, 1), lost: lost.blocks, colour: lost.colour)
        // Repeated decodes ("duplicate delta frames"): the motion again each time, the residual
        // fully the first time and a quarter on the repeats (else it only saturates the blocks).
        for pass in 0 ..< min(max(p.speed, 1), 21) {
            compensate(from: reference, into: &scratch)
            addResidual(into: &scratch, shift: pass == 0 ? 0 : 2)
            swap(&reference, &scratch)
        }
        previous = current
        swap(&lumaPrev, &lumaCur)
        return output()
    }

    /// The decoded picture now (scaled to `rect`).
    func output() -> CIImage {
        let data = Data(reference)
        let img = CIImage(bitmapData: data, bytesPerRow: width * 4, size: CGSize(width: width, height: height),
                          format: .BGRA8, colorSpace: Self.space)
        return img.transformed(by: CGAffineTransform(scaleX: rect.width / CGFloat(width), y: rect.height / CGFloat(height))
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
            .clampedToExtent().cropped(to: rect)
    }

    // MARK: Steps

    private static func read(_ img: CIImage, _ r: CGRect, scale f: CGFloat, width: Int, height: Int) -> [UInt8]? {
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        return render(img, r, scale: f, width: width, height: height, into: &buf) ? buf : nil
    }

    @discardableResult
    static func render(_ img: CIImage, _ r: CGRect, scale f: CGFloat, width: Int, height: Int, into buf: inout [UInt8]) -> Bool {
        let small = img.transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)
            .concatenating(CGAffineTransform(scaleX: CGFloat(width) / r.width, y: CGFloat(height) / r.height)))
        buf.withUnsafeMutableBytes { p in
            context.render(small, toBitmap: p.baseAddress!, rowBytes: width * 4,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .BGRA8, colorSpace: space)
        }
        return true
    }

    /// Half-size luma (2×2 average of G-weighted RGB).
    static func luma(_ src: [UInt8], _ w: Int, _ h: Int, into out: inout [UInt8]) {
        let lw = w / 2, lh = h / 2
        if out.count != lw * lh { out = [UInt8](repeating: 0, count: lw * lh) }
        src.withUnsafeBufferPointer { s in
            out.withUnsafeMutableBufferPointer { o in
                for y in 0 ..< lh {
                    let r0 = (2 * y) * w * 4, r1 = (2 * y + 1) * w * 4
                    for x in 0 ..< lw {
                        let i0 = r0 + 8 * x, i1 = r1 + 8 * x
                        // B, G, R → (B + 2G + R) / 4, four pixels
                        var sum = Int(s[i0]) + 2 * Int(s[i0 + 1]) + Int(s[i0 + 2])
                        sum += Int(s[i0 + 4]) + 2 * Int(s[i0 + 5]) + Int(s[i0 + 6])
                        sum += Int(s[i1]) + 2 * Int(s[i1 + 1]) + Int(s[i1 + 2])
                        sum += Int(s[i1 + 4]) + 2 * Int(s[i1 + 5]) + Int(s[i1 + 6])
                        o[y * lw + x] = UInt8(sum >> 4)
                    }
                }
            }
        }
    }

    private var blocksX: Int { (width + Self.block - 1) / Self.block }
    private var blocksY: Int { (height + Self.block - 1) / Self.block }

    /// Three-step search (±7 luma px = ±14 working px) per macroblock, zero vector preferred.
    private func estimateMotion() {
        let lw = width / 2, lh = height / 2, lb = Self.block / 2
        let bx = blocksX, by = blocksY
        if vectors.count != bx * by { vectors = Array(repeating: (0, 0), count: bx * by) }
        lumaCur.withUnsafeBufferPointer { cur in
            lumaPrev.withUnsafeBufferPointer { ref in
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
                        var best = (0, 0)
                        // Bias towards "no motion" (encoders skip blocks that barely change).
                        var bestSad = sad(x0, y0, 0, 0, .max) - lb * lb
                        if bestSad > 0 {
                            var cx = 0, cy = 0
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
                            best = (cx, cy)
                        }
                        vectors[j * bx + i] = (best.0 * 2, best.1 * 2)
                    }
                }
            }
        }
    }

    /// Packet loss of one frame: the line state moves on (good ↔ bad), then 0 … n packets are lost.
    /// Frozen packets get vector 0 and no residual (old content stays), the others garbage vectors.
    /// Returns the lost blocks (residual dropped), per lost block an optional colour error, and
    /// whether the decoder stalls on this frame.
    private func packetLoss(_ p: Params) -> (blocks: Set<Int>, colour: [Int: (Int16, Int16, Int16)], stall: Bool) {
        let l = min(max(p.loss, 0), 1), burst = min(max(p.lossBurst, 0), 1)
        guard l > 0 else { return ([], [:], false) }
        // Gilbert–Elliott: into the bad state 4 … 54 % per frame, out of it slower with more burst.
        if lineBad {
            if rng.unit() < (0.45 - 0.37 * burst) * (1 - 0.6 * l) + 0.02 { lineBad = false }
        } else if rng.unit() < 0.04 + 0.5 * l {
            lineBad = true
        }
        // Good state: still now and then a single packet (the line is never perfect while it runs).
        var packets = 0
        if lineBad {
            packets = 1 + Int(rng.unit() * (1 + 7 * l) * (0.5 + burst))
        } else if rng.unit() < 0.12 + 0.35 * l {
            packets = 1
        }
        if lineBad, rng.unit() < 0.06 + 0.3 * l { return ([], [:], true) }
        guard packets > 0 else { return ([], [:], false) }
        let bx = blocksX, by = blocksY, count = vectors.count
        var lost = Set<Int>()
        var colour: [Int: (Int16, Int16, Int16)] = [:]
        let reach = 6 + 58 * l // garbage vectors: up to ±64 working px at 100 %
        for _ in 0 ..< packets {
            var members: [Int] = []
            if p.lossSlices {
                let rows = 1 + Int(rng.unit() * (1 + 4 * l))
                let row0 = Int(rng.unit() * Double(by))
                for j in row0 ..< min(row0 + rows, by) { for i in 0 ..< bx { members.append(j * bx + i) } }
            } else {
                let len = max(2, Int(Double(bx) * (0.3 + (0.7 + 2.5 * l) * rng.unit())))
                let start = Int(rng.unit() * Double(count))
                for k in 0 ..< len { members.append((start + k) % count) }
            }
            let frozen = rng.unit() >= p.lossVectors
            let jump = (Int(rng.signed() * reach), Int(rng.signed() * reach))
            // Colour error of this packet: slight drift, or (lossColor) a strong offset per channel.
            let strong = rng.unit() < p.lossColor
            let amp = strong ? 12 + 60 * p.lossColor * (0.4 + 0.6 * l) : 2
            let c = (Int16(rng.signed() * amp), Int16(rng.signed() * amp), Int16(rng.signed() * amp))
            for i in members {
                lost.insert(i)
                vectors[i] = frozen ? (0, 0) : (jump.0 + Int(rng.signed() * 3), jump.1 + Int(rng.signed() * 3))
                if strong || !frozen { colour[i] = c }
            }
        }
        lostPackets += packets
        return (lost, colour, false)
    }

    /// A keyframe arrives, but `lost` (0 … 1) of its slices are missing: the received slices are
    /// the clean live picture, the missing ones keep the broken reference (errors live on there).
    func keyframe(_ b: CIImage, lost: Double) {
        guard Self.render(b, rect, scale: scale, width: width, height: height, into: &current) else { return }
        let w = width, h = height, blk = Self.block
        var j = 0
        while j < blocksY {
            // Slices of 1–3 macroblock rows.
            let rows = 1 + Int(rng.unit() * 3)
            if rng.unit() >= lost {
                let y0 = j * blk, y1 = min((j + rows) * blk, h)
                if y1 > y0 {
                    let a = y0 * w * 4, n = (y1 - y0) * w * 4
                    reference.withUnsafeMutableBufferPointer { r in
                        current.withUnsafeBufferPointer { c in (r.baseAddress! + a).update(from: c.baseAddress! + a, count: n) }
                    }
                }
            }
            j += rows
        }
        previous = current
        Self.luma(current, width, height, into: &lumaPrev)
    }

    /// Copies each macroblock from `src` displaced by its vector (edges clamped).
    private func compensate(from src: [UInt8], into dst: inout [UInt8]) {
        let w = width, h = height, b = Self.block, bx = blocksX
        src.withUnsafeBufferPointer { s in
            dst.withUnsafeMutableBufferPointer { d in
                for j in 0 ..< blocksY {
                    for i in 0 ..< bx {
                        let (vx, vy) = vectors[j * bx + i]
                        let x0 = i * b, x1 = min(x0 + b, w)
                        let inside = x0 + vx >= 0 && x1 + vx <= w
                        for y in (j * b) ..< min(j * b + b, h) {
                            let sy = min(max(y + vy, 0), h - 1)
                            let drow = y * w * 4, srow = sy * w * 4
                            if inside {
                                let n = (x1 - x0) * 4
                                (d.baseAddress! + drow + x0 * 4).update(from: s.baseAddress! + srow + (x0 + vx) * 4, count: n)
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

    /// residual = current − MC(previous), quantised with a dead zone; lost blocks: none, only
    /// their colour error (if any).
    private func computeResidual(prev: [UInt8], quantizer q: Int, lost: Set<Int>, colour: [Int: (Int16, Int16, Int16)]) {
        compensate(from: prev, into: &scratch)
        let n = width * height * 4
        let half = q / 2
        current.withUnsafeBufferPointer { c in
            scratch.withUnsafeBufferPointer { m in
                residual.withUnsafeMutableBufferPointer { r in
                    for i in 0 ..< n {
                        if i & 3 == 3 { r[i] = 0; continue }
                        let d = Int(c[i]) - Int(m[i])
                        // Dead zone and step q (small corrections vanish, as at a low bitrate).
                        let a = abs(d)
                        let v = a < q ? 0 : ((a + half) / q) * q
                        r[i] = Int16(d < 0 ? -v : v)
                    }
                }
            }
        }
        guard !lost.isEmpty else { return }
        let w = width, h = height, b = Self.block, bx = blocksX
        residual.withUnsafeMutableBufferPointer { r in
            for idx in lost {
                let drift = colour[idx] ?? (0, 0, 0)
                let i = idx % bx, j = idx / bx
                for y in (j * b) ..< min(j * b + b, h) {
                    for x in (i * b) ..< min(i * b + b, w) {
                        let k = (y * w + x) * 4
                        r[k] = drift.0; r[k + 1] = drift.1; r[k + 2] = drift.2
                    }
                }
            }
        }
    }

    /// buf += residual >> shift (clamped), 16 bytes at a time.
    private func addResidual(into buf: inout [UInt8], shift: Int = 0) {
        let n = width * height * 4
        let sh = SIMD16<Int16>(repeating: Int16(shift))
        let lo = SIMD16<Int16>(repeating: 0), hi = SIMD16<Int16>(repeating: 255)
        residual.withUnsafeBufferPointer { r in
            buf.withUnsafeMutableBufferPointer { d in
                let rp = UnsafeRawPointer(r.baseAddress!), dp = UnsafeMutableRawPointer(d.baseAddress!)
                var i = 0
                while i + 16 <= n {
                    let dv = SIMD16<Int16>(truncatingIfNeeded: dp.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self))
                    let rv = rp.loadUnaligned(fromByteOffset: i * 2, as: SIMD16<Int16>.self) &>> sh
                    let v = (dv &+ rv).clamped(lowerBound: lo, upperBound: hi)
                    dp.storeBytes(of: SIMD16<UInt8>(truncatingIfNeeded: v), toByteOffset: i, as: SIMD16<UInt8>.self)
                    i += 16
                }
                while i < n {
                    d[i] = UInt8(min(max(Int(d[i]) + (Int(r[i]) >> shift), 0), 255))
                    i += 1
                }
            }
        }
    }
}
