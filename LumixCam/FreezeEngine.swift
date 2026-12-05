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
    /// Last decoded frames (two are needed while interpolating between neighbours).
    private var cache: [(index: Int, image: CGImage)] = []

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
        cache = [(0, still)]
    }

    var isLoop: Bool { frames.count > 1 }
    /// Length of one pass (forward), in seconds.
    var duration: Double { isLoop ? Double(frames.count) / fps : 0 }

    /// Frame at `t` seconds after the start: forward, then backward (ping-pong), so the loop never
    /// jumps. (Plain playback without braking or hold; see `sample(at:playback:)`.)
    func index(at t: Double) -> Int {
        sample(at: t, playback: LoopPlayback()).a
    }

    /// Where the loop is at `t` seconds after the start, for the chosen turnaround behaviour.
    /// Braking maps time to a slower position near the ends (cosine speed ramps); positions
    /// between two frames are returned as both neighbours plus a mix while it moves slowly
    /// (else the nearest frame), so the slowdown does not stutter. Forward mode crossfades
    /// the jump from the last frame back to the first.
    func sample(at t: Double, playback: LoopPlayback) -> ClipSample {
        let n = frames.count
        guard n > 1 else { return ClipSample(a: 0, b: 0, mix: 0) }
        let D = Double(n - 1) / fps
        let R = min(max(playback.braking, 0), 1) * min(LoopPlayback.maxRamp, 0.45 * D)
        let T = D + R
        let H = max(playback.hold, 0)
        let time = max(t, 0)

        /// Position (s of source) and speed (0 … 1) after `x` s of a forward pass.
        func pass(_ x: Double) -> (pos: Double, speed: Double) {
            guard R > 0.001 else { return (min(max(x, 0), D), 1) }
            func ramp(_ u: Double) -> Double { u / 2 - R / (2 * .pi) * sin(.pi * u / R) }
            func rampSpeed(_ u: Double) -> Double { (1 - cos(.pi * u / R)) / 2 }
            if x < R { return (ramp(max(x, 0)), rampSpeed(max(x, 0))) }
            if x <= T - R { return (R / 2 + (x - R), 1) }
            let u = max(T - x, 0)
            return (D - ramp(u), rampSpeed(u))
        }
        func at(_ pos: Double, speed: Double) -> ClipSample {
            let f = min(max(pos * fps, 0), Double(n - 1))
            let i = Int(f.rounded(.down)), frac = f - Double(i)
            let j = min(i + 1, n - 1)
            if speed < 0.75, frac > 0.08, frac < 0.92, j != i { return ClipSample(a: i, b: j, mix: frac) }
            let k = Int(f.rounded())
            return ClipSample(a: k, b: k, mix: 0)
        }

        switch playback.mode {
        case .pingPong:
            let cycle = 2 * (T + H)
            let x = time.truncatingRemainder(dividingBy: cycle)
            if x < T { let p = pass(x); return at(p.pos, speed: p.speed) }
            if x < T + H { return at(D, speed: 0) }
            if x < 2 * T + H { let p = pass(x - T - H); return at(D - p.pos, speed: p.speed) }
            return at(0, speed: 0)
        case .forward:
            let X = LoopPlayback.rewindFade
            let cycle = T + H + X
            let x = time.truncatingRemainder(dividingBy: cycle)
            if x < T { let p = pass(x); return at(p.pos, speed: p.speed) }
            if x < T + H { return at(D, speed: 0) }
            let u = (x - T - H) / X
            let m = u * u * (3 - 2 * u)
            return ClipSample(a: n - 1, b: 0, mix: m < 0.02 ? 0 : (m > 0.98 ? 1 : m))
        }
    }

    /// Decoded frame `i` (small cache; a failed decode returns the last good frame).
    func frame(_ i: Int) -> CGImage? {
        if let hit = lock.withLock({ cache.first { $0.index == i }?.image }) { return hit }
        guard i < frames.count, let image = FrameRenderer.decode(frames[i]) else { return lock.withLock { cache.last?.image } }
        lock.withLock {
            cache.append((i, image))
            if cache.count > 3 { cache.removeFirst(cache.count - 3) }
        }
        return image
    }

    func image(at t: Double) -> CGImage? {
        frame(index(at: t))
    }

    /// JPEG of a still (encoded on demand for webcam stills, which arrive as images).
    func stillJPEG() -> Data? {
        if let first = frames.first { return first }
        guard let image = lock.withLock({ cache.first?.image }) else { return nil }
        return JPEG.encode(image, quality: 0.92)
    }
}

/// How a loop freeze turns around at its ends.
struct LoopPlayback: Equatable {
    enum Mode: String, CaseIterable, Identifiable {
        // Stored in the settings ("loopTurnMode"); keep the raw values.
        case pingPong, forward
        var id: String { rawValue }
        var label: String {
            switch self {
            case .pingPong: "Hin und zurück"
            case .forward: "Nur vorwärts"
            }
        }
    }
    var mode: Mode = .pingPong
    /// Pause at each turning point, seconds.
    var hold: Double = 0
    /// 0: turns without slowing down (as before); 1: long, soft slowdown and start.
    var braking: Double = 0

