@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import VideoToolbox

/// Where the picture comes from: the Lumix over PTP/USB, or a webcam (AVFoundation).
enum VideoSource: Hashable {
    case lumix
    case webcam(String) // AVCaptureDevice.uniqueID

    var storageKey: String {
        switch self {
        case .lumix: return "lumix"
        case .webcam(let id): return "webcam:\(id)"
        }
    }

    init(storageKey: String?) {
        if let key = storageKey, key.hasPrefix("webcam:") {
            self = .webcam(String(key.dropFirst("webcam:".count)))
        } else {
            self = .lumix
        }
    }

    var webcamID: String? { if case .webcam(let id) = self { return id } else { return nil } }
}

struct WebcamInfo: Identifiable, Hashable {
    let id: String
    let name: String
}

/// One selectable resolution of a webcam (the best-rate format of that size).
struct WebcamFormatOption: Identifiable, Hashable {
    let width: Int
    let height: Int
    let maxFPS: Double
    var id: String { "\(width)x\(height)" }
    var label: String { "\(width)×\(height) @ \(Int(maxFPS.rounded())) fps" }
}

/// What a webcam lets an app set on macOS (public AVFoundation API). Manual exposure time/ISO,
/// white balance gains/Kelvin, lens position and zoom are iOS-only (API_UNAVAILABLE(macos)).
struct WebcamControls: Equatable {
    var focusModes: [AVCaptureDevice.FocusMode] = []
    var focusMode: AVCaptureDevice.FocusMode = .continuousAutoFocus
    var focusPointSupported = false
    var exposureModes: [AVCaptureDevice.ExposureMode] = []
    var exposureMode: AVCaptureDevice.ExposureMode = .continuousAutoExposure
    var exposurePointSupported = false
    var whiteBalanceModes: [AVCaptureDevice.WhiteBalanceMode] = []
    var whiteBalanceMode: AVCaptureDevice.WhiteBalanceMode = .continuousAutoWhiteBalance
    var torchAvailable = false
    var torchOn = false
    var centerStageSupported = false
    var centerStageOn = false

    var isEmpty: Bool {
        focusModes.count < 2 && exposureModes.count < 2 && whiteBalanceModes.count < 2 && !torchAvailable
            && !centerStageSupported && !focusPointSupported && !exposurePointSupported
    }

    static func label(_ m: AVCaptureDevice.FocusMode) -> String {
        switch m {
        case .locked: return "Fixiert"
        case .autoFocus: return "Einmal"
        case .continuousAutoFocus: return "Automatisch"
        @unknown default: return "?"
        }
    }

    static func label(_ m: AVCaptureDevice.ExposureMode) -> String {
        switch m {
        case .locked: return "Fixiert"
        case .autoExpose: return "Einmal"
        case .continuousAutoExposure: return "Automatisch"
        case .custom: return "Manuell"
        @unknown default: return "?"
        }
    }

    static func label(_ m: AVCaptureDevice.WhiteBalanceMode) -> String {
        switch m {
        case .locked: return "Fixiert"
        case .autoWhiteBalance: return "Einmal"
        case .continuousAutoWhiteBalance: return "Automatisch"
        @unknown default: return "?"
        }
    }
}

/// Receives frames on the capture queue (not main-actor bound).
private final class FrameReceiver: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onFrame: ((CGImage) -> Void)?

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
        if let image { onFrame?(image) }
    }
}

/// A webcam as picture source: lists cameras (without our own virtual cameras), runs one
/// capture session and offers the settings the camera supports.
@MainActor
final class WebcamController: ObservableObject {
    @Published private(set) var devices: [WebcamInfo] = []
    @Published private(set) var runningID: String?
    @Published private(set) var status = ""
    @Published private(set) var formats: [WebcamFormatOption] = []
    @Published private(set) var currentFormat: WebcamFormatOption?
    @Published private(set) var controls = WebcamControls()

    /// Called on the capture queue for every frame.
    var onFrame: ((CGImage) -> Void)? {
        get { receiver.onFrame }
        set { receiver.onFrame = newValue }
    }
    var onLog: ((String) -> Void)?

