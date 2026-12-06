import Foundation
@preconcurrency import ImageCaptureCore

// MARK: - Transport

public protocol PTPTransport: AnyObject, Sendable {
    /// Sends one PTP transaction. `outData` is the data phase sent to the camera.
    /// Returns the data phase received from the camera and the response container.
    func send(_ command: PTPCommand, outData: Data?) async throws -> (data: Data, response: PTPResponse)
}

/// FIFO lock so only one PTP transaction is in flight at a time.
actor AsyncMutex {
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func lock() async {
        if !locked { locked = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func unlock() {
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }
}

/// Sends PTP commands through ImageCaptureCore (no kernel driver / libusb needed).
///
/// After a timeout the transport is marked dead: ImageCaptureCore may still hold the
/// unanswered request, so sending more commands would only queue up stale ones (and the
/// camera could execute old settings later). Every further `send` fails immediately with
/// `LumixCameraError.connectionLost`; the app is expected to reconnect.
public final class ICCPTPTransport: PTPTransport, @unchecked Sendable {
    public let device: ICCameraDevice
    private let mutex = AsyncMutex()
    private let lock = NSLock()
    private var nextTransactionID: UInt32 = 1
    private var dead = false

    /// A command that gets no answer within this time fails and kills the transport.
    public var timeout: TimeInterval = 5

    public init(device: ICCameraDevice) { self.device = device }

    public var isDead: Bool { lock.withLock { dead } }

    /// Stops this transport from sending anything further (used when a new session replaces it).
    public func invalidate() { lock.withLock { dead = true } }

    public func send(_ command: PTPCommand, outData: Data?) async throws -> (data: Data, response: PTPResponse) {
        try Task.checkCancellation()
        let opCode = command.code
        if isDead { throw PTPError(operation: opCode, responseCode: nil, underlying: LumixCameraError.connectionLost) }

        await mutex.lock()
        defer { Task { await mutex.unlock() } }
        if isDead { throw PTPError(operation: opCode, responseCode: nil, underlying: LumixCameraError.connectionLost) }
        // Cancelled while waiting for the previous transaction (e.g. the frame pump being
        // stopped for a size change): do not send anything any more.
        try Task.checkCancellation()

        var cmd = command
        cmd.transactionID = lock.withLock {
            defer { nextTransactionID &+= 1 }
            return nextTransactionID
        }

        let encoded = cmd.encoded()
        let timeout = self.timeout
        return try await withCheckedThrowingContinuation { cont in
            let once = ResumeOnce()
            let timeoutItem = DispatchWorkItem { [weak self] in
                if once.claim() {
                    self?.invalidate()
                    cont.resume(throwing: PTPError(operation: opCode, responseCode: nil, underlying: LumixCameraError.timeout))
                }
            }
            once.timeoutItem = timeoutItem
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timeoutItem)
            device.requestSendPTPCommand(encoded, outData: outData) { inData, responseData, error in
                guard once.claim() else { return } // already timed out
                // Answered: drop the pending timeout instead of keeping ~150 of them (5 s × 30 fps) alive.
                once.cancelTimeout()
                if let error {
                    cont.resume(throwing: PTPError(operation: opCode, responseCode: nil, underlying: error))
                    return
                }
                guard let response = PTPResponse(data: responseData) else {
                    cont.resume(throwing: PTPError(operation: opCode, responseCode: nil, underlying: nil))
                    return
                }
                cont.resume(returning: (inData, response))
            }
        }
    }
}

/// Ensures a continuation is resumed exactly once (answer vs. timeout).
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var _timeoutItem: DispatchWorkItem?

    var timeoutItem: DispatchWorkItem? {
        get { lock.withLock { _timeoutItem } }
        set { lock.withLock { _timeoutItem = newValue } }
    }

    func cancelTimeout() {
        let item = lock.withLock { () -> DispatchWorkItem? in
            defer { _timeoutItem = nil }
            return _timeoutItem
        }
        item?.cancel()
    }

    func claim() -> Bool {
        lock.withLock {
            if done { return false }
            done = true
            return true
        }
    }
}

// MARK: - Camera discovery

public enum LumixCameraError: Error, CustomStringConvertible {
    case notFound
    case noPTPSupport(String)
    case sessionFailed(Error)
    case noJPEG
    case timeout
    case connectionLost

