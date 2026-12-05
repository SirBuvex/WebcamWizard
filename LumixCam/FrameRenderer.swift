import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

/// Output format of one virtual camera and how the camera image is placed in it.
struct RenderTarget: Equatable {
    var format: LumixCamShared.OutputFormat
    /// true: fill the format without bars (cropping if needed); false: whole image, bars if needed.
    var fill: Bool
}

/// Passe-partout: the camera keeps its own format (e.g. 4:3), black bars leave a window of the
/// passe-partout ratio (e.g. 16:9) visible. Not part of the format, so it is not frozen: it
/// applies live, animated, to every rendered camera of the chosen size (also one an app streams).
struct Passepartout: Equatable {
    /// Format of the camera that carries the bars (the chosen camera format).
    var base: LumixCamShared.OutputFormat
    /// Aspect ratio of the visible window inside it (the passe-partout format).
    var aspect: Double

    /// Window as fractions of the frame (1, 1 = no bars) for content `aspect` in a frame of `frameAspect`.
    static func window(aspect: Double?, in frameAspect: Double) -> CGSize {
        // Same ratio (within 0.5 %, e.g. 21:9 vs. 2560×1080): no bars instead of hairlines.
        guard let aspect, aspect.isFinite, aspect > 0, abs(aspect / frameAspect - 1) > 0.005
        else { return CGSize(width: 1, height: 1) }
        return aspect >= frameAspect ? CGSize(width: 1, height: frameAspect / aspect)
                                     : CGSize(width: aspect / frameAspect, height: 1)
    }
}

/// Output of the preview renderer: the frame as the stream gets it (reduced size), plus where
/// the camera image lies in it (fractions, origin top left, mirroring applied) for the AF frame.
struct PreviewFrame {
    let image: CGImage
    let imageRect: CGRect
    /// Bounding box of the passe-partout window (fractions, origin top left).
    let windowRect: CGRect
}

/// Decodes live view JPEGs and renders them into BGRA pixel buffers for the virtual camera, in
/// the pixel size of the aspect ratio chosen in the app (16:9, 4:3, 1:1, … or a custom ratio):
/// cropped to fill, or the whole image with black bars.
///
/// A camera that a video app still streams from keeps the format and crop/bars it had: it is
/// "locked" and gets its own frame per live view frame until the app closes it. So usually one
/// buffer is rendered per frame, during a change two (or more).
final class FrameRenderer: @unchecked Sendable { // all state behind `lock`
    private var pools: [LumixCamShared.OutputFormat: CVPixelBufferPool] = [:] // created on demand
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    // Set from other threads, read by the frame pump: guarded by a lock.
    private let lock = NSLock()
    private var _mirror = false
    private var _wanted = RenderTarget(format: LumixCamShared.wide, fill: true)
    private var _locked: [LumixCamShared.OutputFormat: Bool] = [:]
    private var _passepartout: Passepartout?
    private var _transition = MatteTransition.standard
    private var _duration = MatteTransition.standard.defaultDuration
    private var _barColor = BarColor.black
    /// Current passe-partout window per rendered camera size (only touched while rendering).
    private var mattes: [LumixCamShared.OutputFormat: MatteAnimation] = [:]

    /// Format and crop/bars chosen in the app (for the camera that is published now).
    var wanted: RenderTarget {
        get { lock.withLock { _wanted } }
        set { lock.withLock { _wanted = newValue } }
    }
    /// Cameras still streamed by an app, by size, with the crop/bars they had when they started.
    var locked: [LumixCamShared.OutputFormat: Bool] {
        get { lock.withLock { _locked } }
        set { lock.withLock { _locked = newValue } }
    }
    /// Passe-partout chosen in the app (nil: off). Applies live to every camera of the chosen size.
    var passepartout: Passepartout? {
        get { lock.withLock { _passepartout } }
        set { lock.withLock { _passepartout = newValue } }
    }
    /// Transition of the passe-partout bars and its duration (for the next change).
    var transition: (MatteTransition, Double) {
        get { lock.withLock { (_transition, _duration) } }
        set { lock.withLock { _transition = newValue.0; _duration = min(max(newValue.1, 0.05), 5) } }
    }
    /// Color of all bars (passe-partout and the edges of "whole image").
    var barColor: BarColor {
        get { lock.withLock { _barColor } }
        set { lock.withLock { _barColor = newValue } }
    }
    var mirror: Bool {
        get { lock.withLock { _mirror } }
        set { lock.withLock { _mirror = newValue } }
    }

