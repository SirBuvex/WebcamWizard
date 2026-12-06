import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import LumixPTP
import UniformTypeIdentifiers

/// One camera setting as shown in the UI.
struct SettingState: Identifiable {
    let setting: LumixSetting
    var current: UInt32
    var allowed: [UInt32]
    var id: String { setting.id }
}

/// One log line; repeated messages are folded into a counter.
struct LogLine: Identifiable, Equatable {
    let id: Int
    let text: String
    var count = 1
    var display: String { count > 1 ? "\(text) ×\(count)" : text }
}

/// Live preview state, kept separate from `AppModel` so 30 frames per second only redraw
/// the preview and not the whole settings column with its wheels.
@MainActor
final class PreviewState: ObservableObject {
    /// Last camera image (after LUT/contrast), before formatting.
    @Published var image: CGImage?
    /// What the virtual camera gets (bars, transition), drawn by its own preview renderer.
    @Published var output: PreviewFrame?
    /// Alignment aid: live picture with the freeze laid over it (only while it is on).
    @Published var alignment: AlignmentFrame?
    @Published var fps: Double = 0
}

@MainActor
final class AppModel: ObservableObject {
    @Published var cameraName: String?
    @Published private(set) var log: [LogLine] = []
    @Published var liveViewOn = false
    /// True between "live view started" and the first frame.
    @Published var liveViewStarting = false
    @Published var settings: [SettingState] = []
    /// Bumped on every settings refresh, so the wheels snap back to the camera's real value
    /// even when it did not change (e.g. after the camera rejected a value).
    @Published private(set) var settingsRevision = 0
    /// Last failed camera command, shown under the wheels until the next success.
    @Published var lastCommandError: String?
    @Published var liveViewSizes: [LiveViewSize] = []
    /// Pixel size of the frames actually arriving; only published when it changes.
    @Published private(set) var frameDimensions: CGSize?
    @Published var sinkConnected = false
    /// AF area the camera reports (centre and size, 0…1000), shown as a frame in the preview.
    @Published private(set) var afArea: AFArea?
    @Published var showAFArea: Bool = UserDefaults.standard.object(forKey: "showAFArea") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showAFArea, forKey: "showAFArea") }
    }
    /// Format the video app has opened on the virtual camera (read back from the extension).
    @Published private(set) var clientFormat = LumixCamShared.wide
    /// Set when the camera is connected but delivers no frames or stopped answering.
    @Published var connectionProblem: String?
    @Published var mirror: Bool {
        didSet { renderer.mirror = mirror; previewRenderer.mirror = mirror; UserDefaults.standard.set(mirror, forKey: "mirror") }
    }

    /// Aspect ratio of the virtual camera: a preset label ("16:9", "4:3", …) or the key of a
    /// custom camera (`CustomSlot.key`: "customA", "customB").
    @Published var outputAspect: String {
        didSet { UserDefaults.standard.set(outputAspect, forKey: "outputAspect"); publishOutputFormat() }
    }
    /// Ratio of custom camera A as entered (e.g. 5 : 4, 2.35 : 1 or pixels 1280 : 1024). The
    /// defaults keys are those of the single custom ratio of version 1.1 (migrated to A).
    @Published var customRatioWidth: Double {
        didSet { UserDefaults.standard.set(customRatioWidth, forKey: "customRatioWidth"); publishOutputFormat() }
    }
    @Published var customRatioHeight: Double {
        didSet { UserDefaults.standard.set(customRatioHeight, forKey: "customRatioHeight"); publishOutputFormat() }
    }
    /// Ratio of custom camera B as entered.
    @Published var customBRatioWidth: Double {
        didSet { UserDefaults.standard.set(customBRatioWidth, forKey: "customBRatioWidth"); publishOutputFormat() }
    }
    @Published var customBRatioHeight: Double {
        didSet { UserDefaults.standard.set(customBRatioHeight, forKey: "customBRatioHeight"); publishOutputFormat() }
    }
    /// true: fill the output format (crop); false: whole camera image with black bars.
    @Published var outputFill: Bool {
        didSet { UserDefaults.standard.set(outputFill, forKey: "outputFill"); publishOutputFormat() }
    }
    /// Passe-partout: the camera keeps its format (the chosen ratio); black bars show a window of
    /// the passe-partout format inside it. Content, not format. Off by default.
    @Published var passepartout: Bool {
        didSet { UserDefaults.standard.set(passepartout, forKey: "passepartout"); publishOutputFormat() }
    }
    /// Ratio of the passe-partout window: a preset label or a custom key ("customA"/"customB").
    /// Can be chosen while the passe-partout is off; it only takes effect when switched on.
    @Published var passepartoutFormat: String {
        didSet { UserDefaults.standard.set(passepartoutFormat, forKey: "passepartoutFormat"); publishOutputFormat() }
    }
    /// Transition of the passe-partout bars (on/off and format change). Default: the behaviour of
    /// 1.4.1 ("Standard (sanftes Federn)"), so nothing changes without touching it.
    @Published var passepartoutTransition: MatteTransition {
        didSet { UserDefaults.standard.set(passepartoutTransition.rawValue, forKey: "passepartoutTransition"); applyTransition() }
    }
    /// Duration per transition (seconds), only for those changed from their default.
    @Published private var transitionDurations: [String: Double] {
        didSet { UserDefaults.standard.set(transitionDurations, forKey: "passepartoutTransitionDurations"); applyTransition() }
    }
    /// Duration of the chosen transition (stored per transition).
    var transitionDuration: Double {
        get { transitionDurations[passepartoutTransition.rawValue] ?? passepartoutTransition.defaultDuration }
        set {
            let r = passepartoutTransition.durationRange
            transitionDurations[passepartoutTransition.rawValue] = min(max(newValue, r.lowerBound), r.upperBound)
        }
    }
    /// Color of the bars (global, for all transitions; also the edges of "Ganzes Bild").
    @Published var barColor: BarColor {
        didSet {
            UserDefaults.standard.set([barColor.r, barColor.g, barColor.b], forKey: "passepartoutBarColor")
            renderer.barColor = barColor
            previewRenderer.barColor = barColor
        }
    }
    private func applyTransition() {
        let t = (passepartoutTransition, transitionDuration)
        renderer.transition = t
        previewRenderer.transition = t
    }

    /// Key of the own passe-partout ratio in `passepartoutFormat` ("Eigenes …").
    static let passepartoutCustomKey = "passepartoutCustom"
    /// Own passe-partout ratio as last taken over with ⏎ (any positive ratio, no camera limits).
    /// Typing in the fields changes nothing; only `commitPassepartoutCustom` sets these.
    @Published private(set) var passepartoutCustomWidth: Double {
        didSet { UserDefaults.standard.set(passepartoutCustomWidth, forKey: "passepartoutCustomWidth") }
    }
    @Published private(set) var passepartoutCustomHeight: Double {
        didSet { UserDefaults.standard.set(passepartoutCustomHeight, forKey: "passepartoutCustomHeight") }
    }
    /// Last valid own ratio (kept while the input is invalid).
    @Published private(set) var passepartoutCustomAspect: Double {
        didSet { UserDefaults.standard.set(passepartoutCustomAspect, forKey: "passepartoutCustomAspect"); publishOutputFormat() }
    }
    /// Ratio of two entered numbers if usable (positive, finite), else nil.
    static func validRatio(_ w: Double, _ h: Double) -> Double? {
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return nil }
        let r = w / h
        return r.isFinite && r > 0 ? r : nil
    }
    /// The entered own ratio is valid.
    var passepartoutCustomValid: Bool { Self.validRatio(passepartoutCustomWidth, passepartoutCustomHeight) != nil }
    /// Takes over an own ratio entered in the fields (on ⏎): both numbers at once, so the bars
    /// move only once, with the chosen transition. Invalid input changes nothing (returns false).
    @discardableResult
    func commitPassepartoutCustom(width: Double, height: Double) -> Bool {
        guard let r = Self.validRatio(width, height) else { return false }
        passepartoutCustomWidth = width
        passepartoutCustomHeight = height
        if r != passepartoutCustomAspect { passepartoutCustomAspect = r }
        return true
    }
    /// Cameras a video app still streams from with an older setting (format or crop/bars); they
    /// keep it until the app closes them.
    @Published private(set) var lockedCameras: [RenderTarget] = []
    /// Real names of the A/B cameras as published by the system right now (CoreMediaIO), so the
    /// app can show when a camera still has its old name (streamed, frozen until closed).
    @Published private(set) var publishedSlotNames: [LumixCamShared.CustomSlot: String] = [:]

    /// Size and name of custom camera A or B (nil for invalid input).
    func slotConfig(_ slot: LumixCamShared.CustomSlot) -> LumixCamShared.SlotConfig? {
        slot == .a ? LumixCamShared.slotConfig(customRatioWidth, customRatioHeight, slot: .a)
                   : LumixCamShared.slotConfig(customBRatioWidth, customBRatioHeight, slot: .b)
    }
    /// Valid settings of A and B; both cameras exist with these, chosen or not.
    var slotConfigs: [LumixCamShared.SlotConfig] { LumixCamShared.CustomSlot.allCases.compactMap(slotConfig) }

    /// Custom camera chosen in the picker, if any.
    var chosenSlot: LumixCamShared.CustomSlot? { LumixCamShared.CustomSlot.allCases.first { $0.key == outputAspect } }

    /// Format of the chosen ratio itself (without passe-partout). Invalid custom input keeps 16:9.
    var contentFormat: LumixCamShared.OutputFormat {
        if let slot = chosenSlot { return slotConfig(slot)?.format ?? LumixCamShared.wide }
        return LumixCamShared.presets.first { $0.label == outputAspect }?.format ?? LumixCamShared.wide
    }

    /// Aspect ratio of the picture: the chosen ratio (for A/B as entered, not the pixel size).
    var contentAspect: Double { aspect(ofChoice: outputAspect) ?? contentFormat.aspect }

    /// Ratio of a preset label or A/B key (A/B as entered, clamped); nil if unknown or invalid.
    func aspect(ofChoice key: String) -> Double? {
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == key }) {
            guard slotConfig(slot) != nil else { return nil }
            let (w, h) = slot == .a ? (customRatioWidth, customRatioHeight) : (customBRatioWidth, customBRatioHeight)
            let r = LumixCamShared.aspectRange
            return min(max(w / h, r.lowerBound), r.upperBound)
        }
        return LumixCamShared.presets.first { $0.label == key }?.format.aspect
    }

    /// Label of a preset label or A/B key ("16:9", or the ratio entered for A/B).
    func ratioLabel(ofChoice key: String) -> String {
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == key }) {
            return slotConfig(slot)?.label ?? slot.displayName
        }
        return key
    }

    /// Ratio of the passe-partout window. No camera limits: own ratio (last valid), A/B as
    /// entered without the camera clamp; invalid A/B input: 16:9.
    var passepartoutAspect: Double {
        if passepartoutFormat == Self.passepartoutCustomKey { return passepartoutCustomAspect }
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == passepartoutFormat }) {
            let (w, h) = slot == .a ? (customRatioWidth, customRatioHeight) : (customBRatioWidth, customBRatioHeight)
            return Self.validRatio(w, h) ?? LumixCamShared.wide.aspect
        }
        return aspect(ofChoice: passepartoutFormat) ?? LumixCamShared.wide.aspect
    }

    private static let ratioNumber = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2)).grouping(.never)
    /// "W:H" of two entered numbers.
    static func ratioText(_ w: Double, _ h: Double) -> String { "\(w.formatted(ratioNumber)):\(h.formatted(ratioNumber))" }

    /// Label of the passe-partout format ("16:9", the ratio entered for A/B or the own ratio).
    var passepartoutLabel: String {
        if passepartoutFormat == Self.passepartoutCustomKey {
            return passepartoutCustomValid ? Self.ratioText(passepartoutCustomWidth, passepartoutCustomHeight)
                                           : Self.ratioText(passepartoutCustomAspect, 1)
        }
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == passepartoutFormat }) {
            let (w, h) = slot == .a ? (customRatioWidth, customRatioHeight) : (customBRatioWidth, customBRatioHeight)
            return Self.validRatio(w, h) != nil ? Self.ratioText(w, h) : "16:9"
        }
        return ratioLabel(ofChoice: passepartoutFormat)
    }

    /// Passe-partout for the renderer, nil when off or when it equals the camera format (no bars).
    var passepartoutSetting: Passepartout? {
        guard passepartout, passepartoutFormat != outputAspect else { return nil }
        return Passepartout(base: contentFormat, aspect: passepartoutAspect)
    }

    /// Pixel size of the camera to choose: always the chosen ratio; the passe-partout never changes it.
    var outputFormat: LumixCamShared.OutputFormat { contentFormat }

    /// Ratio shown for the current choice ("16:9", or the ratio entered for A/B).
    var outputRatioLabel: String {
        if let slot = chosenSlot, let c = slotConfig(slot) { return c.label }
        return contentFormat.ratioLabel
    }

    /// Name of the camera the video app has to pick for the current choice.
    var outputCameraName: String { cameraName(for: outputFormat) }

    /// Name of the camera that gets frames of this size.
    /// An older A/B size still streamed: the name the system really publishes for it, if known.
    func cameraName(for format: LumixCamShared.OutputFormat) -> String {
        let slots = slotConfigs
        if !slots.contains(where: { $0.format == format }), let slot = LumixCamShared.slot(ofSize: format),
           let published = publishedSlotNames[slot] {
            return published
        }
        return LumixCamShared.cameraName(for: format, slots: slots)
    }

    /// Applies a changed setting to new cameras only: cameras that stream right now are locked
    /// with their current setting first (on the sink's control queue, in order with the polling).
    private func publishOutputFormat() {
        let target = RenderTarget(format: outputFormat, fill: outputFill)
        let matte = passepartoutSetting
        let slots = slotConfigs
        let sink = self.sink, renderer = self.renderer
        // The preview shows the stream's setting again (a running "▶︎ Vorschau" stops).
        stopTransitionDemo()
        previewRenderer.passepartout = matte
        previewRenderer.wanted = target
        guard !isPreview else {
            renderer.passepartout = matte
            renderer.wanted = target
            return
        }
        guard rendererReady else {
            // At start: the sink must know A/B too, or it would announce no custom cameras to
            // the extension until a setting changes (the periodic sync resends what it holds).
            renderer.passepartout = matte
            renderer.wanted = target
            sink.controlQueue.async { sink.pushCustomSlots(slots) }
            return
        }
        sink.controlQueue.async { [weak self] in
            Self.syncStreamingCameras(sink: sink, renderer: renderer)
            // The passe-partout is content, not format: it is not frozen, every camera of the
            // chosen size (also a streamed one) animates to it with the next frames.
            renderer.passepartout = matte
            renderer.wanted = target
            // A/B first, so the extension knows a chosen A/B size before it is wanted.
            sink.pushCustomSlots(slots)
            sink.setWantedFormat(target.format)
            let locked = Self.lockedDisplay(renderer)
            Task { @MainActor in self?.updateLocked(locked) }
        }
    }
    /// False during init, where no camera can be locked yet.
    private var rendererReady = false

    /// Reads which cameras apps stream from and locks/unlocks them in the renderer. Runs on the
    /// sink's control queue. Not readable (no connection, old extension): no locks.
    nonisolated private static func syncStreamingCameras(sink: VirtualCameraSink, renderer: FrameRenderer) {
        let streaming = sink.streamingFormats() ?? []
        let wanted = renderer.wanted
        var locked = renderer.locked
        // A camera that starts streaming keeps the setting it started with. (If the app was
        // restarted meanwhile, its crop/bars are unknown: the current one is used.)
        for format in streaming where locked[format] == nil { locked[format] = wanted.fill }
        for format in locked.keys where !streaming.contains(format) { locked[format] = nil }
        if locked != renderer.locked { renderer.locked = locked }
        sink.pushCustomSlots() // resent only after a (re)connect
        sink.setWantedFormat(wanted.format)
    }

    nonisolated private static func lockedDisplay(_ renderer: FrameRenderer) -> [RenderTarget] {
        let wanted = renderer.wanted
        return FrameRenderer.targets(wanted: wanted, locked: renderer.locked).filter { $0 != wanted }
            .sorted { ($0.format.width, $0.format.height) < ($1.format.width, $1.format.height) }
    }

    private func updateLocked(_ locked: [RenderTarget]) {
        if lockedCameras != locked { lockedCameras = locked }
    }

    private var streamingCheckRunning = false

    /// Polled every second: which cameras stream, so locked cameras get frames only while used.
    private func checkStreamingCameras() {
        guard sinkConnected, !streamingCheckRunning else {
            if !sinkConnected, !lockedCameras.isEmpty { renderer.locked = [:]; lockedCameras = [] }
            if !sinkConnected, !publishedSlotNames.isEmpty { publishedSlotNames = [:] }
            return
        }
        streamingCheckRunning = true
        let sink = self.sink, renderer = self.renderer
        sink.controlQueue.async { [weak self] in
            Self.syncStreamingCameras(sink: sink, renderer: renderer)
            let locked = Self.lockedDisplay(renderer)
            let names = VirtualCameraSink.publishedSlotNames()
            Task { @MainActor in
                self?.streamingCheckRunning = false
                self?.updateLocked(locked)
                if self?.publishedSlotNames != names { self?.publishedSlotNames = names }
            }
        }
    }

    // MARK: Source and freeze state

    /// Picture source: the Lumix (as before) or a webcam. Stored as "lumix" / "webcam:<uniqueID>".
    @Published private(set) var source = VideoSource(storageKey: UserDefaults.standard.string(forKey: "videoSource"))

    enum FreezeMode: String, CaseIterable, Identifiable {
        case still, loop
        var id: String { rawValue }
        var label: String { self == .still ? "Standbild" : "Kurze Schleife" }
    }
    /// True while the virtual camera shows a freeze instead of the live picture.
    @Published private(set) var freezeActive = false {
        didSet { if freezeActive != oldValue { AlignmentAidController.shared.freezeChanged(active: freezeActive) } }
    }
    /// Gallery entry shown right now (also a fresh freeze once saved under the same ID).
    @Published private(set) var activeFreezeID: UUID?
    @Published private(set) var activeFreezeIsLoop = false
    /// "Übergang testen" is running (a short unsaved freeze, then back to live).
    @Published private(set) var freezeTesting = false
    private var freezeTestToken = 0
    @Published var freezeMode = FreezeMode(rawValue: UserDefaults.standard.string(forKey: "freezeMode") ?? "") ?? .still {
        didSet { UserDefaults.standard.set(freezeMode.rawValue, forKey: "freezeMode"); configureRecorder() }
    }
    /// Length of the loop (seconds of the past that are played forward and backward).
    @Published var loopSeconds = min(max(UserDefaults.standard.object(forKey: "freezeLoopSeconds") as? Double ?? 3, 1), LoopRecorder.maxSeconds) {
        didSet { UserDefaults.standard.set(loopSeconds, forKey: "freezeLoopSeconds"); configureRecorder() }
    }
    /// Transition when going back to live (a fresh freeze cuts). Keys kept from 1.6 (then also
    /// used for gallery sends).
    @Published var freezeTransition = FreezeTransition(
        kind: FreezeTransitionKind(rawValue: UserDefaults.standard.string(forKey: "freezeTransitionKind") ?? "") ?? .crossfade,
        duration: min(max(UserDefaults.standard.object(forKey: "freezeTransitionDuration") as? Double ?? 0.8, FreezeTransition.durationRange.lowerBound),
                      FreezeTransition.durationRange.upperBound)) {
        didSet {
            UserDefaults.standard.set(freezeTransition.kind.rawValue, forKey: "freezeTransitionKind")
            UserDefaults.standard.set(freezeTransition.duration, forKey: "freezeTransitionDuration")
        }
    }
    /// Transition into a freeze sent from the gallery (one setting for the whole gallery). On the
    /// first start with this setting it takes over the "back to live" transition.
    @Published var galleryTransition: FreezeTransition {
        didSet {
            UserDefaults.standard.set(galleryTransition.kind.rawValue, forKey: "galleryTransitionKind")
            UserDefaults.standard.set(galleryTransition.duration, forKey: "galleryTransitionDuration")
        }
    }

    private static func storedGalleryTransition() -> FreezeTransition {
        let d = UserDefaults.standard
        if d.string(forKey: "galleryTransitionKind") == nil {
            // First start with a separate gallery transition: copy the shared one.
            d.set(d.string(forKey: "freezeTransitionKind") ?? FreezeTransitionKind.crossfade.rawValue, forKey: "galleryTransitionKind")
            d.set(d.object(forKey: "freezeTransitionDuration") as? Double ?? 0.8, forKey: "galleryTransitionDuration")
        }
        return FreezeTransition(
            kind: FreezeTransitionKind(rawValue: d.string(forKey: "galleryTransitionKind") ?? "") ?? .crossfade,
            duration: min(max(d.object(forKey: "galleryTransitionDuration") as? Double ?? 0.8, FreezeTransition.durationRange.lowerBound),
                          FreezeTransition.durationRange.upperBound))
    }

    /// How a loop freeze turns around (ping-pong or forward only, hold, braking).
    @Published var loopPlayback = LoopPlayback(
        mode: LoopPlayback.Mode(rawValue: UserDefaults.standard.string(forKey: "loopTurnMode") ?? "") ?? .pingPong,
        hold: min(max(UserDefaults.standard.object(forKey: "loopTurnHold") as? Double ?? 0, LoopPlayback.holdRange.lowerBound),
                  LoopPlayback.holdRange.upperBound),
        braking: min(max(UserDefaults.standard.object(forKey: "loopTurnBraking") as? Double ?? 0, 0), 1)) {
        didSet {
            UserDefaults.standard.set(loopPlayback.mode.rawValue, forKey: "loopTurnMode")
            UserDefaults.standard.set(loopPlayback.hold, forKey: "loopTurnHold")
            UserDefaults.standard.set(loopPlayback.braking, forKey: "loopTurnBraking")
            stage.loopPlayback = loopPlayback
        }
    }

    let preview = PreviewState()
    let installer = ExtensionInstaller()

    /// Live view size matching the frames actually arriving (the camera's own query is unreliable).
    var currentLiveViewSize: LiveViewSize? {
        guard let d = frameDimensions else { return nil }
        return liveViewSizes.first { CGFloat($0.width) == d.width && CGFloat($0.height) == d.height }
    }

    private let finder = LumixCameraFinder()
    private var camera: LumixCamera?
    /// Incremented for every new or dropped session; work started for an older session is discarded.
    private var session = 0
    // Monotonic times (seconds since boot): a wall clock change (NTP, time zone, manual) must
    // not make the health check report a frozen picture.
    private var connectedAt = -Double.infinity
    private var lastFrameAt = -Double.infinity
    /// Last frame of the active source, Lumix or webcam (the Lumix-only `lastFrameAt` feeds the
    /// health check). Decides whether the transition demo has to draw its test picture itself.
    private var lastSourceFrameAt = -Double.infinity
    private var autoReconnects = 0
    private var refreshToken = 0
    private var lastSinkFailure: String?
    private var lastFingerprint: Data?
    private var checkingChanges = false
    /// Session whose settings refresh loop is running; further requests are coalesced into it.
    private var refreshRunning: Int?
    private var refreshQueued = false
    /// Bumped by every live view on/off request; an older request that finishes later is ignored.
    private var liveViewRequest = 0
    private var sinkCheckRunning = false
    private let renderer = FrameRenderer()
    /// Own renderer for the app preview: same drawing as the stream, reduced size, never sent.
    private let previewRenderer = FrameRenderer()
    private var demoTask: Task<Void, Never>?
    /// True while "▶︎ Vorschau" plays a transition in the preview only.
    @Published private(set) var demoPlaying = false
    private let adjuster = ImageAdjuster()

    /// LUT and contrast settings; applied to preview and virtual camera alike.
    @Published var adjustments = ImageAdjustments() {
        didSet {
            adjuster.settings = adjustments
            saveAdjustments()
        }
    }
    /// File name of the loaded LUT, for display.
    @Published private(set) var lutName: String?
    /// Full path of the loaded LUT (to mark it in the browser).
    @Published private(set) var lutPath: String?
    let lutLibrary = LUTLibrary()

    enum OutputProfile: String, CaseIterable, Identifiable {
        case camera, rec709
        var id: String { rawValue }
        var label: String { self == .camera ? "Wie Kamera" : "Rec.709 (aus Log umwandeln)" }
    }

    /// Rec.709: a log image from the camera (V-Log, ARRI LogC3) is converted automatically.
    @Published var outputProfile: OutputProfile = .camera {
        didSet {
            UserDefaults.standard.set(outputProfile.rawValue, forKey: "outputProfile")
            updateConversion()
        }
    }
    private var conversionCache: [LogProfile: CubeLUT] = [:]

    /// Log profile the conversion currently uses, if any.
    var activeConversion: LogProfile? {
        guard source == .lumix, outputProfile == .rec709, let style = photoStyle else { return nil }
        return LogProfile(photoStyle: style.current)
    }

    private func updateConversion() {
        let lut = activeConversion.map { profile in
            conversionCache[profile] ?? { let l = profile.rec709LUT(); conversionCache[profile] = l; return l }()
        }
        if adjustments.conversion != lut { adjustments.conversion = lut }
    }
    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }
    private let sink = VirtualCameraSink()
    /// Live/freeze switch, transitions, adjustments and rendering for every source.
    private lazy var stage = OutputStage(renderer: renderer, previewRenderer: previewRenderer, adjuster: adjuster, sink: sink,
                                         effects: LiveEffectsController.shared.processor)
    /// Ring buffer of the last seconds (only while the loop freeze is chosen).
    private let recorder = LoopRecorder()
    let webcam: WebcamController
    let freezes: FreezeLibrary
    /// Preview/render model (`init(preview:)`): no camera, USB, webcam, sink, timers or installer.
    let isPreview: Bool
    private var webcamFrames = 0
    private var webcamWindowStart = 0.0
    private var pumpTask: Task<Void, Never>?
    private var timers: [Timer] = []
    private var nextLogID = 0
    /// True while the live view size is being changed (picker disabled meanwhile).
    @Published private(set) var changingSize = false
    /// Identifies the running size change; a size change of a dropped session must not clear
    /// `changingSize` for a newer one.
    private var sizeChange = 0
    /// True while the camera report collects its data (button disabled meanwhile).
    @Published private(set) var reportRunning = false
    /// True while the report has live view started for itself (live view off otherwise).
    private var reportOwnsLiveView = false

    /// The real app model: finds the Lumix, connects the virtual camera, runs the timers.
    convenience init() {
        self.init(scenario: nil)
    }

    /// Model for previews and the offscreen render harness: shows `scenario` with a synthetic
    /// picture and starts no hardware (no USB, camera, webcam, sink, timers, installer).
    convenience init(preview scenario: PreviewScenario) {
        self.init(scenario: scenario)
    }

    private init(scenario: PreviewScenario?) {
        let defaults = UserDefaults.standard
        isPreview = scenario != nil
        if let scenario {
            webcam = WebcamController(preview: scenario)
            freezes = FreezeLibrary(previewItems: scenario.galleryItems)
            galleryTransition = FreezeTransition(kind: .crossfade, duration: 0.8)
        } else {
            webcam = WebcamController()
            freezes = FreezeLibrary()
            galleryTransition = Self.storedGalleryTransition()
        }
        mirror = defaults.bool(forKey: "mirror")
        // Version 1.1 had one custom camera ("custom"): it becomes A, with its ratio.
        let storedAspect = defaults.string(forKey: "outputAspect").map { $0 == "custom" ? LumixCamShared.CustomSlot.a.key : $0 }
        if let aspect = storedAspect,
           LumixCamShared.CustomSlot.allCases.contains(where: { $0.key == aspect })
            || LumixCamShared.presets.contains(where: { $0.label == aspect }) {
            outputAspect = aspect
            outputFill = defaults.object(forKey: "outputFill") as? Bool ?? true
        } else {
            // Migration from the old switch "fill16x9": on = 16:9 cropped, off = 4:3 whole image.
            let old = defaults.object(forKey: "fill16x9") as? Bool ?? true
            outputAspect = old ? "16:9" : "4:3"
            outputFill = old
        }
        customRatioWidth = defaults.object(forKey: "customRatioWidth") as? Double ?? 5
        customRatioHeight = defaults.object(forKey: "customRatioHeight") as? Double ?? 4
        customBRatioWidth = defaults.object(forKey: "customBRatioWidth") as? Double ?? 2.35
        customBRatioHeight = defaults.object(forKey: "customBRatioHeight") as? Double ?? 1
        // New in 1.4: off unless switched on. Passe-partout format: 1.4.1 key, else the 1.4 "base"
        // (also a ratio like 16:9), else 16:9.
        passepartout = defaults.object(forKey: "passepartout") as? Bool ?? false
        let storedFormat = defaults.string(forKey: "passepartoutFormat") ?? defaults.string(forKey: "passepartoutBase") ?? ""
        let knownFormat = LumixCamShared.presets.contains { $0.label == storedFormat }
            || LumixCamShared.CustomSlot.allCases.contains { $0.key == storedFormat }
            || storedFormat == Self.passepartoutCustomKey
        passepartoutFormat = knownFormat ? storedFormat : LumixCamShared.presets[0].label
        let customW = defaults.object(forKey: "passepartoutCustomWidth") as? Double ?? 32
        let customH = defaults.object(forKey: "passepartoutCustomHeight") as? Double ?? 9
        let storedCustom = defaults.object(forKey: "passepartoutCustomAspect") as? Double ?? 0
        passepartoutCustomAspect = Self.validRatio(storedCustom, 1) ?? Self.validRatio(customW, customH) ?? 32.0 / 9
        passepartoutCustomWidth = customW
        passepartoutCustomHeight = customH
        passepartoutTransition = MatteTransition(rawValue: defaults.string(forKey: "passepartoutTransition") ?? "") ?? .standard
        transitionDurations = defaults.dictionary(forKey: "passepartoutTransitionDurations") as? [String: Double] ?? [:]
        if let c = defaults.array(forKey: "passepartoutBarColor") as? [Double], c.count == 3 {
            barColor = BarColor(r: c[0], g: c[1], b: c[2])
        } else {
            barColor = .black
        }
        if let scenario {
            // Fixed values instead of the stored ones (assignments in init skip the didSet writes).
            mirror = false
            outputAspect = scenario.outputAspect
            outputFill = true
            customRatioWidth = 5
            customRatioHeight = 4
            customBRatioWidth = 2.35
            customBRatioHeight = 1
            passepartout = scenario.passepartout
            passepartoutFormat = scenario.passepartoutFormat
            passepartoutTransition = .standard
            transitionDurations = [:]
            barColor = .black
            freezeMode = scenario.freeze == .loop ? .loop : .still
            loopSeconds = 3
            freezeTransition = FreezeTransition(kind: .crossfade, duration: 0.8)
            loopPlayback = LoopPlayback()
            showAFArea = true
            source = scenario.videoSource
        } else {
            loadAdjustments()
        }
        publishOutputFormat()
        rendererReady = true
        outputProfile = scenario != nil ? .camera : OutputProfile(rawValue: defaults.string(forKey: "outputProfile") ?? "") ?? .camera
        renderer.mirror = mirror
        previewRenderer.mirror = mirror
        renderer.barColor = barColor
        previewRenderer.barColor = barColor
        applyTransition()
        if let scenario {
            showPreview(scenario)
            return
        }
        setUpSourcesAndFreeze()

        finder.onLog = { [weak self] in self?.append($0) }
        finder.onConnect = { [weak self] camera, name in self?.connected(camera, name: name) }
        finder.onDisconnect = { [weak self] in
            guard let self else { return }
            self.dropSession()
            self.append("Kamera nicht mehr verbunden.")
        }
        finder.start()
        append("Suche Lumix-Kamera (USB-Modus „PC(Tether)“) …")
        // Replaces an installed older extension with the bundled one (once per start).
        installer.onLog = { [weak self] in self?.append($0) }
        installer.checkForUpdate()

        // Camera devices (also our own virtual camera) are only visible to apps with camera
        // permission; without it the sink could never connect.
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            Task { @MainActor in
                if !granted { self?.append("Kamera-Zugriff verweigert: Systemeinstellungen → Datenschutz & Sicherheit → Kamera → WebcamWizard erlauben, sonst kann die App weder Webcams nutzen noch die virtuelle Kamera beliefern.") }
                self?.connectSink()
                self?.webcam.refreshDevices()
                // A webcam chosen at launch could not start before the permission was granted.
                if granted, let self, let id = self.source.webcamID, !self.webcam.isRunning { self.webcam.start(id) }
            }
        }
        // .common so the timers keep running while a wheel is dragged or a menu is open.
        schedule(every: 2) { $0.connectSink() }
        schedule(every: 1) { $0.checkHealth() }
        schedule(every: 1) { $0.checkStreamingCameras() }
        // Notice changes made on the camera itself (mode dial, creative video menu, dials).
        schedule(every: 1.5) { model in Task { await model.checkForCameraChanges() } }
        finder.onEvent = { [weak self] in Task { await self?.checkForCameraChanges() } }

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutdown() }
        }
    }

    private func schedule(every interval: TimeInterval, _ action: @escaping @MainActor (AppModel) -> Void) {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    // MARK: Log

    func append(_ line: String) {
        if var last = log.last, last.text == line {
            last.count += 1
            log[log.count - 1] = last
            return
        }
        nextLogID += 1
        log.append(LogLine(id: nextLogID, text: line))
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    /// Short German description of an error for the log and status.
    static func describe(_ error: Error) -> String {
        if let e = error as? LumixCameraError { return e.description }
        if let p = error as? PTPError {
            if let inner = p.underlying as? LumixCameraError { return inner.description }
            switch p.responseCode {
            case PTPResponseCode.deviceBusy?: return "Kamera ist beschäftigt."
            case PTPResponseCode.operationNotSupported?: return "Die Kamera unterstützt diese Funktion nicht."
            case 0x201D?: return "Die Kamera lehnt diesen Wert ab (im aktuellen Modus nicht erlaubt)."
            case let code?: return "Die Kamera meldet einen Fehler (\(PTPResponseCode.describe(code)))."
            case nil: return "Keine gültige Antwort von der Kamera."
            }
        }
        if error is CancellationError { return "Abgebrochen." }
        return error.localizedDescription
    }

    // MARK: Session

    private func isCurrent(_ camera: LumixCamera, _ session: Int) -> Bool {
        self.camera === camera && self.session == session
    }

    private func connected(_ camera: LumixCamera, name: String) {
        session += 1
        let session = self.session
        self.camera = camera
        cameraName = name
        connectedAt = Self.now()
        connectionProblem = nil
        Task {
            // Live view first (when the Lumix is the source): it is what the user waits for. Settings follow.
            if source == .lumix {
                await setLiveView(true)
                guard isCurrent(camera, session), connectionProblem == nil else { return }
            }
            await loadLiveViewSizes()
            guard isCurrent(camera, session) else { return }
            await refreshSettings()
        }
    }

    /// Clears everything that belongs to the current session.
    private func dropSession() {
        lastFingerprint = nil
        afOff = false
        session += 1
        stopPump()
        // A size change still finishing for the old session must not block the new session's
        // live view start (setLiveView ignores requests while changingSize is set).
        sizeChange += 1
        changingSize = false
        camera = nil
        cameraName = nil
        liveViewOn = false
        liveViewStarting = false
        connectionProblem = nil
        lastCommandError = nil
        settings = []
        publishDerivedFPS()
        liveViewSizes = []
        frameDimensions = nil
        if source == .lumix {
            stage.clearLive()
            recorder.clear()
            preview.image = nil
            if !demoPlaying, !freezeActive { preview.output = nil }
            preview.fps = 0
        }
    }

    /// Drops the current session and opens a fresh one; live view restarts on connect.
    func reconnect() {
        guard !isPreview else { return }
        dropSession()
        finder.reconnect()
    }

    /// Handles an error from a camera command. Errors that kill the session (timeout,
    /// lost connection) trigger one automatic reconnect; after that the user is asked.
    private func handle(_ error: Error, context: String, camera: LumixCamera, session: Int) {
        guard isCurrent(camera, session) else { return }
        append("\(context): \(Self.describe(error))")
        guard LumixCameraError.isFatal(error) else { return }
        if autoReconnects < 1 {
            autoReconnects += 1
            append("Verbinde automatisch neu …")
            reconnect()
        } else {
            stopPump()
            liveViewOn = false
            liveViewStarting = false
            connectionProblem = "Kamera antwortet nicht – „Neu verbinden“ drücken oder Kamera aus- und einschalten"
        }
    }

    private func shutdown() {
        timers.forEach { $0.invalidate() }
        webcam.stop()
        stopPump()
        sink.disconnect()
        finder.stop()
    }

    /// Looks for the extension's sink off the main thread: CoreMediaIO device lookups can block
    /// for a long time (DAL/extension start-up), and this runs every 2 s while the virtual
    /// camera is not installed.
    private func connectSink() {
        guard !sinkCheckRunning else { return }
        sinkCheckRunning = true
        let sink = self.sink, renderer = self.renderer
        sink.controlQueue.async { [weak self] in
            // The extension may have been replaced or restarted since we connected (update,
            // approval after app start): then reconnect to the new device and resend A/B and the
            // chosen format (`connect` resets what was sent; the 1 s streaming check resends).
            let reconnected = sink.isConnected && sink.connectionIsStale()
            if reconnected { sink.dropStaleConnection() }
            let wasConnected = sink.isConnected
            let connected = wasConnected || sink.connect()
            if connected, !wasConnected {
                // Tell the (new) extension at once which cameras to publish.
                sink.pushCustomSlots()
                sink.setWantedFormat(renderer.wanted.format)
            }
            let failure = sink.lastFailure
            let format = connected ? sink.clientFormat() : nil
            let outdated = connected && !wasConnected && !sink.hasControlChannel()
            Task { @MainActor in
                guard let self else { return }
                self.sinkCheckRunning = false
                // While the app updates the extension itself, its status line says enough.
                if outdated, !self.installer.autoUpdating, !self.installer.needsApproval {
                    self.append("Virtuelle Kamera ist eine ältere Version (ohne „Preset A/B“) und wird nicht automatisch aktualisiert: bitte „Installieren“ klicken – sonst fehlen die Kameras „Preset A“ und „Preset B“.")
                }
                // `clientFormat` is informational only; the chosen format goes to the extension
                // through a property (see `publishOutputFormat`).
                if let format, format != self.clientFormat { self.clientFormat = format }
                if reconnected { self.append("Virtuelle Kamera wurde neu gestartet oder aktualisiert – verbinde neu …") }
                if connected, !wasConnected { self.append("Mit virtueller Kamera „\(LumixCamShared.deviceName)“ (Eingang) verbunden.") }
                // Report a changed reason once (the check repeats every 2 s); "not found" is normal
                // while the extension is not installed, so it is not logged.
                if !connected, let failure, failure != self.lastSinkFailure, failure != "Gerät nicht gefunden" {
                    self.append("Virtuelle Kamera: \(failure)")
                }
                self.lastSinkFailure = connected ? nil : failure
                if self.sinkConnected != connected { self.sinkConnected = connected }
            }
        }
    }

    // MARK: Live view

    func setLiveView(_ on: Bool) async {
        // No live view start/stop while the size changes: the pump must stay stopped until
        // the size change is done (concurrent frame requests crash the GH7).
        // The camera report briefly runs live view itself (only while it is off): wait for it.
        for _ in 0 ..< 100 where reportOwnsLiveView { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard let camera, !changingSize else { return }
        if on, liveViewOn || liveViewStarting { return } // already running or starting
        let session = self.session
        liveViewRequest += 1
        let request = liveViewRequest
        do {
            if on {
                liveViewStarting = true
                try await camera.startLiveView()
                // Turned off (or on again) while starting: that newer request wins.
                guard isCurrent(camera, session), request == liveViewRequest else { return }
                liveViewOn = true
                lastFrameAt = Self.now() // grace period before the health check complains
                startPump(camera, session: session)
            } else {
                stopPump()
                liveViewOn = false
                liveViewStarting = false
                try await camera.stopLiveView()
            }
        } catch {
            guard isCurrent(camera, session), request == liveViewRequest else { return }
            liveViewOn = false
            liveViewStarting = false
            handle(error, context: "Live View", camera: camera, session: session)
        }
    }

    private func startPump(_ camera: LumixCamera, session: Int) {
        stopPump()
        let stage = self.stage
        let recorder = self.recorder
        let onFrame: @MainActor (CGImage, PreviewFrame?, AlignmentFrame?, Double?) -> Void = { [weak self] image, output, aligned, fps in
            guard let self, self.isCurrent(camera, session), self.source == .lumix else { return }
            self.preview.image = image
            self.showAlignment(aligned)
            // A live frame rendered just before a switch to a freeze/transition arrives late: drop it.
            if let output, stage.showsLive { self.preview.output = output }
            if let fps { self.preview.fps = fps }
            self.lastFrameAt = Self.now()
            self.lastSourceFrameAt = self.lastFrameAt
            self.autoReconnects = 0
            if self.liveViewStarting { self.liveViewStarting = false }
            if self.connectionProblem != nil { self.connectionProblem = nil }
            let size = CGSize(width: image.width, height: image.height)
            if self.frameDimensions != size { self.frameDimensions = size }
        }
        let onError: @MainActor (Error, Bool) -> Void = { [weak self] error, giveUp in
            guard let self, self.isCurrent(camera, session) else { return }
            if giveUp || LumixCameraError.isFatal(error) {
                self.handle(error, context: "Live View", camera: camera, session: session)
                if !LumixCameraError.isFatal(error) {
                    self.liveViewOn = false
                    self.liveViewStarting = false
                    self.connectionProblem = "Kein Bild – „Neu verbinden“ drücken"
                }
            } else {
                self.append("Live View: \(Self.describe(error))")
            }
        }
        pumpTask = Task.detached(priority: .userInitiated) {
            var frames = 0
            var windowStart = ProcessInfo.processInfo.systemUptime
            var errors = 0
            while !Task.isCancelled {
                do {
                    let jpeg = try await camera.liveViewFrame()
                    guard !Task.isCancelled else { return }
                    errors = 0
                    guard let decoded = FrameRenderer.decode(jpeg) else { continue }
                    // Ring buffer for the loop freeze (only while chosen): the JPEG as it came.
                    recorder.add(jpeg: jpeg, width: decoded.width, height: decoded.height)
                    // LUT/adjustments, then (while live goes out) every target and the preview.
                    let (image, output, aligned) = stage.live(decoded, jpeg: jpeg)
                    frames += 1
                    let now = ProcessInfo.processInfo.systemUptime
                    let elapsed = now - windowStart
                    let fps: Double? = elapsed >= 1 ? Double(frames) / elapsed : nil
                    if fps != nil { frames = 0; windowStart = now }
                    await onFrame(image, output, aligned, fps)
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    errors += 1
                    let fatal = LumixCameraError.isFatal(error)
                    await onError(error, errors >= 10)
                    if fatal || errors >= 10 { return }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
    }

    /// "▶︎ Vorschau": plays the chosen transition in the app preview only (the stream keeps its
    /// setting). Off: off → on → off; on: current format → a contrasting one → current.
    /// Without live view a test picture is shown meanwhile.
    func playTransitionDemo() {
        stopTransitionDemo()
        let base = contentFormat
        let current = passepartoutSetting
        let other: Passepartout = {
            if let current {
                // Clearly different from the current window and from the camera format.
                let candidates = [2.39, 1.0, 4.0 / 3, 9.0 / 16]
                let pick = candidates.first { abs($0 / current.aspect - 1) > 0.25 && abs($0 / base.aspect - 1) > 0.1 } ?? 1.0
                return Passepartout(base: base, aspect: pick)
            }
            if passepartoutFormat != outputAspect, abs(passepartoutAspect / base.aspect - 1) > 0.005 {
                return Passepartout(base: base, aspect: passepartoutAspect)
            }
            return Passepartout(base: base, aspect: base.aspect >= 2 ? 4.0 / 3 : 2.39)
        }()
        let duration = transitionDuration
        let renderer = previewRenderer
        let target = RenderTarget(format: outputFormat, fill: outputFill)
        renderer.wanted = target
        renderer.passepartout = current
        demoPlaying = true
        let testImage = Self.testPicture
        demoTask = Task { @MainActor [weak self] in
            let steps: [(Passepartout?, Double)] = [(current, 0.35), (other, duration + 0.9), (current, duration + 0.5)]
            for (setting, hold) in steps {
                renderer.passepartout = setting
                let end = Self.now() + hold
                while Self.now() < end {
                    guard !Task.isCancelled, let self else { return }
                    // No live frames: draw the test picture here (else the pump draws the preview).
                    if Self.now() - self.lastSourceFrameAt > 0.3, !self.freezeActive, let testImage {
                        self.preview.output = renderer.renderPreview(testImage)
                    }
                    try? await Task.sleep(nanoseconds: 33_000_000)
                }
            }
            guard !Task.isCancelled else { return }
            self?.stopTransitionDemo()
        }
    }

    func stopTransitionDemo() {
        demoTask?.cancel()
        demoTask = nil
        guard demoPlaying else { return }
        demoPlaying = false
        previewRenderer.passepartout = passepartoutSetting
        if Self.now() - lastSourceFrameAt > 0.3, !freezeActive { preview.output = nil }
    }

    /// 4:3 test picture for the transition preview without camera (grey gradient, grid, a "face").
    private static let testPicture: CGImage? = {
        let w = 1280, h = 960
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let g = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0.28, green: 0.36, blue: 0.48, alpha: 1),
                                                           CGColor(srgbRed: 0.62, green: 0.55, blue: 0.45, alpha: 1)] as CFArray,
                              locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
        }
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
        ctx.setLineWidth(2)
        for x in stride(from: 0, through: w, by: 80) { ctx.stroke(CGRect(x: x, y: 0, width: 0, height: h)) }
        for y in stride(from: 0, through: h, by: 80) { ctx.stroke(CGRect(x: 0, y: y, width: w, height: 0)) }
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.78, blue: 0.64, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: w / 2 - 150, y: h / 2 - 120, width: 300, height: 380))
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.25, blue: 0.35, alpha: 1))
        ctx.fill(CGRect(x: w / 2 - 260, y: 0, width: 520, height: h / 2 - 140))
        ctx.setFillColor(CGColor(gray: 0.15, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: w / 2 - 80, y: h / 2 + 90, width: 40, height: 40))
        ctx.fillEllipse(in: CGRect(x: w / 2 + 40, y: h / 2 + 90, width: 40, height: 40))
        // Marks "L" top left so mirroring is visible.
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0.8, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 40, y: h - 160, width: 24, height: 120))
        ctx.fill(CGRect(x: 40, y: h - 160, width: 80, height: 24))
        return ctx.makeImage()
    }()

    private func stopPump() {
        pumpTask?.cancel()
        pumpTask = nil
    }

    /// Cancels the pump and waits until its last frame request has finished.
    private func stopPumpAndWait() async {
        guard let task = pumpTask else { return }
        task.cancel()
        pumpTask = nil
        await task.value
    }

    func loadLiveViewSizes() async {
        guard let camera else { return }
        let session = self.session
        let sizes = (try? await camera.liveViewSizes()) ?? []
        if isCurrent(camera, session) { liveViewSizes = sizes }
    }

    /// Changes the live view size without stopping live view. The frame pump is stopped and
    /// awaited first: changing the size while a frame is being transferred crashes the GH7.
    func selectLiveViewSize(_ size: LiveViewSize) async {
        guard let camera, !changingSize else { return }
        let session = self.session
        sizeChange += 1
        let change = sizeChange
        changingSize = true
        defer { if sizeChange == change { changingSize = false } }
        guard liveViewOn else {
            await camera.setPreferredLiveViewSize(size) // applied on the next start
            return
        }
        await stopPumpAndWait()
        guard isCurrent(camera, session) else { return }
        do {
            try await camera.changeLiveViewSize(size)
            append("Live-View-Größe: \(size.width)×\(size.height)")
        } catch {
            handle(error, context: "Live-View-Größe", camera: camera, session: session)
        }
        // Live view may have been stopped (error, reconnect) meanwhile: then no new pump.
        guard isCurrent(camera, session), liveViewOn else { return }
        lastFrameAt = Self.now()
        startPump(camera, session: session)
    }

    // MARK: Camera report

    /// Collects the read-only camera report (see `LumixCamera.makeReport`) and offers to save it.
    /// While live view runs, the report only describes frames the pump fetches anyway, so the
    /// output is not touched. While it is off (nothing from the Lumix goes out) it is started
    /// briefly without a size change. Starting, a size change or a reported problem: no frames.
    func exportCameraReport() async {
        guard let camera, !reportRunning else { return }
        let session = self.session
        reportRunning = true
        defer { reportRunning = false }
        let liveFrames: CameraReportLiveFrames
        if liveViewStarting || changingSize {
            liveFrames = .skip(reason: "Live View startete gerade oder wechselte die Größe.")
        } else if liveViewOn, pumpTask != nil {
            liveFrames = .fromRunningLiveView
        } else if liveViewOn {
            liveFrames = .skip(reason: "Live View ist an, liefert aber gerade keine Bilder.")
        } else if connectionProblem != nil {
            liveFrames = .skip(reason: "Die App meldet ein Verbindungsproblem.")
        } else {
            liveFrames = .temporaryLiveView
            reportOwnsLiveView = true
        }
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        append("Kamera-Bericht wird erstellt …")
        let report = await camera.makeReport(CameraReportContext(
            appName: "WebcamWizard", appVersion: version, cameraName: cameraName, liveFrames: liveFrames))
        reportOwnsLiveView = false
        if !isCurrent(camera, session) { append("Kamera-Bericht: Die Verbindung hat während des Berichts gewechselt.") }
        saveCameraReport(report)
    }

    private func saveCameraReport(_ report: CameraReport) {
        let panel = NSSavePanel()
        panel.title = "Kamera-Bericht sichern"
        panel.message = "Der Bericht enthält keine Bilddaten und keine Seriennummer."
        panel.nameFieldStringValue = report.suggestedFileName
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                do {
                    try report.text.write(to: url, atomically: true, encoding: .utf8)
                    self?.append("Kamera-Bericht gesichert: \(url.lastPathComponent)")
                } catch {
                    self?.append("Kamera-Bericht konnte nicht gesichert werden: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: Health

    /// Turns the status orange when no frame arrives: frozen live view (2.5 s without a frame)
    /// or a session that never got going (10 s after connecting).
    private func checkHealth() {
        guard source == .lumix, cameraName != nil, connectionProblem == nil, !changingSize else { return }
        let now = Self.now()
        if liveViewOn, now - lastFrameAt > 2.5 {
            connectionProblem = "Bild eingefroren – „Neu verbinden“ drücken"
            append("Live View liefert keine Bilder mehr. Nutzt eine andere App (z. B. Dragonframe) die Kamera?")
        } else if !liveViewOn, preview.image == nil, now - connectedAt > 10 {
            connectionProblem = "Verbunden, aber kein Bild – „Neu verbinden“ drücken"
        }
    }

    // MARK: Settings

    /// Re-reads all settings. Requests arriving while a refresh runs are coalesced into one
    /// more pass afterwards: each pass costs ~12 PTP transactions, and holding an arrow key on
    /// a wheel would otherwise queue up dozens of them in front of the live view frames.
    /// Re-reads the settings when the camera reports a different mode or exposure state than
    /// last time, so switching to video mode or angle display needs no manual refresh.
    func checkForCameraChanges() async {
        guard let camera, !checkingChanges, !changingSize, refreshRunning == nil, !liveViewStarting else { return }
        let session = self.session
        checkingChanges = true
        defer { checkingChanges = false }
        guard let fingerprint = try? await camera.settingsFingerprint(), isCurrent(camera, session) else { return }
        defer { lastFingerprint = fingerprint }
        guard let previous = lastFingerprint, previous != fingerprint else { return }
        await refreshSettings()
    }

    func refreshSettings() async {
        guard camera != nil else { return }
        if refreshRunning == session { refreshQueued = true; return }
        let session = self.session
        refreshRunning = session
        defer { if refreshRunning == session { refreshRunning = nil } }
        repeat {
            refreshQueued = false
            await refreshSettingsOnce()
        } while refreshQueued && self.session == session
    }

    private func refreshSettingsOnce() async {
        guard let camera else { return }
        let session = self.session
        refreshToken += 1
        let token = refreshToken
        var result: [SettingState] = []
        for setting in LumixSetting.allCases {
            do {
                let d = try await camera.descriptor(for: setting)
                result.append(SettingState(setting: setting, current: d.current, allowed: d.allowed))
            } catch {
                if LumixCameraError.isFatal(error) {
                    handle(error, context: "Einstellungen lesen", camera: camera, session: session)
                    return
                }
                // Keep the last known value instead of dropping the setting.
                if let old = settings.first(where: { $0.setting == setting }) { result.append(old) }
            }
        }
        // A newer refresh or another session has taken over meanwhile.
        let area = try? await camera.afArea()
        guard isCurrent(camera, session), token == refreshToken else { return }
        if afArea != area { afArea = area }
        settings = result
        settingsRevision += 1
        publishDerivedFPS()
        updateConversion() // photo style may have changed (e.g. V-Log ↔ ARRI LogC3)
    }

    func set(_ setting: LumixSetting, to value: UInt32) async {
        guard let camera else { return }
        let session = self.session
        do {
            try await camera.set(setting, to: value)
            append("\(setting.label): \(setting.format(value))")
            lastCommandError = nil
            // The GH7 applies a new shutter angle only after ~1 s; reading earlier returns the old value.
            if setting == .shutterAngle { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        } catch {
            lastCommandError = "\(setting.label): \(Self.describe(error))"
            handle(error, context: "\(setting.label) setzen", camera: camera, session: session)
        }
        if isCurrent(camera, session) { await refreshSettings() }
    }

    // MARK: Wheels

    /// Settings shown as wheels or with their own controls instead of the generic pickers.
    static let wheelSettings: Set<LumixSetting> = [.shutter, .shutterAngle, .aperture, .iso, .exposureCompensation,
                                                   .whiteBalance, .colorTemperature, .photoStyle, .zebra, .focusPeaking,
                                                   .afMode, .afArea, .afDetection, .afSubject, .afSubjectParts]

    // MARK: Focus

    /// Values offered for a focus setting: the camera's list if it sends one, otherwise the
    /// values a current Lumix (GH7) offers. The current value is always included.
    func focusChoices(_ s: LumixSetting) -> [UInt32] {
        guard let state = setting(s) else { return [] }
        var values: [UInt32]
        if !state.allowed.isEmpty {
            values = state.allowed
        } else {
            switch s {
            case .afMode: values = [4, 5, 6, 3]
            case .afArea: values = [2, 21, 15, 16, 17, 14, 0, 3, 18, 19, 20]
            case .afDetection: values = [0, 1]
            case .afSubject: values = [4, 5, 6, 7]
            case .afSubjectParts: values = [state.current]
            default: values = []
            }
        }
        switch s {
        case .afArea:
            let order = LumixSetting.afAreaOrder
            values.sort { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
        case .afMode:
            let order: [UInt32] = [4, 5, 6, 0, 1, 2, 3]
            values.sort { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
        case .afSubjectParts:
            // Only the parts that belong to the chosen subject (eye/face/body for humans, …).
            if let subject = setting(.afSubject)?.current, let parts = LumixSetting.afSubjectParts(for: subject) {
                let known = state.allowed.isEmpty ? parts : parts.filter(state.allowed.contains)
                values = known.isEmpty ? values : known
            }
        default:
            break
        }
        if !values.contains(state.current) { values.insert(state.current, at: 0) }
        return values
    }

    /// Manual focus: AF mode and subject detection have no effect then.
    var manualFocus: Bool { setting(.afMode)?.current == LumixSetting.afModeMF }

    /// Subject detection is switched on (or the camera does not report the switch).
    var subjectDetectionOn: Bool { setting(.afDetection).map { $0.current != 0 } ?? true }

    func setting(_ s: LumixSetting) -> SettingState? { settings.first { $0.setting == s } }

    var photoStyle: SettingState? { settings.first { $0.setting == .photoStyle } }

    /// The camera sends a log image (V-Log, ARRI LogC3): without a LUT it looks flat.
    var cameraSendsLog: Bool { photoStyle.map { LumixSetting.logPhotoStyles.contains($0.current) } ?? false }

    /// Frame rate the camera records at, derived from shutter angle and time (angle = t × fps × 360°).
    /// Snapped to common video rates; nil when the camera does not report both values.
    var cameraFPS: Double? {
        guard let angle = settings.first(where: { $0.setting == .shutterAngle })?.current, angle > 0,
              let raw = settings.first(where: { $0.setting == .shutter })?.current,
              let t = ExposureScale.seconds(shutterRaw: raw), t > 0 else { return nil }
        let fps = Double(angle) / 100 / 360 / t
        let nearest = ShutterDisplay.fpsChoices.min { abs($0 - fps) < abs($1 - fps) } ?? fps
        return abs(nearest - fps) / fps < 0.03 ? nearest : fps
    }

    /// Recording frame rate for "Automatisch": only while the camera works in angles (outside
    /// that the GH7 reports a stale angle, e.g. 8.3 fps were derived in time mode) and only if
    /// it is a common video rate.
    var recordingFPS: Double? {
        guard wheelData(.shutter).allowed.isEmpty, !wheelData(.shutterAngle).allowed.isEmpty,
              let fps = cameraFPS, ShutterDisplay.fpsChoices.contains(fps) else { return nil }
        return fps
    }

    /// Shares the derived frame rate with the settings window ("Automatisch") and keeps the
    /// last one for when the camera is not in angle mode. Writes only on change.
    private func publishDerivedFPS() {
        let defaults = UserDefaults.standard
        let now = recordingFPS ?? 0
        if defaults.double(forKey: ShutterDisplay.derivedKey) != now { defaults.set(now, forKey: ShutterDisplay.derivedKey) }
        if now > 0, defaults.double(forKey: ShutterDisplay.lastDerivedKey) != now {
            defaults.set(now, forKey: ShutterDisplay.lastDerivedKey)
        }
    }

    /// White balance modes that use a colour temperature (Panasonic "Farbtemp. 1–4").
    static let kelvinModes: ClosedRange<UInt32> = 0x8010 ... 0x8013
    static let autoWhiteBalance: UInt32 = 0x0002

    func wheelData(_ setting: LumixSetting) -> WheelData {
        guard let s = settings.first(where: { $0.setting == setting }) else { return WheelData(current: 0, allowed: []) }
        return WheelData(current: s.current, allowed: s.allowed)
    }

    var whiteBalanceChoice: WhiteBalanceChoice {
        guard let mode = settings.first(where: { $0.setting == .whiteBalance })?.current else { return .auto }
        if Self.kelvinModes.contains(mode),
           let kelvin = settings.first(where: { $0.setting == .colorTemperature })?.current, kelvin > 0 {
            return .kelvin(Int(kelvin))
        }
        if mode == Self.autoWhiteBalance { return .auto }
        return .preset(LumixSetting.whiteBalance.format(mode))
    }

    /// White balance modes the camera offers that are not a Kelvin mode (Auto, Tageslicht, …).
    var whiteBalancePresets: [UInt32] {
        settings.first { $0.setting == .whiteBalance }?.allowed.filter { !Self.kelvinModes.contains($0) } ?? []
    }

    var whiteBalanceMode: UInt32? { settings.first { $0.setting == .whiteBalance }?.current }

    /// Kelvin range the camera reports, or a sensible default when it reports none.
    var kelvinRange: ClosedRange<Int> {
        let allowed = settings.first { $0.setting == .colorTemperature }?.allowed.map(Int.init).filter { $0 > 0 } ?? []
        guard let lo = allowed.min(), let hi = allowed.max(), lo < hi else { return 2500 ... 10000 }
        return lo ... hi
    }

    func setWhiteBalance(_ choice: WhiteBalanceChoice) async {
        guard let camera else { return }
        let session = self.session
        do {
            switch choice {
            case .auto:
                try await camera.set(.whiteBalance, to: Self.autoWhiteBalance)
                append("Weißabgleich: Auto")
            case .kelvin(let k):
                let mode = whiteBalanceMode ?? 0
                if !Self.kelvinModes.contains(mode) {
                    try await camera.set(.whiteBalance, to: Self.kelvinModes.lowerBound)
                }
                try await camera.set(.colorTemperature, to: UInt32(k))
                append("Weißabgleich: \(k) K")
            case .preset:
                break // presets are chosen with setWhiteBalanceMode
            }
            lastCommandError = nil
        } catch {
            lastCommandError = "Weißabgleich: \(Self.describe(error))"
            handle(error, context: "Weißabgleich setzen", camera: camera, session: session)
        }
        if isCurrent(camera, session) { await refreshSettings() }
    }

    func setWhiteBalanceMode(_ mode: UInt32) async {
        await set(.whiteBalance, to: mode)
    }

    // MARK: Image adjustments

    func loadLUT(from url: URL) {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let lut = try CubeLUT(parsing: text)
            lutName = url.deletingPathExtension().lastPathComponent
            lutPath = url.path
            UserDefaults.standard.set(url.path, forKey: "lutPath")
            adjustments.lut = lut
            append("LUT geladen: \(lutName ?? "") (\(lut.size)³)")
        } catch let error as CubeLUT.ParseError {
            append("LUT nicht lesbar: \(error.description)")
        } catch {
            append("LUT nicht lesbar: \(error.localizedDescription)")
        }
    }

    func removeLUT() {
        lutName = nil
        lutPath = nil
        UserDefaults.standard.removeObject(forKey: "lutPath")
        adjustments.lut = nil
    }

    func resetAdjustments() {
        let lut = adjustments.lut
        adjustments = ImageAdjustments(lut: lut)
    }

    private func saveAdjustments() {
        let d = UserDefaults.standard
        d.set(adjustments.enabled, forKey: "adjustEnabled")
        d.set(adjustments.contrast, forKey: "adjustContrast")
        d.set(adjustments.brightness, forKey: "adjustBrightness")
        d.set(adjustments.saturation, forKey: "adjustSaturation")
        d.set(adjustments.lutIntensity, forKey: "lutIntensity")
    }

    private func loadAdjustments() {
        let d = UserDefaults.standard
        var a = ImageAdjustments()
        a.enabled = d.object(forKey: "adjustEnabled") as? Bool ?? true
        a.contrast = d.object(forKey: "adjustContrast") as? Double ?? 1
        a.brightness = d.object(forKey: "adjustBrightness") as? Double ?? 0
        a.saturation = d.object(forKey: "adjustSaturation") as? Double ?? 1
        a.lutIntensity = d.object(forKey: "lutIntensity") as? Double ?? 1
        if let path = d.string(forKey: "lutPath"),
           let text = try? String(contentsOfFile: path, encoding: .utf8),
           let lut = try? CubeLUT(parsing: text) {
            a.lut = lut
            lutName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            lutPath = path
        }
        adjustments = a
    }

    /// Moves the camera's AF area to a point of the image (0…1000 on both axes).
    func moveAFArea(x: Int, y: Int) async {
        guard let camera else { return }
        let session = self.session
        do {
            if afOff {
                // Releasing AF OFF re-centres the AF area, so release first, then move.
                try await camera.setAFOff(false)
                afOff = false
                append("AF OFF aufgehoben")
            }
            try await camera.moveAFArea(x: x, y: y)
            afArea = try? await camera.afArea()
        } catch {
            handle(error, context: "Fokusfeld setzen", camera: camera, session: session)
        }
    }

    func resetAFArea() async {
        guard let camera else { return }
        let session = self.session
        do {
            try await camera.resetAFArea()
            try? await Task.sleep(nanoseconds: 300_000_000)
            afArea = try? await camera.afArea()
        } catch {
            handle(error, context: "Fokusfeld zurücksetzen", camera: camera, session: session)
        }
    }

    /// AF OFF as toggled in the app (the camera does not report it back).
    @Published var afOff = false

    func toggleAFOff() async {
        guard let camera else { return }
        let session = self.session
        let target = !afOff
        do {
            try await camera.setAFOff(target)
            afOff = target
            append(target ? "AF OFF: Autofokus pausiert" : "AF OFF aufgehoben")
        } catch {
            handle(error, context: "AF OFF", camera: camera, session: session)
        }
    }

    func autofocus() async {
        guard let camera else { return }
        let session = self.session
        do { try await camera.autofocus() } catch {
            handle(error, context: "Autofokus", camera: camera, session: session)
        }
    }
}

// MARK: - Source selection and freeze

extension AppModel {
    func setUpSourcesAndFreeze() {
        configureRecorder()
        let stage = self.stage, recorder = self.recorder
        stage.loopPlayback = loopPlayback
        stage.onPreview = { [weak self] frame in
            Task { @MainActor in
                guard let self, self.freezeActive || frame != nil else { return }
                self.preview.output = frame
            }
        }
        AlignmentAidController.shared.onChange = { [weak self] settings in
            stage.alignment = settings
            if settings == nil { self?.preview.alignment = nil }
        }
        webcam.onLog = { [weak self] in self?.append($0) }
        freezes.onLog = { [weak self] in self?.append($0) }
        // Webcam frames (capture queue): ring buffer, stage, then the preview on the main actor.
        webcam.onFrame = { [weak self] raw in
            recorder.add(image: raw)
            let (image, output, aligned) = stage.live(raw, jpeg: nil)
            Task { @MainActor in self?.webcamFrame(image, output: output, aligned: aligned) }
        }
        if let id = source.webcamID { webcam.start(id) }
    }

    private func webcamFrame(_ image: CGImage, output: PreviewFrame?, aligned: AlignmentFrame?) {
        guard source.webcamID != nil else { return }
        preview.image = image
        showAlignment(aligned)
        // A live frame rendered just before a switch to a freeze/transition arrives late: drop it.
        if let output, stage.showsLive { preview.output = output }
        lastSourceFrameAt = Self.now()
        webcamFrames += 1
        let now = ProcessInfo.processInfo.systemUptime
        if now - webcamWindowStart >= 1 {
            preview.fps = Double(webcamFrames) / (now - webcamWindowStart)
            webcamFrames = 0
            webcamWindowStart = now
        }
    }

    /// Alignment frame from a live frame; a late one after the aid was switched off is dropped.
    private func showAlignment(_ aligned: AlignmentFrame?) {
        guard AlignmentAidController.shared.active else {
            if preview.alignment != nil { preview.alignment = nil }
            return
        }
        if let aligned { preview.alignment = aligned }
    }

    func configureRecorder() {
        recorder.seconds = loopSeconds
        recorder.enabled = freezeMode == .loop
    }

    /// Switches the picture source. The Lumix stays connected (settings readable) but its live
    /// view only runs while it is the source.
    func selectSource(_ new: VideoSource) {
        guard new != source else { return }
        source = new
        UserDefaults.standard.set(new.storageKey, forKey: "videoSource")
        stage.clearLive()
        recorder.clear()
        preview.image = nil
        preview.alignment = nil
        preview.fps = 0
        if !freezeActive, !demoPlaying { preview.output = nil }
        switch new {
        case .lumix:
            webcam.stop()
            append("Quelle: Lumix")
            if camera != nil { Task { await setLiveView(true) } }
        case .webcam(let id):
            if liveViewOn || liveViewStarting { Task { await setLiveView(false) } }
            connectionProblem = nil
            webcam.start(id)
        }
        updateConversion()
    }

    /// True when the current source delivers frames.
    var sourceLive: Bool {
        switch source {
        case .lumix: return liveViewOn
        case .webcam: return webcam.isRunning
        }
    }

    var sourceName: String {
        switch source {
        case .lumix: return cameraName ?? "Lumix"
        case .webcam(let id): return webcam.devices.first { $0.id == id }?.name ?? "Webcam"
        }
    }

    // MARK: Freeze

    /// Freeze button: freezes now (cut, no transition) or goes back to live (with transition).
    func toggleFreeze() {
        if freezeActive { goLive() } else { freezeNow() }
    }

    /// Freezes the current picture at once: the last seconds as a loop, or the last frame. The
    /// unchanged source frame is stored (before LUT, crop and passe-partout) and saved to the gallery.
    func freezeNow() {
        var clip: FreezeClip?
        if freezeMode == .loop {
            clip = recorder.snapshot()
            if clip == nil { append("Schleife: noch nicht genug Bilder gepuffert – friere ein Standbild ein.") }
        }
        if clip == nil, let (raw, jpeg) = stage.latestLive() {
            // A webcam frame may still point into the capture pool: copy it.
            let still = jpeg != nil ? raw : (JPEG.copy(raw) ?? raw)
            clip = FreezeClip(still: still, jpeg: jpeg)
        }
        guard let clip else {
            append("Freeze: kein Bild der Quelle vorhanden.")
            return
        }
        stage.show(clip, transition: nil)
        stopTransitionDemo()
        endFreezeTest()
        freezeActive = true
        activeFreezeID = clip.id
        activeFreezeIsLoop = clip.isLoop
        let name = FreezeLibrary.defaultName(for: clip)
        freezes.save(clip, name: name)
        append(clip.isLoop ? "Freeze: Schleife (\(clip.frames.count) Bilder, \(clip.width)×\(clip.height)) – gespeichert als „\(name)“"
                           : "Freeze: Standbild (\(clip.width)×\(clip.height)) – gespeichert als „\(name)“")
    }

    /// "Übergang testen": freezes the current frame for a moment (not saved to the gallery), then
    /// goes back to live with the chosen transition.
    func testFreezeTransition() {
        guard !freezeActive, !freezeTesting else { return }
        guard let (raw, jpeg) = stage.latestLive() else {
            append("Übergang testen: kein Live-Bild der Quelle vorhanden.")
            return
        }
        let clip = FreezeClip(still: jpeg != nil ? raw : (JPEG.copy(raw) ?? raw), jpeg: jpeg)
        stopTransitionDemo()
        stage.show(clip, transition: nil)
        freezeActive = true
        activeFreezeID = nil
        activeFreezeIsLoop = false
        freezeTesting = true
        AlignmentAidController.shared.freezeChanged(active: true, testing: true)
        freezeTestToken += 1
        let token = freezeTestToken
        append("Übergang testen: \(freezeTransition.kind.label)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.freezeTesting, self.freezeTestToken == token else { return }
            // Keep the button disabled until the transition has played.
            let rest = self.goLive()
            DispatchQueue.main.asyncAfter(deadline: .now() + rest) { [weak self] in
                guard let self, self.freezeTestToken == token else { return }
                self.freezeTesting = false
            }
        }
    }

    /// Sends a saved freeze from the gallery (with the gallery transition).
    func sendFreeze(_ item: FreezeItem) {
        Task {
            guard let clip = await freezes.loadClip(item) else {
                append("Freeze „\(item.name)“ ist nicht lesbar.")
                return
            }
            endFreezeTest()
            stopTransitionDemo()
            stage.show(clip, transition: galleryTransition)
            freezeActive = true
            activeFreezeID = item.id
            activeFreezeIsLoop = clip.isLoop
            append("Sende Freeze „\(item.name)“")
        }
    }

    /// Back to the live picture (with the chosen transition). Returns how long the transition takes.
    /// "Netz erholt sich": while a "Kurzer Einbruch" runs, the recovery takes over from its
    /// height and ends it; else the connection first breaks down on the freeze (preroll).
    @discardableResult
    func goLive() -> Double {
        guard freezeActive else { return 0 }
        let testing = freezeTesting
        var transition = freezeTransition
        if transition.kind == .recovery {
            if let h = LiveEffectsController.shared.handOverBreakdown(duration: transition.duration) {
                transition.fromHeight = h
            } else {
                transition.preroll = FreezeTransition.recoveryPreroll
            }
        }
        stage.showLive(transition: transition)
        freezeActive = false
        activeFreezeID = nil
        activeFreezeIsLoop = false
        if !testing { append("Zurück zu Live") }
        return transition.kind == .cut ? 0 : transition.duration + transition.preroll
    }

    /// A freeze or a gallery send takes over from a running transition test.
    private func endFreezeTest() {
        guard freezeTesting else { return }
        freezeTesting = false
        freezeTestToken += 1
    }

    func deleteFreeze(_ item: FreezeItem) {
        deleteFreezes([item])
    }

    /// Moves freezes to the Trash. If the one being sent is among them, back to live first
    /// (with the chosen transition; the clip stays in memory until the transition is done).
    func deleteFreezes(_ items: [FreezeItem]) {
        guard !items.isEmpty else { return }
        if freezeActive, let id = activeFreezeID, items.contains(where: { $0.id == id }) { goLive() }
        freezes.delete(items)
        append(items.count == 1 ? "Freeze „\(items[0].name)“ in den Papierkorb gelegt" : "\(items.count) Freezes in den Papierkorb gelegt")
    }

    // MARK: Helpers for menus, shortcuts and the HUD

    /// Passe-partout on/off (⌥⌘P).
    func togglePassepartout() {
        passepartout.toggle()
    }

    /// Passe-partout formats in the order of the picker: presets, custom cameras A/B, own ratio.
    static var passepartoutFormatChoices: [String] {
        LumixCamShared.presets.map(\.label) + LumixCamShared.CustomSlot.allCases.map(\.key) + [passepartoutCustomKey]
    }

    /// Next (`by: 1`) or previous (`by: -1`) passe-partout format, cyclic (⌥⌘→ / ⌥⌘←).
    func stepPassepartoutFormat(by step: Int) {
        let choices = Self.passepartoutFormatChoices
        let index = choices.firstIndex(of: passepartoutFormat) ?? 0
        let next = ((index + step) % choices.count + choices.count) % choices.count
        passepartoutFormat = choices[next]
    }

    /// Sends the gallery freeze at `index` (0-based, order of the gallery; ⌃⌘1 … ⌃⌘9).
    /// Indices without a freeze are ignored.
    func sendGalleryFreeze(at index: Int) {
        let items = freezes.items
        guard items.indices.contains(index) else { return }
        sendFreeze(items[index])
    }

    /// Kind of the current source for short status texts ("Lumix" / "Webcam").
    var sourceKindLabel: String { source == .lumix ? "Lumix" : "Webcam" }

    /// Click in the preview: Lumix AF area, or a webcam's focus/exposure point.
    func previewTapped(x: Int, y: Int) {
        guard !freezeActive else { return }
        switch source {
        case .lumix: Task { await moveAFArea(x: x, y: y) }
        case .webcam: webcam.setPointOfInterest(x: x, y: y)
        }
    }
}

// MARK: - Preview mode

extension AppModel {
    /// Fills the model with the scenario: camera values, log, gallery state and a synthetic
    /// picture drawn by the model's own preview renderer (as in live operation). No hardware.
    fileprivate func showPreview(_ scenario: PreviewScenario) {
        // The shared controllers outlive one preview model: set them to the scenario's state.
        let effects = LiveEffectsController.shared
        effects.allOff()
        for kind in scenario.effects where effects.settings[kind]?.enabled != true { effects.toggle(kind) }

        let lumix = scenario.source == .lumix
        if scenario.lumixConnected {
            cameraName = PreviewScenario.cameraName
            settings = scenario.lumixSettings
            settingsRevision += 1
            liveViewSizes = PreviewScenario.liveViewSizes
            afArea = PreviewScenario.afArea
            liveViewOn = lumix && scenario.liveViewOn
        }
        sinkConnected = scenario.sinkConnected
        for line in scenario.logLines { append(line) }

        let sourceDelivers = lumix ? liveViewOn : webcam.isRunning
        guard sourceDelivers else {
            AlignmentAidController.shared.freezeChanged(active: false)
            return
        }
        let live = PreviewScenario.picture(variant: 0)
        frameDimensions = CGSize(width: live.width, height: live.height)
        // Through the stage like a source frame: adjustments, permanent effects, preview renderer
        // (the sink is not connected, so nothing is sent).
        let (image, output, _) = stage.live(live, jpeg: nil)
        preview.image = image
        preview.output = output
        preview.fps = lumix ? 29.97 : 30
        if let freeze = scenario.freeze {
            let shown = freezes.items.first { $0.isLoop == (freeze == .loop) }
            let frozen = PreviewScenario.picture(variant: 1)
            preview.output = previewRenderer.renderPreview(LiveEffectsController.shared.processor.apply(adjuster.apply(frozen)))
            freezeActive = true
            activeFreezeID = shown?.id
            activeFreezeIsLoop = freeze == .loop
        }
        AlignmentAidController.shared.freezeChanged(active: freezeActive)
    }
}