    public var description: String {
        switch self {
        case .notFound:
            return "Keine Lumix-Kamera gefunden. USB-Modus der Kamera auf „PC(Tether)“ stellen und per USB anschließen."
        case .noPTPSupport(let name):
            return "\(name) nimmt keine PTP-Befehle an."
        case .sessionFailed(let e):
            return "Sitzung mit der Kamera konnte nicht geöffnet werden: \(e.localizedDescription)"
        case .noJPEG:
            return "Die Kamera hat kein Live-View-Bild (JPEG) geliefert."
        case .timeout:
            return "Die Kamera antwortet nicht. Nutzt eine andere App (z. B. Dragonframe) sie gerade?"
        case .connectionLost:
            return "Verbindung zur Kamera unterbrochen."
        }
    }

    /// True for errors after which the session is unusable and must be reopened.
    public static func isFatal(_ error: Error) -> Bool {
        let inner = (error as? PTPError)?.underlying ?? error
        switch inner as? LumixCameraError {
        case .timeout, .connectionLost: return true
        default: return false
        }
    }
}

/// Watches for Panasonic PTP cameras and opens a session. Must be used on the main thread
/// (ImageCaptureCore delivers delegate callbacks on the main run loop).
///
/// `device` is the camera currently attached (set on add, cleared on remove). Each session
/// attempt gets a new generation number; callbacks from older attempts are ignored, so a
/// late "session opened" can never hand out a stale camera.
@MainActor
public final class LumixCameraFinder: NSObject {
    public static let panasonicVendorID = 0x04DA

    public var onConnect: ((LumixCamera, String) -> Void)?
    public var onDisconnect: (() -> Void)?
    public var onLog: ((String) -> Void)?
    /// Called for every PTP event the camera sends (e.g. a setting changed on the camera).
    public var onEvent: (() -> Void)?

    private let browser = ICDeviceBrowser()
    private var device: ICCameraDevice?
    private var transport: ICCPTPTransport?
    private var generation = 0

    public override init() {
        super.init()
        browser.delegate = self
        let mask = ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: mask) ?? .camera
    }

    public func start() { browser.start() }

    /// Closes the current session and opens a new one. If no camera is attached,
    /// restarts discovery so a re-plugged or restarted camera is picked up.
    public func reconnect() {
        onLog?("Verbinde neu …")
        generation += 1
        transport?.invalidate()
        transport = nil
        guard let camera = device else {
            restartDiscovery()
            return
        }
        let gen = generation
        var reopened = false
        let reopen = { [weak self] in
            guard let self, !reopened, gen == self.generation else { return }
            reopened = true
            // The camera may have been removed while the session was closing.
            if self.device === camera { self.open(camera) } else { self.restartDiscovery() }
        }
        camera.requestCloseSession(options: nil) { _ in Task { @MainActor in reopen() } }
        // If closing hangs (camera busy elsewhere), try opening anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { reopen() } }
    }

    public func stop() {
        generation += 1
        transport?.invalidate()
        transport = nil
        browser.stop()
        if let device { device.requestCloseSession(options: nil) { _ in } }
        device = nil
    }

    private func restartDiscovery() {
        device = nil
        browser.stop()
        browser.start()
    }

    private func isLumix(_ device: ICDevice) -> Bool {
        if device.usbVendorID == Self.panasonicVendorID { return true }
        let name = (device.name ?? "").lowercased()
        return name.contains("lumix") || name.contains("panasonic") || name.contains("dc-g") || name.contains("dc-s")
    }

    private func open(_ camera: ICCameraDevice) {
        let name = camera.name ?? "Lumix"
        onLog?("Gefunden: \(name) (USB \(String(format: "%04X:%04X", camera.usbVendorID, camera.usbProductID)))")
        generation += 1
        let gen = generation
        device = camera
        camera.delegate = self
        camera.requestOpenSession(options: nil) { [weak self] error in
            Task { @MainActor in
                guard let self, gen == self.generation, self.device === camera else { return }
                if let error {
                    self.onLog?(LumixCameraError.sessionFailed(error).description + " Neuer Versuch in 3 s …")
                    // Forget the device and rediscover it, so the next attempt starts clean.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        MainActor.assumeIsolated {
                            guard gen == self.generation else { return }
                            self.restartDiscovery()
                        }
                    }
                    return
                }
                if !camera.capabilities.contains(ICDeviceCapability.cameraDeviceCanAcceptPTPCommands.rawValue) {
                    self.onLog?(LumixCameraError.noPTPSupport(name).description)
                }
                let transport = ICCPTPTransport(device: camera)
                self.transport = transport
                self.onConnect?(LumixCamera(transport: transport), name)
            }
        }
    }
}

