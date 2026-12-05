import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Freeze clip

/// A frozen picture: one still or a short loop, always the uncropped source image before LUT,
/// image adjustments, format and passe-partout (those are applied live, so they can change while
/// frozen). Frames are kept as JPEG (the Lumix live view JPEGs as they came); one frame is
/// decoded per output tick, so a loop costs its compressed size in memory, not 8 MB per frame.
final class FreezeClip: @unchecked Sendable { // immutable apart from the decode cache (behind `lock`)
    let id: UUID
    let frames: [Data]
    /// Playback rate of a loop (the rate it was recorded at).
    let fps: Double
    let width: Int
    let height: Int
    private let lock = NSLock()
    private var cache: (index: Int, image: CGImage)?

    init(id: UUID = UUID(), frames: [Data], fps: Double, width: Int, height: Int) {
        self.id = id
        self.frames = frames
        self.fps = min(max(fps, 5), 60)
        self.width = width
        self.height = height
    }

    /// A still from an image that is already decoded (shown at once, no decode needed).
    init(id: UUID = UUID(), still: CGImage, jpeg: Data?) {
        self.id = id
        frames = jpeg.map { [$0] } ?? []
        fps = 30
        width = still.width
        height = still.height
        cache = (0, still)
    }

    var isLoop: Bool { frames.count > 1 }
    /// Length of one pass (forward), in seconds.
    var duration: Double { isLoop ? Double(frames.count) / fps : 0 }

    /// Frame at `t` seconds after the start: forward, then backward (ping-pong), so the loop never jumps.
    func index(at t: Double) -> Int {
        let n = frames.count
        guard n > 1 else { return 0 }
        let period = 2 * n - 2
        let k = Int(max(t, 0) * fps) % period
        return k < n ? k : period - k
    }

    func image(at t: Double) -> CGImage? {
        let i = index(at: t)
        if let c = lock.withLock({ cache }), c.index == i { return c.image }
        guard i < frames.count, let image = FrameRenderer.decode(frames[i]) else { return lock.withLock { cache?.image } }
        lock.withLock { cache = (i, image) }
        return image
    }

    /// JPEG of a still (encoded on demand for webcam stills, which arrive as images).
    func stillJPEG() -> Data? {
        if let first = frames.first { return first }
        guard let image = lock.withLock({ cache?.image }) else { return nil }
        return JPEG.encode(image, quality: 0.92)
    }
}