    // Lazy: a preview controller never creates a capture session.
    private lazy var session = AVCaptureSession()
    private lazy var output = AVCaptureVideoDataOutput()
    private let receiver = FrameReceiver()
    private let captureQueue = DispatchQueue(label: "webcamwizard.webcam.frames", qos: .userInitiated)
    private let sessionQueue = DispatchQueue(label: "webcamwizard.webcam.session", qos: .userInitiated)
    private var device: AVCaptureDevice?
    private var observers: [NSObjectProtocol] = []
    /// Preview/render controller: fake devices, formats and controls, no AVFoundation access.
    private let previewMode: Bool

    init() {
        previewMode = false
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(receiver, queue: captureQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        refreshDevices()
        let center = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.devicesChanged() }
            })
        }
    }

    /// Preview/render: the scenario's fake webcam (running if it is the source), never AVFoundation.
    init(preview scenario: PreviewScenario) {
        previewMode = true
        devices = [WebcamInfo(id: PreviewScenario.webcamID, name: PreviewScenario.webcamName)]
        guard scenario.source == .webcam else { return }
        runningID = PreviewScenario.webcamID
        formats = PreviewScenario.webcamFormats
        currentFormat = formats.first { $0.width == 1920 }
        controls = PreviewScenario.webcamControls
        status = "Aktiv – „\(PreviewScenario.webcamName)“"
    }

    // MARK: Devices

    /// IDs of the virtual cameras of our own extension ("WebcamWizard …", up to extension 1.3.1 "LUMIX GH7 …"), which are never a source.
    nonisolated private static let ownIDs: Set<String> = {
        var ids = Set(LumixCamShared.presets.map { $0.deviceID.uuidString.uppercased() })
        for slot in LumixCamShared.CustomSlot.allCases { ids.insert(slot.ids.0.uuidString.uppercased()) }
        ids.insert(LumixCamShared.deviceUUID.uuidString.uppercased())
        return ids
    }()

    nonisolated static func isOwnVirtualCamera(_ d: AVCaptureDevice) -> Bool {
        ownIDs.contains(d.uniqueID.uppercased()) || d.modelID == LumixCamShared.deviceModel
            || d.manufacturer == "LumixCam"
            || [LumixCamShared.deviceName, LumixCamShared.legacyDeviceName].contains { d.localizedName.hasPrefix($0 + " ") }
    }

    private static func discover() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera]
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
            .devices.filter { !isOwnVirtualCamera($0) }
    }

    func refreshDevices() {
        guard !previewMode else { return }
        let list = Self.discover().map { WebcamInfo(id: $0.uniqueID, name: $0.localizedName) }
        if list != devices { devices = list }
    }

    private func devicesChanged() {
        refreshDevices()
        if let id = runningID, !devices.contains(where: { $0.id == id }) {
            status = "Webcam getrennt – wieder anschließen oder andere Quelle wählen"
            onLog?("Webcam wurde getrennt.")
            stop(keepID: true)
        } else if let id = runningID, device == nil, devices.contains(where: { $0.id == id }) {
            start(id) // the chosen webcam came back
        }
    }

    // MARK: Session

    /// Starts capturing from the webcam `id` (stops any other first).
    func start(_ id: String) {
        stop(keepID: false)
        runningID = id
        guard !previewMode else {
            formats = PreviewScenario.webcamFormats
            currentFormat = formats.first { $0.width == 1920 }
            controls = PreviewScenario.webcamControls
            status = "Aktiv – „\(devices.first { $0.id == id }?.name ?? "Webcam")“"
            return
        }
        guard let device = AVCaptureDevice(uniqueID: id), !Self.isOwnVirtualCamera(device) else {
            status = "Webcam nicht gefunden – anschließen oder andere Quelle wählen"
            return
        }
        self.device = device
        formats = Self.formatOptions(device)
        let stored = UserDefaults.standard.string(forKey: "webcamFormat.\(id)")
        let chosen = formats.first { $0.id == stored } ?? Self.defaultFormat(formats)
        status = "Startet …"
        let session = self.session, name = device.localizedName
        sessionQueue.async { [weak self] in
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            var error: String?
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if session.canAddInput(input) { session.addInput(input) } else { error = "Eingang nicht nutzbar" }
            } catch {
                let ns = error as NSError
                session.commitConfiguration()
                Task { @MainActor in
                    self?.status = "Kein Zugriff: \(ns.localizedDescription)"
                    self?.onLog?("Webcam „\(name)“: \(ns.localizedDescription) – ggf. Kamera-Zugriff in Systemeinstellungen → Datenschutz & Sicherheit → Kamera erlauben.")
                }
                return
            }
            if let chosen { Self.apply(chosen, to: device) }
            session.commitConfiguration()
            if error == nil { session.startRunning() }
            let running = session.isRunning
            Task { @MainActor in
                guard let self, self.device === device else { return }
                self.currentFormat = chosen
                self.status = running ? "Aktiv – „\(name)“" : "Startet nicht\(error.map { " (\($0))" } ?? "")"
                if running { self.onLog?("Quelle: Webcam „\(name)“\(chosen.map { " (\($0.width)×\($0.height))" } ?? "")") }
                self.readControls()
            }
        }
    }

    func stop(keepID: Bool = false) {
        if !keepID { runningID = nil }
        device = nil
        formats = []
        currentFormat = nil
        controls = WebcamControls()
        if !keepID { status = "" }
        guard !previewMode else { return }
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            session.commitConfiguration()
        }
    }

    var isRunning: Bool { (device != nil || (previewMode && runningID != nil)) && status.hasPrefix("Aktiv") }

    // MARK: Formats

    nonisolated private static func dimensions(_ f: AVCaptureDevice.Format) -> (Int, Int) {
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        return (Int(d.width), Int(d.height))
    }

    nonisolated private static func maxRate(_ f: AVCaptureDevice.Format) -> Double {
        f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
    }

    /// One option per size (the format with the highest rate), at least 10 fps, largest first.
    static func formatOptions(_ device: AVCaptureDevice) -> [WebcamFormatOption] {
        var best: [String: WebcamFormatOption] = [:]
        for f in device.formats {
            let (w, h) = dimensions(f)
            let rate = maxRate(f)
            guard w >= 320, h >= 240, rate >= 10 else { continue }
            let option = WebcamFormatOption(width: w, height: h, maxFPS: rate)
            if (best[option.id]?.maxFPS ?? 0) < rate { best[option.id] = option }
        }
        return best.values.sorted { ($0.width * $0.height, $0.maxFPS) > ($1.width * $1.height, $1.maxFPS) }
    }

    /// Default: the largest size up to 1920×1080 with at least 25 fps (beyond that the CPU cost of
    /// rendering every frame grows without benefit for the 1080p virtual cameras).
    static func defaultFormat(_ options: [WebcamFormatOption]) -> WebcamFormatOption? {
        options.first { $0.width <= 1920 && $0.height <= 1080 && $0.maxFPS >= 25 }
            ?? options.first { $0.width <= 1920 && $0.height <= 1920 }
            ?? options.last
    }

    /// Sets the format and limits the rate to 30 fps (the virtual cameras run at 30 fps). Call
    /// inside begin/commitConfiguration.
    nonisolated private static func apply(_ option: WebcamFormatOption, to device: AVCaptureDevice) {
        let candidates = device.formats.filter { let (w, h) = dimensions($0); return w == option.width && h == option.height }
        guard let format = candidates.max(by: { maxRate($0) < maxRate($1) }) else { return }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            let target = min(30, maxRate(format))
            if let range = format.videoSupportedFrameRateRanges.first(where: { $0.minFrameRate <= target && target <= $0.maxFrameRate }) {
                let duration = CMTime(value: 1000, timescale: CMTimeScale((target * 1000).rounded()))
                if CMTimeCompare(duration, range.minFrameDuration) >= 0 {
                    device.activeVideoMinFrameDuration = duration
                }
            }
            device.unlockForConfiguration()
        } catch {
            NSLog("WebcamWizard: webcam format not set: %@", error.localizedDescription)
        }
    }

    func select(_ option: WebcamFormatOption) {
        if previewMode, runningID != nil { currentFormat = option; return }
        guard let device, let id = runningID else { return }
        UserDefaults.standard.set(option.id, forKey: "webcamFormat.\(id)")
        currentFormat = option
        let session = self.session
        sessionQueue.async {
            session.beginConfiguration()
            Self.apply(option, to: device)
            session.commitConfiguration()
        }
    }

    // MARK: Controls

    func readControls() {
        guard !previewMode else { return }
        guard let d = device else { controls = WebcamControls(); return }
        var c = WebcamControls()
        c.focusModes = [.continuousAutoFocus, .autoFocus, .locked].filter(d.isFocusModeSupported)
        c.focusMode = d.focusMode
        c.focusPointSupported = d.isFocusPointOfInterestSupported
        c.exposureModes = [.continuousAutoExposure, .autoExpose, .locked].filter(d.isExposureModeSupported)
        c.exposureMode = d.exposureMode
        c.exposurePointSupported = d.isExposurePointOfInterestSupported
        c.whiteBalanceModes = [.continuousAutoWhiteBalance, .autoWhiteBalance, .locked].filter(d.isWhiteBalanceModeSupported)
        c.whiteBalanceMode = d.whiteBalanceMode
        c.torchAvailable = d.hasTorch && d.isTorchAvailable
        c.torchOn = d.torchMode == .on
        c.centerStageSupported = d.activeFormat.isCenterStageSupported
        c.centerStageOn = AVCaptureDevice.isCenterStageEnabled
        if c != controls { controls = c }
    }

    private func configure(_ what: String, _ change: (AVCaptureDevice) -> Void) {
        guard let d = device else { return }
        do {
            try d.lockForConfiguration()
            change(d)
            d.unlockForConfiguration()
        } catch {
            onLog?("Webcam \(what): \(error.localizedDescription)")
        }
        readControls()
    }

    func setFocusMode(_ m: AVCaptureDevice.FocusMode) {
        configure("Fokus") { if $0.isFocusModeSupported(m) { $0.focusMode = m } }
    }

    func setExposureMode(_ m: AVCaptureDevice.ExposureMode) {
        configure("Belichtung") { if $0.isExposureModeSupported(m) { $0.exposureMode = m } }
    }

    func setWhiteBalanceMode(_ m: AVCaptureDevice.WhiteBalanceMode) {
        configure("Weißabgleich") { if $0.isWhiteBalanceModeSupported(m) { $0.whiteBalanceMode = m } }
    }

    func setTorch(_ on: Bool) {
        configure("Licht") { d in
            let m: AVCaptureDevice.TorchMode = on ? .on : .off
            if d.isTorchModeSupported(m) { d.torchMode = m }
        }
    }

    /// Center Stage is a system setting shared by all apps; the app may switch it (cooperative mode).
    func setCenterStage(_ on: Bool) {
        guard !previewMode else { controls.centerStageOn = on; return }
        AVCaptureDevice.centerStageControlMode = .cooperative
        AVCaptureDevice.isCenterStageEnabled = on
        readControls()
    }

    /// Focus/exposure point of interest from a click (0…1000 of the camera image, origin top left).
    func setPointOfInterest(x: Int, y: Int) {
        let p = CGPoint(x: Double(x) / 1000, y: Double(y) / 1000)
        configure("Messpunkt") { d in
            if d.isFocusPointOfInterestSupported {
                d.focusPointOfInterest = p
                if d.isFocusModeSupported(.autoFocus), d.focusMode != .continuousAutoFocus { d.focusMode = .autoFocus }
            }
            if d.isExposurePointOfInterestSupported {
                d.exposurePointOfInterest = p
                if d.isExposureModeSupported(.autoExpose), d.exposureMode != .continuousAutoExposure { d.exposureMode = .autoExpose }
            }
        }
    }

    var supportsPointOfInterest: Bool { controls.focusPointSupported || controls.exposurePointSupported }

    /// System video effects menu (Portrait, Studio Light, Center Stage, reactions …): only the user
    /// can switch these, the app can just open the panel.
    func showVideoEffects() {
        guard !previewMode else { return }
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }
}