    static let holdRange = 0.0 ... 2.0
    /// Longest speed ramp at full braking (capped to 45 % of the loop length).
    static let maxRamp = 0.9
    /// Forward mode: the jump from the end back to the start is crossfaded over this time.
    static let rewindFade = 0.3
}

/// Frame(s) to show for a loop position: `a`, or `a` blended towards `b` by `mix`.
struct ClipSample: Equatable {
    let a: Int
    let b: Int
    let mix: Double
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

/// Live picture with the freeze laid over it (alignment aid, app preview only).
struct AlignmentFrame {
    /// Geometry of the live output preview (same format, crop, bars and mirroring as the stream).
    let frame: PreviewFrame
    /// 0 … 1, nil if it could not be measured.
    let match: Double?
    let mode: AlignmentMode
}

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
        /// Strength of the "Schlechte Verbindung" transitions, fixed when the transition starts.
        let strength: Double
        /// "Netz erholt sich": breakdown before it (included in `duration`), handed-over height.
        var preroll = 0.0
        var fromHeight: Double?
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
    private let effects: LiveEffectsProcessor
    private var _loopPlayback = LoopPlayback()
    /// Alignment aid (preview only): set while it is shown, nil else.
    private var _alignment: AlignmentSettings?
    /// Output preview of the freeze frame sent last (reference "Gesendetes Bild").
    private var lastSentPreview: CGImage?
    private let aligner = AlignmentRenderer()
    private let alignLock = NSLock()
    /// Decoded first/last frame of a loop (reference "Erstes/Letztes Bild"), raw like the clip.
    private var alignRaw: (clip: UUID, index: Int, image: CGImage)?
    /// Its output preview, re-rendered now and then so LUT and format changes show.
    private var alignRendered: (clip: UUID, index: Int, at: Double, image: CGImage)?

    /// Turnaround of loop freezes (applies at once, also to a loop that is running).
    var loopPlayback: LoopPlayback {
        get { lock.withLock { _loopPlayback } }
        set { lock.withLock { _loopPlayback = newValue } }
    }

    /// Alignment aid in the app preview: while a freeze goes out (no transition running), every
    /// live frame is also drawn by the preview renderer and the freeze laid over it. Never sent.
    var alignment: AlignmentSettings? {
        get { lock.withLock { _alignment } }
        set { lock.withLock { _alignment = newValue } }
    }

    /// Output preview from the player (freeze and transitions). Called on the player queue.
    var onPreview: (@Sendable (PreviewFrame?) -> Void)?