enum JPEG {
    static func encode(_ image: CGImage, quality: Double, maxSide: Int? = nil) -> Data? {
        var source = image
        if let maxSide, max(image.width, image.height) > maxSide {
            let k = Double(maxSide) / Double(max(image.width, image.height))
            let w = max(Int((Double(image.width) * k).rounded()), 2), h = max(Int((Double(image.height) * k).rounded()), 2)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let scaled = ctx.makeImage() else { return nil }
            source = scaled
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, source, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Deep copy (a webcam frame may still point into the capture pool's buffer).
    static func copy(_ image: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}

// MARK: - Loop recorder (ring buffer)

/// Keeps the last seconds of the source as JPEGs, only while the loop freeze is chosen.
/// Lumix: the live view JPEGs as they came (no extra work). Webcam: scaled to at most
/// `webcamMaxSide` and encoded on a background queue; frames arriving while it is busy are skipped.
final class LoopRecorder: @unchecked Sendable { // all state behind `lock`
    static let maxSeconds = 10.0
    static let maxBytes = 160 * 1024 * 1024
    static let maxFrames = 600
    static let webcamMaxSide = 1280

    private struct Frame { let time: Double; let jpeg: Data; let width: Int; let height: Int }
    private let lock = NSLock()
    private var frames: [Frame] = []
    private var bytes = 0
    private var _enabled = false
    private var _seconds = 3.0
    private var encoding = false
    private let encodeQueue = DispatchQueue(label: "webcamwizard.loop.encode", qos: .utility)

    var enabled: Bool {
        get { lock.withLock { _enabled } }
        set { lock.withLock { _enabled = newValue; if !newValue { frames = []; bytes = 0 } } }
    }
    var seconds: Double {
        get { lock.withLock { _seconds } }
        set { lock.withLock { _seconds = min(max(newValue, 1), Self.maxSeconds) } }
    }

    func clear() { lock.withLock { frames = []; bytes = 0 } }

    /// Lumix: the JPEG as it came from the camera.
    func add(jpeg: Data, width: Int, height: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock {
            guard _enabled else { return }
            append(Frame(time: now, jpeg: jpeg, width: width, height: height))
        }
    }

    /// Webcam: scaled down and encoded off the capture thread.
    func add(image: CGImage) {
        let now = ProcessInfo.processInfo.systemUptime
        let go: Bool = lock.withLock {
            guard _enabled, !encoding else { return false }
            encoding = true
            return true
        }
        guard go else { return }
        encodeQueue.async { [self] in
            let jpeg = JPEG.encode(image, quality: 0.75, maxSide: Self.webcamMaxSide)
            let k = min(1, Double(Self.webcamMaxSide) / Double(max(image.width, image.height)))
            lock.withLock {
                encoding = false
                if let jpeg, _enabled {
                    append(Frame(time: now, jpeg: jpeg, width: Int((Double(image.width) * k).rounded()),
                                 height: Int((Double(image.height) * k).rounded())))
                }
            }
        }
    }

    /// Call with `lock` held.
    private func append(_ frame: Frame) {
        // A size change (other live view size, other webcam format) starts a new loop.
        if let last = frames.last, last.width != frame.width || last.height != frame.height { frames = []; bytes = 0 }
        frames.append(frame)
        bytes += frame.jpeg.count
        let oldest = frame.time - _seconds - 0.1
        var drop = 0
        while drop < frames.count - 1,
              frames[drop].time < oldest || bytes > Self.maxBytes || frames.count - drop > Self.maxFrames {
            bytes -= frames[drop].jpeg.count
            drop += 1
        }
        if drop > 0 { frames.removeFirst(drop) }
    }

    /// The last `seconds` as a loop clip; nil with fewer than 4 frames.
    func snapshot() -> FreezeClip? {
        lock.withLock {
            guard let last = frames.last else { return nil }
            let from = last.time - _seconds
            let picked = frames.filter { $0.time >= from }
            guard picked.count >= 4, let first = picked.first else { return nil }
            let span = last.time - first.time
            let fps = span > 0 ? Double(picked.count - 1) / span : 30
            return FreezeClip(frames: picked.map(\.jpeg), fps: fps, width: last.width, height: last.height)
        }
    }
}

// MARK: - Output stage

/// Everything between a source frame and the virtual camera: picks live or frozen content,
/// blends during a live ↔ freeze transition, applies LUT/adjustments and renders every target
/// (format, crop, passe-partout). Live frames drive the output while live is shown; a freeze
/// (and any transition) is driven by an own 30 Hz timer, so it keeps running even when the
/// source stops. All state behind `lock`; rendering is serialised by `renderLock`.
final class OutputStage: @unchecked Sendable {
    private let renderer: FrameRenderer
    private let previewRenderer: FrameRenderer
    private let adjuster: ImageAdjuster
    private let sink: VirtualCameraSink

    private enum Content {
        case live
        case clip(FreezeClip, start: Double)
    }
    private struct Fade {
        let from: Content
        let start: Double
        let duration: Double
        let kind: FreezeTransitionKind
        /// Fixed per transition: random effects (glitch, tiles) are reproducible within one run.
        let seed: UInt64
    }

    private let lock = NSLock()
    private let renderLock = NSLock()
    private var current: Content = .live
    private var fade: Fade?
    private var lastLive: CGImage?
    private var lastLiveJPEG: Data?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "webcamwizard.freeze.player", qos: .userInitiated)
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let transitions = FreezeTransitionRenderer()

    /// Output preview from the player (freeze and transitions). Called on the player queue.
    var onPreview: (@Sendable (PreviewFrame?) -> Void)?

    init(renderer: FrameRenderer, previewRenderer: FrameRenderer, adjuster: ImageAdjuster, sink: VirtualCameraSink) {
        self.renderer = renderer
        self.previewRenderer = previewRenderer
        self.adjuster = adjuster
        self.sink = sink
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    /// A live frame of the active source (raw, before LUT). Returns the adjusted live image for
    /// the preview and, when live is what goes out right now, the output preview.
    func live(_ raw: CGImage, jpeg: Data?) -> (image: CGImage, output: PreviewFrame?) {
        let liveOut: Bool = lock.withLock {
            lastLive = raw
            lastLiveJPEG = jpeg
            if case .live = current, fade == nil { return true }
            return false
        }
        let image = adjuster.apply(raw)
        guard liveOut else { return (image, nil) }
        let output: PreviewFrame? = renderLock.withLock {
            // A switch to a freeze or a transition may have happened while adjusting: then the
            // player owns the output, and this stale live frame must not land after its first frame.
            guard showsLive else { return nil }
            for buffer in renderer.render(image) { sink.send(buffer) }
            return previewRenderer.renderPreview(image)
        }
        return (image, output)
    }

    /// True while plain live goes out (no freeze, no transition running).
    var showsLive: Bool {
        lock.withLock {
            if case .live = current, fade == nil { return true }
            return false
        }
    }

    /// Forget the last live frame (source switched or gone).
    func clearLive() { lock.withLock { lastLive = nil; lastLiveJPEG = nil } }

    /// Last live frame (raw) and its JPEG if the source delivered one (Lumix).
    func latestLive() -> (CGImage, Data?)? {
        lock.withLock { lastLive.map { ($0, lastLiveJPEG) } }
    }

    var isFrozen: Bool {
        lock.withLock { if case .clip = current { return true } else { return false } }
    }

    /// Shows a freeze; `transition` nil or `.cut`: at once.
    func show(_ clip: FreezeClip, transition: FreezeTransition?) {
        switchTo(.clip(clip, start: Self.now()), transition: transition)
    }

    /// Back to the live picture.
    func showLive(transition: FreezeTransition?) {
        switchTo(.live, transition: transition)
    }

    private func switchTo(_ content: Content, transition: FreezeTransition?) {
        lock.withLock {
            if let t = transition, t.kind != .cut, t.duration > 0.01 {
                // A transition interrupted by another starts from what is shown now (its target).
                fade = Fade(from: current, start: Self.now(), duration: t.duration, kind: t.kind,
                            seed: UInt64.random(in: .min ... .max))
            } else {
                fade = nil
            }
            current = content
            startTimerLocked()
        }
        // First frame of the new content at once (a fresh freeze must not wait for a tick).
        queue.async { [weak self] in self?.tick() }
    }

    /// Call with `lock` held.
    private func startTimerLocked() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + .milliseconds(33), repeating: .milliseconds(33), leeway: .milliseconds(3))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func image(of content: Content, now: Double, live: CGImage?) -> CGImage? {
        switch content {
        case .live: return live
        case .clip(let clip, let start): return clip.image(at: now - start)
        }
    }

    /// Player tick (on `queue`): renders the freeze or the transition. Stops itself once plain
    /// live is shown again (live frames drive the output then).
    private func tick() {
        let now = Self.now()
        let (content, fade, live): (Content, Fade?, CGImage?) = lock.withLock {
            if let f = self.fade, now - f.start >= f.duration { self.fade = nil }
            if case .live = current, self.fade == nil {
                timer?.cancel()
                timer = nil
                return (.live, nil, nil)
            }
            return (current, self.fade, lastLive)
        }
        if case .live = content, fade == nil { return }
        var frame = image(of: content, now: now, live: live)
        if let fade {
            let elapsed = max(now - fade.start, 0)
            frame = blend(image(of: fade.from, now: now, live: live), frame, progress: min(elapsed / fade.duration, 1),
                          elapsed: elapsed, kind: fade.kind, seed: fade.seed)
        }
        guard let frame else { return }
        let adjusted = adjuster.apply(frame)
        let output: PreviewFrame?? = renderLock.withLock {
            // Plain live took over meanwhile (only after a switch back without transition).
            if showsLive { return .none }
            for buffer in renderer.render(adjusted) { sink.send(buffer) }
            return .some(previewRenderer.renderPreview(adjusted))
        }
        guard let output else { return }
        onPreview?(output)
    }

    /// Blends two raw frames (sizes may differ: `from` is scaled to fill `to`). A missing frame
    /// counts as black. Works on the raw source picture, before LUT, format crop and passe-partout:
    /// the effects fill exactly the visible picture and the bars stay clean.
    private func blend(_ from: CGImage?, _ to: CGImage?, progress p: Double, elapsed: Double,
                       kind: FreezeTransitionKind, seed: UInt64) -> CGImage? {
        guard let reference = to ?? from else { return nil }
        let rect = CGRect(x: 0, y: 0, width: reference.width, height: reference.height)
        func fitted(_ image: CGImage?) -> CIImage {
            guard let image else { return CIImage(color: .black).cropped(to: rect) }
            let ci = CIImage(cgImage: image)
            if image.width == reference.width, image.height == reference.height { return ci }
            let k = max(rect.width / ci.extent.width, rect.height / ci.extent.height)
            let scaled = ci.transformed(by: CGAffineTransform(scaleX: k, y: k))
            let dx = (rect.width - scaled.extent.width) / 2 - scaled.extent.minX
            let dy = (rect.height - scaled.extent.height) / 2 - scaled.extent.minY
            return scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: rect)
        }
        let result = transitions.render(kind, from: fitted(from), to: fitted(to), rect: rect,
                                        progress: p, elapsed: elapsed, seed: seed)
        return ciContext.createCGImage(result, from: rect, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
