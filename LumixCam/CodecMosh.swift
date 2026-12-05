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
/// 6. Packet loss (`corruptRate`, `corruptAmount`): a run of macroblocks in raster order gets
///    garbage vectors and loses its residual, with a slight colour drift (concealment).
/// A keyframe (the caller just stops using it) makes the picture clean at once.
final class CodecMosh {
    struct Params: Equatable {
        /// Decodes per delta frame ("Overdelta"), 1 … 10.
        var speed = 1
        /// Chance per frame that a run of blocks is lost, 0 … 1.
        var corruptRate = 0.0
        /// Share of the blocks a loss hits, 0 … 1.
        var corruptAmount = 0.3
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
        let lost = corruption(p)
        computeResidual(prev: prev, quantizer: max(p.quantizer, 1), lost: lost)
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
    private static func render(_ img: CIImage, _ r: CGRect, scale f: CGFloat, width: Int, height: Int, into buf: inout [UInt8]) -> Bool {
        let small = img.transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)
            .concatenating(CGAffineTransform(scaleX: CGFloat(width) / r.width, y: CGFloat(height) / r.height)))
        buf.withUnsafeMutableBytes { p in
            context.render(small, toBitmap: p.baseAddress!, rowBytes: width * 4,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .BGRA8, colorSpace: space)
        }
        return true
    }

    /// Half-size luma (2×2 average of G-weighted RGB).
    private static func luma(_ src: [UInt8], _ w: Int, _ h: Int, into out: inout [UInt8]) {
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

    /// Packet loss: a run of blocks gets garbage vectors (returned: lost block indices).
    private func corruption(_ p: Params) -> Set<Int> {
        guard p.corruptRate > 0, rng.unit() < p.corruptRate else { return [] }
        let count = vectors.count
        let len = max(1, Int(Double(count) * min(max(p.corruptAmount, 0), 1) * (0.3 + 0.7 * rng.unit())))
        let start = Int(rng.unit() * Double(count))
        var lost = Set<Int>()
        let jump = (Int(rng.signed() * 24), Int(rng.signed() * 24))
        for k in 0 ..< len {
            let i = (start + k) % count
            lost.insert(i)
            vectors[i] = (jump.0 + Int(rng.signed() * 4), jump.1 + Int(rng.signed() * 4))
        }
        return lost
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

    /// residual = current − MC(previous), quantised with a dead zone; lost blocks: none, but a
    /// small colour drift instead.
    private func computeResidual(prev: [UInt8], quantizer q: Int, lost: Set<Int>) {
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
        let drift: (Int16, Int16, Int16) = rng.unit() < 0.5 ? (-1, 2, -1) : (2, -1, 2)
        residual.withUnsafeMutableBufferPointer { r in
            for idx in lost {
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