    /// Frames to render: every locked camera, plus the chosen format unless a streaming camera
    /// already has that size (it keeps its crop/bars; the new setting applies once it is closed).
    /// Each size appears once, so the extension can route frames by size.
    static func targets(wanted: RenderTarget, locked: [LumixCamShared.OutputFormat: Bool]) -> [RenderTarget] {
        var result = locked.map { RenderTarget(format: $0.key, fill: $0.value) }
        if locked[wanted.format] == nil { result.insert(wanted, at: 0) }
        return result
    }

    private func pool(for format: LumixCamShared.OutputFormat) -> CVPixelBufferPool? {
        lock.withLock {
            if let pool = pools[format] { return pool }
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: format.width,
                kCVPixelBufferHeightKey as String: format.height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            ]
            var pool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
            // Only a few sizes are in use at a time; drop old custom sizes.
            if pools.count > 8 { pools.removeAll() }
            pools[format] = pool
            return pool
        }
    }

    private static let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary

    /// Decodes right here on the calling (pump) thread. Without `ShouldCacheImmediately` the
    /// image is decoded lazily on first draw, so whoever draws it first pays (~2.7 ms for
    /// 1280×960) – that must never be the main thread.
    static func decode(_ jpeg: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, decodeOptions)
    }

    /// One buffer per target (see `targets`), the chosen format first.
    func render(_ image: CGImage) -> [CVPixelBuffer] {
        let (mirror, color, targets, frames) = matteFrames(onlyWanted: false)
        return targets.compactMap { target in
            render(image, into: target, frame: frames[target.format] ?? .settled(.full), mirror: mirror, color: color)
        }
    }

    /// Preview: only the chosen format, scaled to at most `maxSide` pixels, as a CGImage – drawn
    /// with exactly the same code as the stream (own matte state; nothing goes to the sink).
    func renderPreview(_ image: CGImage, maxSide: Int = 960) -> PreviewFrame? {
        let (mirror, color, targets, frames) = matteFrames(onlyWanted: true)
        guard let target = targets.first else { return nil }
        let k = min(1, Double(maxSide) / Double(max(target.format.width, target.format.height)))
        let width = max(Int((Double(target.format.width) * k).rounded()), 2)
        let height = max(Int((Double(target.format.height) * k).rounded()), 2)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let frame = frames[target.format] ?? .settled(.full)
        let imageRect = draw(image, in: ctx, width: width, height: height, fill: target.fill, frame: frame,
                             mirror: mirror, color: color)
        guard let out = ctx.makeImage() else { return nil }
        let W = Double(width), H = Double(height)
        var norm = CGRect(x: imageRect.minX / W, y: 1 - imageRect.maxY / H, width: imageRect.width / W, height: imageRect.height / H)
        if mirror { norm.origin.x = 1 - norm.maxX }
        let bounds = frame.windows.dropFirst().reduce(frame.windows.first ?? .full) {
            NRect(x0: min($0.x0, $1.x0), y0: min($0.y0, $1.y0), x1: max($0.x1, $1.x1), y1: max($0.y1, $1.y1))
        }
        return PreviewFrame(image: out, imageRect: norm,
                            windowRect: CGRect(x: bounds.x0, y: bounds.y0, width: bounds.width, height: bounds.height))
    }

    /// Advances the matte animation of every rendered camera and returns this frame's matte.
    private func matteFrames(onlyWanted: Bool)
        -> (Bool, BarColor, [RenderTarget], [LumixCamShared.OutputFormat: MatteFrame]) {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            let targets = onlyWanted ? [_wanted] : Self.targets(wanted: _wanted, locked: _locked)
            var frames: [LumixCamShared.OutputFormat: MatteFrame] = [:]
            var mattes: [LumixCamShared.OutputFormat: MatteAnimation] = [:]
            for target in targets {
                let format = target.format
                let goal = NRect.centered(Passepartout.window(aspect: _passepartout?.base == format ? _passepartout?.aspect : nil,
                                                              in: format.aspect))
                // A camera rendered for the first time starts at its goal; a changed goal
                // animates from wherever the window is right now (also mid-animation).
                var anim = self.mattes[format] ?? .settled(at: goal)
                if anim.to != goal {
                    anim = anim.retargeted(to: goal, transition: _transition, duration: _duration, now: now)
                }
                mattes[format] = anim
                frames[format] = anim.frame(at: now)
            }
            self.mattes = mattes // drops cameras no longer rendered
            return (_mirror, _barColor, targets, frames)
        }
    }

    private func render(_ image: CGImage, into target: RenderTarget, frame: MatteFrame, mirror: Bool, color: BarColor) -> CVPixelBuffer? {
        let format = target.format
        let width = format.width, height = format.height
        guard let pool = pool(for: format) else { return nil }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
              let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        _ = draw(image, in: ctx, width: width, height: height, fill: target.fill, frame: frame, mirror: mirror, color: color)
        return buffer
    }

    /// Draws one frame: bar color, the image inside the window(s), then the transition's effects.
    /// Bars are drawn unmirrored (directions are as the viewer sees them); only the image is
    /// mirrored. Returns the image rectangle (CG coordinates, before mirroring).
    @discardableResult
    func draw(_ image: CGImage, in ctx: CGContext, width: Int, height: Int, fill: Bool, frame f: MatteFrame,
              mirror: Bool, color: BarColor) -> CGRect {
        let W = Double(width), H = Double(height)
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        let iw = Double(image.width), ih = Double(image.height)
        // Image scale for a window size (fill or fit inside it); interpolated geometrically.
        func scale(_ layout: CGSize) -> Double {
            let lw = max(W * Double(layout.width), 2), lh = max(H * Double(layout.height), 2)
            return fill ? max(lw / iw, lh / ih) : min(lw / iw, lh / ih)
        }
        var s = scale(f.layoutFrom)
        if f.layoutT > 0, f.layoutTo != f.layoutFrom {
            s = exp(log(s) * (1 - f.layoutT) + log(scale(f.layoutTo)) * f.layoutT)
        }
        s *= f.zoom
        let w = iw * s, h = ih * s
        let rect = CGRect(x: (W - w) / 2, y: (H - h) / 2, width: w, height: h)

        let featherPx = f.feather * min(W, H)
        let windows = f.windows.map { $0.pixelRect(width: W, height: H) }
        let clips = featherPx > 0 ? windows.map { $0.insetBy(dx: -featherPx / 2, dy: -featherPx / 2) } : windows
        let clipCovers = f.corner < 0.001 && clips.contains { $0.insetBy(dx: -0.01, dy: -0.01).contains(canvas) }
        // Bars only when the image does not cover the whole frame (letterboxing or
        // passe-partout): clearing 8 MB costs up to ~1.7 ms per frame for nothing in fill mode.
        if !(clipCovers && rect.insetBy(dx: -0.01, dy: -0.01).contains(canvas)) {
            ctx.setFillColor(color.cgColor)
            ctx.fill(canvas)
        }
        let windowPath: CGPath = {
            let path = CGMutablePath()
            for r in clips {
                let cw = r.width / 2 * min(max(f.corner, 0), 1), ch = r.height / 2 * min(max(f.corner, 0), 1)
                if cw > 0.5, ch > 0.5 {
                    path.addRoundedRect(in: r, cornerWidth: min(cw, r.width / 2 - 0.001), cornerHeight: min(ch, r.height / 2 - 0.001))
                } else {
                    path.addRect(r)
                }
            }
            return path
        }()

        ctx.saveGState()
        if !clipCovers { ctx.addPath(windowPath); ctx.clip() }
        ctx.interpolationQuality = .high
        if mirror {
            ctx.translateBy(x: CGFloat(W), y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        ctx.draw(image, in: rect)
        // Glitch: some horizontal strips again, shifted sideways (bar color behind them).
        for (top, bottom, dx) in f.glitch {
            let strip = CGRect(x: 0, y: (1 - bottom) * H, width: W, height: (bottom - top) * H)
            ctx.saveGState()
            ctx.clip(to: strip)
            ctx.setFillColor(color.cgColor)
            ctx.fill(strip)
            ctx.draw(image, in: rect.offsetBy(dx: dx * W, dy: 0))
            ctx.restoreGState()
        }
        ctx.restoreGState()

        // Translucent bars (fade): outside their rectangle, inside the windows.
        for (r, alpha) in f.fadeBars where alpha > 0.002 {
            ctx.saveGState()
            ctx.addPath(windowPath)
            ctx.clip()
            ctx.setFillColor(color.cgColor(alpha: min(alpha, 1)))
            ctx.addRect(canvas)
            ctx.addRect(r.pixelRect(width: W, height: H))
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
        if !f.slats.isEmpty {
            ctx.setFillColor(color.cgColor)
            ctx.fill(f.slats.map { $0.pixelRect(width: W, height: H) })
        }
        if featherPx > 0.5, let gradient = edgeGradient(color) {
            // Each inner bar edge: bar color → transparent across `featherPx`, centred on the edge.
            let half = featherPx / 2
            for r in windows {
                ctx.saveGState()
                ctx.clip(to: r.insetBy(dx: -half, dy: -half))
                if r.minX > 0.5 {
                    draw(gradient, in: ctx, band: CGRect(x: r.minX - half, y: 0, width: featherPx, height: H),
                         from: CGPoint(x: r.minX - half, y: 0), to: CGPoint(x: r.minX + half, y: 0))
                }
                if r.maxX < W - 0.5 {
                    draw(gradient, in: ctx, band: CGRect(x: r.maxX - half, y: 0, width: featherPx, height: H),
                         from: CGPoint(x: r.maxX + half, y: 0), to: CGPoint(x: r.maxX - half, y: 0))
                }
                if r.minY > 0.5 {
                    draw(gradient, in: ctx, band: CGRect(x: 0, y: r.minY - half, width: W, height: featherPx),
                         from: CGPoint(x: 0, y: r.minY - half), to: CGPoint(x: 0, y: r.minY + half))
                }
                if r.maxY < H - 0.5 {
                    draw(gradient, in: ctx, band: CGRect(x: 0, y: r.maxY - half, width: W, height: featherPx),
                         from: CGPoint(x: 0, y: r.maxY + half), to: CGPoint(x: 0, y: r.maxY - half))
                }
                ctx.restoreGState()
            }
        }
        if f.vignette > 0.002, let vignette = vignetteImage(color) {
            // Small precomputed radial mask, stretched: grows inward from the corners.
            let grow = 1 + 1.3 * (1 - f.vignette)
            ctx.saveGState()
            ctx.setAlpha(min(1, f.vignette * 1.2))
            ctx.interpolationQuality = .low
            ctx.draw(vignette, in: canvas.insetBy(dx: -W * (grow - 1) / 2, dy: -H * (grow - 1) / 2))
            ctx.restoreGState()
        }
        if f.dip > 0.002 {
            ctx.setFillColor(color.cgColor(alpha: min(f.dip, 1)))
            ctx.fill(canvas)
        }
        return rect
    }

    private func draw(_ gradient: CGGradient, in ctx: CGContext, band: CGRect, from: CGPoint, to: CGPoint) {
        ctx.saveGState()
        ctx.clip(to: band)
        ctx.drawLinearGradient(gradient, start: from, end: to, options: [])
        ctx.restoreGState()
    }

    // Cached per bar color (only touched while rendering, behind `cacheLock`).
    private let cacheLock = NSLock()
    private var gradientCache: (BarColor, CGGradient)?
    private var vignetteCache: (BarColor, CGImage)?

    private func edgeGradient(_ color: BarColor) -> CGGradient? {
        cacheLock.withLock {
            if let (c, g) = gradientCache, c == color { return g }
            let g = CGGradient(colorsSpace: colorSpace, colors: [color.cgColor(alpha: 1), color.cgColor(alpha: 0)] as CFArray,
                               locations: [0, 1])
            if let g { gradientCache = (color, g) }
            return g
        }
    }

    /// 128×128 radial mask in the bar color (transparent centre, opaque corners); drawn stretched.
    private func vignetteImage(_ color: BarColor) -> CGImage? {
        cacheLock.withLock {
            if let (c, img) = vignetteCache, c == color { return img }
            let n = 128
            var data = [UInt8](repeating: 0, count: n * n * 4)
            for y in 0 ..< n {
                for x in 0 ..< n {
                    let dx = (Double(x) + 0.5) / Double(n) * 2 - 1, dy = (Double(y) + 0.5) / Double(n) * 2 - 1
                    let r = sqrt(dx * dx + dy * dy) / sqrt(2)
                    let a = pow(Ease.smooth((r - 0.3) / 0.7), 1.3)
                    let i = (y * n + x) * 4
                    data[i] = UInt8((color.b * a * 255).rounded())
                    data[i + 1] = UInt8((color.g * a * 255).rounded())
                    data[i + 2] = UInt8((color.r * a * 255).rounded())
                    data[i + 3] = UInt8((a * 255).rounded())
                }
            }
            let img = data.withUnsafeMutableBytes { buf -> CGImage? in
                CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: colorSpace,
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
            }
            if let img { vignetteCache = (color, img) }
            return img
        }
    }
}