extension LumixCameraFinder: ICDeviceBrowserDelegate {
    public nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        MainActor.assumeIsolated {
            guard self.device == nil, let camera = device as? ICCameraDevice, isLumix(camera) else { return }
            open(camera)
        }
    }

    public nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        MainActor.assumeIsolated {
            guard device === self.device else { return }
            self.device = nil
            generation += 1
            transport?.invalidate()
            transport = nil
            onLog?("Kamera getrennt.")
            onDisconnect?()
        }
    }
}

extension LumixCameraFinder: ICCameraDeviceDelegate {
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    public nonisolated func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {
        Task { @MainActor in self.onEvent?() }
    }
    public nonisolated func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {}
    public nonisolated func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    public nonisolated func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
    public nonisolated func didRemove(_ device: ICDevice) {}
    public nonisolated func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}
    public nonisolated func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {}
}

// MARK: - High-level camera API

public actor LumixCamera {
    public let transport: PTPTransport
    public private(set) var liveViewRunning = false

    public init(transport: PTPTransport) { self.transport = transport }

    @discardableResult
    private func run(_ code: UInt16, _ params: [UInt32] = [], out: Data? = nil) async throws -> Data {
        let (data, response) = try await transport.send(PTPCommand(code: code, params: params), outData: out)
        guard response.isOK else { throw PTPError(operation: code, responseCode: response.code, underlying: nil) }
        return data
    }

    // Live view

    /// Size chosen by the user. Nil = keep whatever the camera delivers, or the largest
    /// size if it delivers no JPEG at all.
    public var preferredLiveViewSize: LiveViewSize?
    /// Size last set successfully in this session (avoids re-setting the active size,
    /// which the GH7 rejects with InvalidParameter 0x201D).
    private var appliedLiveViewSize: LiveViewSize?

    public func setPreferredLiveViewSize(_ size: LiveViewSize?) { preferredLiveViewSize = size }

    /// Starts live view. The GH7's "current size" query is unreliable (it reports 320×240 even
    /// while sending 1280×960), so the decision is based on whether real JPEG frames arrive:
    /// - a user-chosen size is set unless it was already applied in this session
    /// - otherwise the size is only set when the camera sends metadata without a JPEG
    /// A rejected size change is not fatal; live view keeps its previous size.
    public func startLiveView() async throws {
        try await run(PanasonicOp.liveview, [PanasonicOp.liveviewStart])
        liveViewRunning = true
        try await Task.sleep(nanoseconds: 200_000_000)

        if let wanted = preferredLiveViewSize, wanted != appliedLiveViewSize {
            if (try? await setLiveViewSize(wanted)) != nil { appliedLiveViewSize = wanted }
        } else if preferredLiveViewSize == nil, (try? await liveViewFrame(maxTries: 10)) == nil {
            let largest = (try? await liveViewSizes())?.max { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
            if let largest, (try? await setLiveViewSize(largest)) != nil { appliedLiveViewSize = largest }
        }
        try await Task.sleep(nanoseconds: 200_000_000)
    }

    /// Changes the size while live view keeps running. Callers must make sure no frame
    /// request is in flight (the GH7 crashes when the size changes during a frame transfer).
    public func changeLiveViewSize(_ size: LiveViewSize) async throws {
        preferredLiveViewSize = size
        guard size != appliedLiveViewSize else { return }
        do {
            try await setLiveViewSize(size)
        } catch let e as PTPError where e.responseCode == 0x201D {
            // Rejected because it is already active.
        }
        appliedLiveViewSize = size
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    public func currentLiveViewSize() async throws -> LiveViewSize? {
        let data = try await run(PanasonicOp.getLiveViewParameters, [PanasonicOp.liveviewParamsCurrent])
        return PanasonicCodec.parseCurrentLiveViewSize(data)
    }

    public func stopLiveView() async throws {
        guard liveViewRunning else { return }
        liveViewRunning = false
        try await run(PanasonicOp.liveview, [PanasonicOp.liveviewStop])
    }

    /// Fetches one live view frame as JPEG. Retries while the camera reports DeviceBusy.
    public func liveViewFrame(maxTries: Int = 25) async throws -> Data {
        for _ in 0 ..< maxTries {
            let (data, response) = try await transport.send(PTPCommand(code: PanasonicOp.liveviewImage), outData: nil)
            if response.code == PTPResponseCode.deviceBusy {
                try await Task.sleep(nanoseconds: 20_000_000)
                continue
            }
            if frameSamplesWanted > 0 { recordFrameSample(data, responseCode: response.code) }
            guard response.isOK else {
                throw PTPError(operation: PanasonicOp.liveviewImage, responseCode: response.code, underlying: nil)
            }
            guard let jpeg = PanasonicCodec.extractJPEG(data) else { throw LumixCameraError.noJPEG }
            return jpeg
        }
        throw PTPError(operation: PanasonicOp.liveviewImage, responseCode: PTPResponseCode.deviceBusy, underlying: nil)
    }

    // Diagnostics (camera report): read-only, never changes a setting or the live view size.

    /// Frames still to be described by `recordFrameSample` (0 = none wanted, no extra work per frame).
    private var frameSamplesWanted = 0
    private var frameSamples: [LiveFrameSample] = []

    private func recordFrameSample(_ data: Data, responseCode: UInt16) {
        frameSamples.append(LiveFrameSample(data: data, responseCode: responseCode))
        frameSamplesWanted -= 1
    }

    /// Describes the next `count` frames that the running live view (the app's frame pump)
    /// fetches anyway. Sends no PTP command itself, so the stream is not touched.
    /// Returns fewer samples when the frames do not arrive within `timeout`.
    public func sampleRunningLiveView(count: Int, timeout: TimeInterval = 3) async -> [LiveFrameSample] {
        frameSamples = []
        frameSamplesWanted = count
        defer { frameSamplesWanted = 0 }
        let deadline = Date().addingTimeInterval(timeout)
        while frameSamples.count < count, Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return Array(frameSamples.prefix(count))
    }

    /// Starts live view only for the report, fetches `count` frames and stops it again.
    /// Unlike `startLiveView` it never sets a size. Refuses (nil) while live view is running.
    /// Returns the samples and, if one occurred, the first error.
    public func sampleTemporaryLiveView(count: Int) async -> (samples: [LiveFrameSample], error: Error?)? {
        guard !liveViewRunning else { return nil }
        var samples: [LiveFrameSample] = []
        var firstError: Error?
        do {
            try await run(PanasonicOp.liveview, [PanasonicOp.liveviewStart])
        } catch {
            return ([], error)
        }
        liveViewRunning = true
        try? await Task.sleep(nanoseconds: 300_000_000)
        var tries = 0
        while samples.count < count, tries < count * 25 {
            tries += 1
            do {
                let (data, response) = try await transport.send(PTPCommand(code: PanasonicOp.liveviewImage), outData: nil)
                if response.code == PTPResponseCode.deviceBusy {
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    continue
                }
                samples.append(LiveFrameSample(data: data, responseCode: response.code))
                try? await Task.sleep(nanoseconds: 40_000_000)
            } catch {
                firstError = error
                break
            }
        }
        if samples.count < count, firstError == nil {
            firstError = PTPError(operation: PanasonicOp.liveviewImage, responseCode: PTPResponseCode.deviceBusy, underlying: nil)
        }
        liveViewRunning = false
        if !LumixCameraError.isFatal(firstError ?? CancellationError()) {
            do { try await run(PanasonicOp.liveview, [PanasonicOp.liveviewStop]) } catch {
                if firstError == nil { firstError = error }
            }
        }
        return (samples, firstError)
    }

    /// PTP GetDeviceInfo (0x1001): supported operations, events and properties, model, firmware.
    public func deviceInfo() async throws -> PTPDeviceInfo {
        PTPDeviceInfo.parse(try await run(PTPOp.getDeviceInfo))
    }

    public func liveViewSizes() async throws -> [LiveViewSize] {
        let data = try await run(PanasonicOp.getLiveViewParameters, [PanasonicOp.liveviewParamsAll])
        return PanasonicCodec.parseLiveViewSizes(data)
    }

    public func setLiveViewSize(_ size: LiveViewSize) async throws {
        try await run(PanasonicOp.setLiveViewParameters, [PanasonicOp.liveviewParamsCurrent],
                      out: PanasonicCodec.encodeLiveViewSize(size))
    }

    // Settings

    public func descriptor(for setting: LumixSetting) async throws -> PropertyDescriptor {
        let data: Data
        do {
            data = try await run(PanasonicOp.listProperty, [setting.readCode, 0, 0])
        } catch let error where setting.isFocusSetting && !LumixCameraError.isFatal(error) {
            // Not every model lists the AF sub-properties: fall back to the bare value
            // (GetProperty of these codes works on a DC-GH7); the app then offers its known values.
            return PropertyDescriptor(current: try await value(of: setting.readCode), allowed: [])
        }
        guard var desc = PanasonicCodec.parseListProperty(data, valueSize: setting.valueSize) else {
            if setting.isFocusSetting {
                return PropertyDescriptor(current: try await value(of: setting.readCode), allowed: [])
            }
            throw PTPError(operation: PanasonicOp.listProperty, responseCode: PTPResponseCode.generalError, underlying: nil)
        }
        // Some values (ISO, shutter) report the effective value only via the _Param code.
        if setting.readCode != setting.writeCode,
           let current = try? await value(of: setting.writeCode), current != 0 {
            desc.current = current
        }
        return desc
    }

    public func value(of code: UInt32) async throws -> UInt32 {
        let data = try await run(PanasonicOp.getProperty, [code])
        guard let v = PanasonicCodec.parseGetProperty(data) else {
            throw PTPError(operation: PanasonicOp.getProperty, responseCode: PTPResponseCode.generalError, underlying: nil)
        }
        return v
    }

    public func set(_ setting: LumixSetting, to value: UInt32) async throws {
        let payload = PanasonicCodec.encodeSetProperty(code: setting.writeCode, value: value, size: setting.valueSize)
        try await run(PanasonicOp.setProperty, [setting.writeCode], out: payload)
    }

    /// Compact snapshot of the camera's mode and exposure state (mode dial, creative video
    /// settings, shutter time/angle, aperture, ISO, white balance, exposure compensation,
    /// AF config group 0x02000070 with focus mode, AF mode and subject detection).
    /// Comparing two snapshots tells whether something changed on the camera itself.
    public func settingsFingerprint() async throws -> Data {
        var result = Data()
        for code: UInt32 in [0x0200_0080, 0x0200_0030, 0x0200_0040, 0x0200_0020, 0x0200_0050, 0x0200_0060, 0x0200_0011,
                             0x0200_00E0, 0x0200_01D1, 0x0200_0070] {
            let (data, response) = try await transport.send(PTPCommand(code: PanasonicOp.getProperty, params: [code]), outData: nil)
            result.append(response.isOK ? data : Data())
        }
        return result
    }

    /// Current AF area as the camera reports it (0x020001D1): centre and size on a 0…1000 scale.
    public func afArea() async throws -> AFArea? {
        let data = try await run(PanasonicOp.getProperty, [0x0200_01D1])
        return PanasonicCodec.parseAFArea(data)
    }

    private func recCtrl(_ id: UInt32, _ payload: Data = Data()) async throws {
        try await run(PanasonicOp.recCtrlWithData, [id], out: PanasonicCodec.encodeRecCtrl(id, payload: payload))
    }

    /// Moves the AF area to (x, y) on the 0…1000 image scale, like touch AF on the camera.
    public func moveAFArea(x: Int, y: Int) async throws {
        try await recCtrl(PanasonicOp.afAreaStart, PanasonicCodec.encodePosition(x: min(1000, max(0, x)), y: min(1000, max(0, y))))
        try await recCtrl(PanasonicOp.afAreaEnd)
    }

    /// Puts the AF area back in the centre.
    public func resetAFArea() async throws {
        try await recCtrl(PanasonicOp.afAreaReset)
    }

    /// AF OFF on: autofocus pauses (like holding the camera's AF-OFF button). Off: released again.
    public func setAFOff(_ on: Bool) async throws {
        try await run(PanasonicOp.recCtrlAFAE, [on ? PanasonicOp.afOff : PanasonicOp.afaeLockClear])
    }

    /// Triggers one-shot autofocus.
    public func autofocus() async throws {
        try await run(PanasonicOp.recCtrlAFAE, [PanasonicOp.afOneShot])
    }
}