    init(renderer: FrameRenderer, previewRenderer: FrameRenderer, adjuster: ImageAdjuster, sink: VirtualCameraSink,
         effects: LiveEffectsProcessor) {
        self.effects = effects
        self.renderer = renderer
        self.previewRenderer = previewRenderer
        self.adjuster = adjuster
        self.sink = sink
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    /// A live frame of the active source (raw, before LUT). Returns the adjusted live image for
    /// the preview and, when live is what goes out right now, the output preview.
    /// While the alignment aid is on, also the live picture with the freeze laid over it.
    func live(_ raw: CGImage, jpeg: Data?) -> (image: CGImage, output: PreviewFrame?, aligned: AlignmentFrame?) {
        let (liveOut, align): (Bool, AlignmentJob?) = lock.withLock {
            lastLive = raw
            lastLiveJPEG = jpeg
            if case .live = current, fade == nil { return (true, nil) }
            guard let settings = _alignment, fade == nil, case .clip(let clip, _) = current else { return (false, nil) }
            return (false, AlignmentJob(settings: settings, clip: clip, sent: lastSentPreview))
        }
        let image = adjuster.apply(raw)
        guard liveOut else { return (image, nil, align.flatMap { alignmentFrame(live: image, $0) }) }
        // Permanent effects only on what is sent (the "live" inset stays clean).
        let sent = effects.apply(image)
        let output: PreviewFrame? = renderLock.withLock {
            // A switch to a freeze or a transition may have happened while adjusting: then the
            // player owns the output, and this stale live frame must not land after its first frame.
            guard showsLive else { return nil }
            for buffer in renderer.render(sent) { sink.send(buffer) }
            return previewRenderer.renderPreview(sent)
        }
        return (image, output, nil)
    }

    private struct AlignmentJob {
        let settings: AlignmentSettings
        let clip: FreezeClip
        let sent: CGImage?
    }

    /// Live (adjusted, without permanent effects) drawn like the output, the freeze over it.
    /// Runs on the source's frame thread, at preview size only, and never touches the sink or
    /// `renderLock`: the stream is driven by the player timer meanwhile and does not wait for it.
    private func alignmentFrame(live: CGImage, _ job: AlignmentJob) -> AlignmentFrame? {
        guard let livePreview = previewRenderer.renderPreview(live),
              let reference = alignmentReference(job) else { return nil }
        let area = livePreview.imageRect.intersection(livePreview.windowRect)
        guard let result = aligner.compose(live: livePreview.image, reference: reference, settings: job.settings,
                                           area: area.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : area)
        else { return nil }
        return AlignmentFrame(frame: PreviewFrame(image: result.image, imageRect: livePreview.imageRect,
                                                  windowRect: livePreview.windowRect),
                              match: result.match, mode: job.settings.mode)
    }

    /// The freeze picture to align to: the frame sent last, or the first/last frame of a loop
    /// (decoded here once, so the player's decode cache is left alone).
    private func alignmentReference(_ job: AlignmentJob) -> CGImage? {
        let clip = job.clip
        guard job.settings.reference != .current, clip.isLoop else { return job.sent }
        let index = job.settings.reference == .first ? 0 : clip.frames.count - 1
        let now = Self.now()
        return alignLock.withLock { () -> CGImage? in
            if let r = alignRendered, r.clip == clip.id, r.index == index, now - r.at < 0.5 { return r.image }
            var raw = alignRaw.flatMap { $0.clip == clip.id && $0.index == index ? $0.image : nil }
            if raw == nil, let decoded = FrameRenderer.decode(clip.frames[index]) {
                raw = decoded
                alignRaw = (clip.id, index, decoded)
            }
            // LUT and image adjustments like the output; no permanent effects (they are random per frame).
            guard let raw, let preview = previewRenderer.renderPreview(adjuster.apply(raw)) else { return job.sent }
            alignRendered = (clip.id, index, now, preview.image)
            return preview.image
        }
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
                fade = Fade(from: current, start: Self.now(), duration: t.duration + max(t.preroll, 0), kind: t.kind,
                            seed: UInt64.random(in: .min ... .max), strength: FreezeTransition.connectionStrength,
                            preroll: max(t.preroll, 0), fromHeight: t.fromHeight)
            } else {
                fade = nil
            }
            current = content
            lastSentPreview = nil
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

    private func image(of content: Content, now: Double, live: CGImage?, playback: LoopPlayback) -> CGImage? {
        switch content {
        case .live: return live
        case .clip(let clip, let start):
            let s = clip.sample(at: now - start, playback: playback)
            guard let a = clip.frame(s.a) else { return nil }
            guard s.mix > 0, s.b != s.a, let b = clip.frame(s.b) else { return a }
            if s.mix >= 1 { return b }
            // In between two frames (slow motion near a turning point, or the rewind crossfade).
            let rect = CGRect(x: 0, y: 0, width: a.width, height: a.height)
            var bi = CIImage(cgImage: b)
            if b.width != a.width || b.height != a.height {
                bi = bi.transformed(by: CGAffineTransform(scaleX: rect.width / bi.extent.width, y: rect.height / bi.extent.height))
            }
            let mixed = CIImage(cgImage: a).applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: bi, kCIInputTimeKey: s.mix,
            ])
            return ciContext.createCGImage(mixed, from: rect, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? a
        }
    }

    /// Player tick (on `queue`): renders the freeze or the transition. Stops itself once plain
    /// live is shown again (live frames drive the output then).
    private func tick() {
        let now = Self.now()
        let (content, fade, live, playback): (Content, Fade?, CGImage?, LoopPlayback) = lock.withLock {
            if let f = self.fade, now - f.start >= f.duration { self.fade = nil }
            if case .live = current, self.fade == nil {
                timer?.cancel()
                timer = nil
                return (.live, nil, nil, _loopPlayback)
            }
            return (current, self.fade, lastLive, _loopPlayback)
        }
        if case .live = content, fade == nil { return }
        var frame = image(of: content, now: now, live: live, playback: playback)
        if let fade {
            let elapsed = max(now - fade.start, 0)
            frame = blend(image(of: fade.from, now: now, live: live, playback: playback), frame, progress: min(elapsed / fade.duration, 1),
                          elapsed: elapsed, duration: fade.duration, kind: fade.kind, seed: fade.seed, strength: fade.strength,
                          preroll: fade.preroll, fromHeight: fade.fromHeight)
        }
        guard let frame else { return }
        let adjusted = effects.apply(adjuster.apply(frame))
        let output: PreviewFrame?? = renderLock.withLock {
            // Plain live took over meanwhile (only after a switch back without transition).
            if showsLive { return .none }
            for buffer in renderer.render(adjusted) { sink.send(buffer) }
            return .some(previewRenderer.renderPreview(adjusted))
        }
        guard let output else { return }
        if fade == nil, let image = output?.image { lock.withLock { lastSentPreview = image } }
        onPreview?(output)
    }

    /// Blends two raw frames (sizes may differ: `from` is scaled to fill `to`). A missing frame
    /// counts as black. Works on the raw source picture, before LUT, format crop and passe-partout:
    /// the effects fill exactly the visible picture and the bars stay clean.
    private func blend(_ from: CGImage?, _ to: CGImage?, progress p: Double, elapsed: Double, duration: Double,
                       kind: FreezeTransitionKind, seed: UInt64, strength: Double,
                       preroll: Double = 0, fromHeight: Double? = nil) -> CGImage? {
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
                                        progress: p, elapsed: elapsed, seed: seed, duration: duration, strength: strength,
                                        preroll: preroll, fromHeight: fromHeight)
        return ciContext.createCGImage(result, from: rect, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
