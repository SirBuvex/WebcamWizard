import CoreImage
import CoreMediaIO
import CoreText
import Foundation
import IOKit.audio
import os.log

private let logger = Logger(subsystem: LumixCamShared.extensionBundleID, category: "extension")

private func hostTimeSeconds() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
private func nanoseconds(_ seconds: Double) -> UInt64 { UInt64(max(0, seconds) * Double(NSEC_PER_SEC)) }

// MARK: - Hub

/// Routes frames from the host app to the visible cameras.
///
/// - The **input** device ("LUMIX GH7 Eingang") only has a sink stream; the host app feeds it.
///   It has no video output, so video apps do not list it.
/// - One **output** camera per aspect ratio ("LUMIX GH7 16:9", "LUMIX GH7 4:3", …, see
///   `LumixCamShared.presets`) plus the custom cameras "LUMIX GH7 Preset A (5:4)" and
///   "LUMIX GH7 Preset B (2.35:1)", each offering exactly one native format.
///
/// Published are: the preset chosen in the app (only when a preset is chosen), A and B always
/// (with the ratio the host set, also when not chosen), and every camera an app still streams.
/// The host tells the chosen format (`wantedFormatSelector`) and the A/B settings
/// (`customSlotsSelector`) through custom properties of the input device. A camera an app streams
/// from stays unchanged – same format, same name, same crop/bars, the host keeps rendering frames
/// for it – until no app streams from it any more; then it is removed, or (A/B, a changed ratio)
/// replaced by a camera with the same IDs and the new format and name. A device's name cannot
/// change while it exists (`CMIOExtensionDevice.localizedName` is read-only, there is no name
/// property), so replacing it is the only way to update the name. The host learns which cameras
/// stream from a read-only property (`streamingFormatsSelector`).
///
/// Frames are routed by their pixel size: each size belongs to at most one camera (A and B use
/// disjoint size classes and never a preset size, see `LumixCamShared.slotFormat`).
///
/// Fallbacks: a host that never sets the property (older version) makes the frame size choose the
/// format. A streaming camera that gets no frames of its own size for 0.5 s gets the chosen
/// format's frames fitted in with bars, and after 1 s without any host frame a placeholder.
final class CameraHub {
    let queue = DispatchQueue(label: "lumixcam.extension", qos: .userInteractive)
    private unowned let provider: CMIOExtensionProvider

    private var input: InputDevice!
    /// Published cameras by `CameraSpec.key`.
    private var outputs: [String: OutputCamera] = [:]
    /// Format chosen in the host app.
    private var wanted: LumixCamShared.OutputFormat
    /// Current settings of the custom cameras A and B (from the host, remembered across restarts).
    private var slots: [LumixCamShared.SlotConfig] = []
    /// The host set `wanted` through the property; then frame sizes no longer choose it.
    private var wantedFromHost = false
    /// Sizes of the streaming cameras for the property `streamingFormatsSelector`; read from the
    /// provider's queue, so guarded by a lock.
    private let streamingLock = NSLock()
    private var _streamingFormats = ""
    var streamingFormats: String { streamingLock.withLock { _streamingFormats } }
    private var _wantedFormat = ""
    var wantedFormat: String { streamingLock.withLock { _wantedFormat } }
    private var _customSlots = ""
    var customSlots: String { streamingLock.withLock { _customSlots } }

    private lazy var ciContext = CIContext(options: [.cacheIntermediates: false])

    private var sinkClient: CMIOExtensionClient?
    private var sinkGeneration = 0
    private var lastHostFrame = -Double.infinity
    private var placeholderTimer: DispatchSourceTimer?

    private static let wantedSizeKey = "lastSize"
    private static let legacyWantedKey = "lastFormat"
    private static let slotsKey = "customSlots"

    init(provider: CMIOExtensionProvider) {
        self.provider = provider
        // The extension's own defaults (its own sandbox) remember the last format across restarts.
        let defaults = UserDefaults.standard
        if let size = defaults.array(forKey: Self.wantedSizeKey) as? [Int], size.count == 2,
           LumixCamShared.isPlausible(width: size[0], height: size[1]) {
            wanted = LumixCamShared.OutputFormat(width: size[0], height: size[1])
        } else {
            // Earlier versions stored an index: 0 = 16:9, 1 = 4:3.
            let index = min(max(defaults.integer(forKey: Self.legacyWantedKey), 0), 1)
            wanted = LumixCamShared.presets[index].format
        }

        _wantedFormat = LumixCamShared.encode([wanted])
        slots = LumixCamShared.decodeSlots(defaults.string(forKey: Self.slotsKey) ?? "")
        _customSlots = LumixCamShared.encode(slots)

        // The sink accepts every size; its format list only announces the presets.
        let sinkFormats = LumixCamShared.presets.compactMap { MediaFormat($0.format)?.streamFormat }
        input = InputDevice(hub: self, formats: sinkFormats)
        do { try provider.addDevice(input.device) } catch { fatalError("Failed to add input device: \(error)") }
        queue.sync { ensureOutputs() }
        startPlaceholderTimer()
    }

    // MARK: Outputs

    /// Cameras that should exist now: the chosen preset, A and B.
    private func desiredCameras() -> [LumixCamShared.CameraSpec] {
        var specs = slots.map(LumixCamShared.slotCamera)
        if let p = LumixCamShared.presets.first(where: { $0.format == wanted }) {
            specs.insert(LumixCamShared.presetCamera(p), at: 0)
        } else if !specs.contains(where: { $0.format == wanted }), let slot = LumixCamShared.slot(ofSize: wanted),
                  !slots.contains(where: { $0.slot == slot }) {
            // A custom size without A/B settings (older host, or remembered from version 1.1).
            specs.append(LumixCamShared.slotCamera(.init(slot: slot, format: wanted,
                                                         label: LumixCamShared.ratioLabel(wanted.aspect))))
        }
        return specs
    }

    /// Adds missing cameras, replaces idle cameras whose format or name is outdated and removes
    /// idle cameras that are no longer wanted. Streaming cameras stay as they are.
    private func ensureOutputs() {
        let specs = desiredCameras()
        for spec in specs {
            if let existing = outputs[spec.key], existing.spec != spec, !existing.streaming {
                remove(existing)
            }
            if outputs[spec.key] == nil, let media = MediaFormat(spec.format) {
                let camera = OutputCamera(hub: self, spec: spec, format: media)
                do {
                    try provider.addDevice(camera.device)
                    outputs[spec.key] = camera
                    logger.info("Added camera \(camera.device.localizedName)")
                } catch {
                    logger.error("Adding camera failed: \(error.localizedDescription)")
                }
            }
        }
        for (key, camera) in outputs where !camera.streaming && !specs.contains(where: { $0.key == key }) {
            remove(camera)
        }
        updateStreamingFormats()
    }

    private func updateStreamingFormats() {
        let value = LumixCamShared.encode(outputs.values.filter(\.streaming).map(\.format.format)
            .sorted { ($0.width, $0.height) < ($1.width, $1.height) })
        let changed = streamingLock.withLock {
            defer { _streamingFormats = value }
            return _streamingFormats != value
        }
        if changed { input.notifyStreamingFormats(value) }
    }

    /// Format chosen in the host app (custom property of the input device).
    func setWanted(_ value: String) {
        guard let format = LumixCamShared.decode(value).first else { return }
        queue.async {
            self.wantedFromHost = true
            guard format != self.wanted else { return }
            self.setWanted(format)
        }
    }

    /// Settings of the custom cameras A and B (custom property of the input device).
    func setSlots(_ value: String) {
        let decoded = LumixCamShared.decodeSlots(value)
        queue.async {
            // One per slot, in its size class (so sizes are unique, see `slotFormat`). A slot the
            // host leaves out (invalid input in the app) keeps its last setting.
            var bySlot = Dictionary(uniqueKeysWithValues: self.slots.map { ($0.slot, $0) })
            for c in decoded where LumixCamShared.slot(ofSize: c.format) == c.slot { bySlot[c.slot] = c }
            let new = LumixCamShared.CustomSlot.allCases.compactMap { bySlot[$0] }
            guard new != self.slots else { return }
            self.slots = new
            self.streamingLock.withLock { self._customSlots = LumixCamShared.encode(new) }
            UserDefaults.standard.set(LumixCamShared.encode(new), forKey: Self.slotsKey)
            self.ensureOutputs()
        }
    }

    private func setWanted(_ format: LumixCamShared.OutputFormat) {
        wanted = format
        streamingLock.withLock { _wantedFormat = LumixCamShared.encode([format]) }
        UserDefaults.standard.set([format.width, format.height], forKey: Self.wantedSizeKey)
        ensureOutputs()
    }

    private func remove(_ camera: OutputCamera) {
        do {
            try provider.removeDevice(camera.device)
            if outputs[camera.key] === camera { outputs[camera.key] = nil }
            logger.info("Removed camera \(camera.device.localizedName)")
        } catch {
            logger.error("Removing camera failed: \(error.localizedDescription)")
        }
    }

    func outputStarted(_ camera: OutputCamera) {
        queue.async {
            camera.streaming = true
            camera.lastOwnFrame = hostTimeSeconds() // grace period before the fallback
            self.updateStreamingFormats()
        }
    }

    func outputStopped(_ camera: OutputCamera) {
        queue.async {
            camera.streaming = false
            // The last app left the camera: if its format or name is outdated, it can go now
            // (or be replaced by one with the current setting).
            self.ensureOutputs()
        }
    }

    // MARK: Input (from host app)

    func startSink(client: CMIOExtensionClient) {
        queue.async {
            self.sinkGeneration += 1
            self.sinkClient = client
            self.consume(generation: self.sinkGeneration)
        }
    }

    func stopSink() {
        queue.async {
            self.sinkGeneration += 1
            self.sinkClient = nil
        }
    }

    func clientDisconnected(_ client: CMIOExtensionClient) {
        queue.async {
            guard let current = self.sinkClient, current.clientID == client.clientID else { return }
            self.sinkGeneration += 1
            self.sinkClient = nil
        }
    }

    private func consume(generation: Int) {
        guard generation == sinkGeneration, let client = sinkClient else { return }
        input.sink.stream.consumeSampleBuffer(from: client) { [weak self] sbuf, seq, _, hasMore, _ in
            guard let self else { return }
            self.queue.async {
                guard generation == self.sinkGeneration else { return } // stopped or restarted meanwhile
                if let sbuf {
                    self.received(sbuf)
                    let now = hostTimeSeconds()
                    self.input.sink.stream.notifyScheduledOutputChanged(
                        CMIOExtensionScheduledOutput(sequenceNumber: seq, hostTimeInNanoseconds: nanoseconds(now)))
                    if hasMore {
                        self.consume(generation: generation)
                    } else {
                        self.queue.asyncAfter(deadline: .now() + .milliseconds(5)) { self.consume(generation: generation) }
                    }
                } else {
                    // Nothing queued: poll every 5 ms while frames flow, every 50 ms when idle.
                    let idle = hostTimeSeconds() - self.lastHostFrame > 1
                    self.queue.asyncAfter(deadline: .now() + .milliseconds(idle ? 50 : 5)) { self.consume(generation: generation) }
                }
            }
        }
    }

    /// A frame from the host goes to the streaming camera of its size. Each streaming camera gets
    /// its own frames (own format, own crop/bars); a host frame is never re-fitted unless the
    /// fallback below kicks in.
    private func received(_ sbuf: CMSampleBuffer) {
        let now = hostTimeSeconds()
        lastHostFrame = now
        guard let pb = CMSampleBufferGetImageBuffer(sbuf) else { return }
        let size = LumixCamShared.OutputFormat(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        guard LumixCamShared.isPlausible(width: size.width, height: size.height) else { return }
        // Older host without the property: a size no streaming camera uses is the chosen one.
        if !wantedFromHost, size != wanted, !outputs.values.contains(where: { $0.streaming && $0.format.format == size }) {
            setWanted(size)
        }
        let time = nanoseconds(now)
        for camera in outputs.values where camera.streaming {
            if camera.format.format == size {
                camera.lastOwnFrame = now
                camera.stream.stream.send(sbuf, discontinuity: [], hostTimeInNanoseconds: time)
            } else if size == wanted, now - camera.lastOwnFrame > 0.5, let frame = adapt(sbuf, to: camera.format) {
                // Fallback: the host renders nothing for this camera (e.g. it missed that the
                // camera streams). Better the chosen format with bars than a frozen picture.
                camera.stream.stream.send(frame, discontinuity: [], hostTimeInNanoseconds: time)
            }
        }
    }

    // MARK: Frames

    /// Passes a host frame through when it has the camera's format; otherwise letterboxes it.
    /// Only the fallback in `received` uses this.
    private func adapt(_ sbuf: CMSampleBuffer, to media: MediaFormat) -> CMSampleBuffer? {
        guard let source = CMSampleBufferGetImageBuffer(sbuf) else { return nil }
        if CMVideoFormatDescriptionMatchesImageBuffer(media.description, imageBuffer: source) { return sbuf }

        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, media.pool, &out) == kCVReturnSuccess,
              let out else { return nil }
        let target = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(out), height: CVPixelBufferGetHeight(out))
        let image = CIImage(cvPixelBuffer: source)
        let scale = min(target.width / image.extent.width, target.height / image.extent.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let placed = scaled.transformed(by: CGAffineTransform(translationX: (target.width - scaled.extent.width) / 2,
                                                               y: (target.height - scaled.extent.height) / 2))
        ciContext.render(placed.composited(over: CIImage(color: .black).cropped(to: target)), to: out)
        return makeSampleBuffer(out, format: media.description)
    }

    private func makeSampleBuffer(_ pixelBuffer: CVPixelBuffer, format: CMFormatDescription) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: LumixCamShared.frameRate),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sbuf: CMSampleBuffer?
        guard CMSampleBufferCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, dataReady: true,
                                                 makeDataReadyCallback: nil, refcon: nil, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &sbuf) == noErr else { return nil }
        return sbuf
    }

    // MARK: Placeholder

    /// Streaming cameras get a placeholder at 30 fps when the host sent nothing for 1 s.
    private func startPlaceholderTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / Double(LumixCamShared.frameRate))
        timer.setEventHandler { [weak self] in
            guard let self, hostTimeSeconds() - self.lastHostFrame > 1 else { return }
            for camera in self.outputs.values where camera.streaming {
                if camera.placeholder == nil { camera.placeholder = self.makePlaceholder(camera.format.pool) }
                guard let pb = camera.placeholder,
                      let sbuf = self.makeSampleBuffer(pb, format: camera.format.description) else { continue }
                camera.stream.stream.send(sbuf, discontinuity: [], hostTimeInNanoseconds: nanoseconds(hostTimeSeconds()))
            }
        }
        timer.resume()
        placeholderTimer = timer
    }

    private func makePlaceholder(_ pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb) == kCVReturnSuccess,
              let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return pb }
        ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // Narrow formats (1:1, 9:16, 4:5) get smaller text so the hint still fits.
        let k = min(1, Double(w) / 1440)
        drawCentered(ctx, "LUMIX GH7", size: 72 * k, width: w, y: Double(h) / 2 + 30 * k, gray: 0.9)
        drawCentered(ctx, "LumixCam öffnen, USB-Modus „PC(Tether)“ wählen", size: 34 * k, width: w, y: Double(h) / 2 - 50 * k, gray: 0.6)
        return pb
    }

    private func drawCentered(_ ctx: CGContext, _ text: String, size: CGFloat, width canvasWidth: Int, y: Double, gray: CGFloat) {
        let font = CTFontCreateWithName("Helvetica Neue" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: (Double(canvasWidth) - width) / 2, y: y)
        CTLineDraw(line, ctx)
    }
}

// MARK: - Devices

private func makeDeviceProperties(_ properties: Set<CMIOExtensionProperty>) -> CMIOExtensionDeviceProperties {
    let p = CMIOExtensionDeviceProperties(dictionary: [:])
    if properties.contains(.deviceTransportType) { p.transportType = kIOAudioDeviceTransportTypeVirtual }
    if properties.contains(.deviceModel) { p.model = LumixCamShared.deviceModel }
    return p
}

private let wantedFormatProperty = CMIOExtensionProperty(rawValue: LumixCamShared.propertyName(LumixCamShared.wantedFormatSelector))
private let streamingFormatsProperty = CMIOExtensionProperty(rawValue: LumixCamShared.propertyName(LumixCamShared.streamingFormatsSelector))
private let customSlotsProperty = CMIOExtensionProperty(rawValue: LumixCamShared.propertyName(LumixCamShared.customSlotsSelector))

/// Hidden device that receives frames from the host app (sink stream only, no video output).
/// Its custom properties are the control channel to the host (see `LumixCamShared`).
final class InputDevice: NSObject, CMIOExtensionDeviceSource {
    private(set) var device: CMIOExtensionDevice!
    private(set) var sink: ExtensionSinkSource!
    private unowned let hub: CameraHub

    init(hub: CameraHub, formats: [CMIOExtensionStreamFormat]) {
        self.hub = hub
        super.init()
        device = CMIOExtensionDevice(localizedName: LumixCamShared.inputDeviceName, deviceID: LumixCamShared.deviceUUID,
                                     legacyDeviceID: LumixCamShared.deviceUUID.uuidString, source: self)
        sink = ExtensionSinkSource(localizedName: "\(LumixCamShared.deviceName) Sink", streamID: LumixCamShared.sinkStreamUUID,
                                   formats: formats, hub: hub)
        do { try device.addStream(sink.stream) } catch { fatalError("Failed to add sink: \(error)") }
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.deviceTransportType, .deviceModel, wantedFormatProperty, streamingFormatsProperty, customSlotsProperty]
    }

    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let p = makeDeviceProperties(properties)
        if properties.contains(wantedFormatProperty) {
            p.setPropertyState(CMIOExtensionPropertyState(value: hub.wantedFormat as NSString,
                                                          attributes: CMIOExtensionPropertyAttributes(minValue: nil, maxValue: nil,
                                                                                                      validValues: nil, readOnly: false)),
                               forProperty: wantedFormatProperty)
        }
        if properties.contains(customSlotsProperty) {
            p.setPropertyState(CMIOExtensionPropertyState(value: hub.customSlots as NSString,
                                                          attributes: CMIOExtensionPropertyAttributes(minValue: nil, maxValue: nil,
                                                                                                      validValues: nil, readOnly: false)),
                               forProperty: customSlotsProperty)
        }
        if properties.contains(streamingFormatsProperty) {
            p.setPropertyState(CMIOExtensionPropertyState(value: hub.streamingFormats as NSString,
                                                          attributes: CMIOExtensionPropertyAttributes<NSString>.readOnlyPropertyAttribute),
                               forProperty: streamingFormatsProperty)
        }
        return p
    }

    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {
        // Slots first: a wanted A/B size is then already known.
        if let value = deviceProperties.propertiesDictionary[customSlotsProperty]?.value as? String {
            hub.setSlots(value)
        }
        if let value = deviceProperties.propertiesDictionary[wantedFormatProperty]?.value as? String {
            hub.setWanted(value)
        }
    }

    func notifyStreamingFormats(_ value: String) {
        device.notifyPropertiesChanged([streamingFormatsProperty: CMIOExtensionPropertyState<AnyObject>(value: value as NSString)])
    }
}

/// Format description, stream format and buffer pool for one output size.
final class MediaFormat {
    let format: LumixCamShared.OutputFormat
    let description: CMFormatDescription
    let pool: CVPixelBufferPool
    let streamFormat: CMIOExtensionStreamFormat

    init?(_ format: LumixCamShared.OutputFormat) {
        self.format = format
        var fd: CMFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: kCVPixelFormatType_32BGRA,
                                       width: Int32(format.width), height: Int32(format.height),
                                       extensions: nil, formatDescriptionOut: &fd)
        let attrs: [String: Any] = [
            kCVPixelBufferWidthKey as String: format.width,
            kCVPixelBufferHeightKey as String: format.height,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
        guard let fd, let pool else {
            logger.error("Failed to create format \(format.width)×\(format.height)")
            return nil
        }
        description = fd
        self.pool = pool
        let frameDuration = CMTime(value: 1, timescale: LumixCamShared.frameRate)
        streamFormat = CMIOExtensionStreamFormat(formatDescription: fd, maxFrameDuration: frameDuration,
                                                 minFrameDuration: frameDuration, validFrameDurations: nil)
    }
}

/// A camera that video apps see, offering exactly one native format.
final class OutputCamera: NSObject, CMIOExtensionDeviceSource {
    let spec: LumixCamShared.CameraSpec
    var key: String { spec.key }
    let format: MediaFormat
    private(set) var device: CMIOExtensionDevice!
    private(set) var stream: ExtensionStreamSource!
    /// An app is streaming from this camera. Only touched on the hub's queue.
    var streaming = false
    /// Cached placeholder frame. Only touched on the hub's queue.
    var placeholder: CVPixelBuffer?
    /// Host time of the last frame rendered for this camera's size. Only touched on the hub's queue.
    var lastOwnFrame = -Double.infinity

    init(hub: CameraHub, spec: LumixCamShared.CameraSpec, format: MediaFormat) {
        self.spec = spec
        self.format = format
        super.init()
        device = CMIOExtensionDevice(localizedName: spec.name, deviceID: spec.deviceID,
                                     legacyDeviceID: spec.deviceID.uuidString, source: self)
        stream = ExtensionStreamSource(localizedName: "\(spec.name) Video", streamID: spec.streamID, format: format.streamFormat,
                                       onStart: { [weak self, unowned hub] in if let self { hub.outputStarted(self) } },
                                       onStop: { [weak self, unowned hub] in if let self { hub.outputStopped(self) } })
        do { try device.addStream(stream.stream) } catch { fatalError("Failed to add stream: \(error)") }
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.deviceTransportType, .deviceModel] }
    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        makeDeviceProperties(properties)
    }
    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {}
}

// MARK: - Streams

final class ExtensionStreamSource: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    private let format: CMIOExtensionStreamFormat
    private let onStart: () -> Void
    private let onStop: () -> Void

    init(localizedName: String, streamID: UUID, format: CMIOExtensionStreamFormat,
         onStart: @escaping () -> Void, onStop: @escaping () -> Void) {
        self.format = format
        self.onStart = onStart
        self.onStop = onStop
        super.init()
        stream = CMIOExtensionStream(localizedName: localizedName, streamID: streamID, direction: .source,
                                     clockType: .hostTime, source: self)
    }

    var formats: [CMIOExtensionStreamFormat] { [format] }

    var availableProperties: Set<CMIOExtensionProperty> { [.streamActiveFormatIndex, .streamFrameDuration] }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let p = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { p.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { p.frameDuration = CMTime(value: 1, timescale: LumixCamShared.frameRate) }
        return p
    }

    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {}
    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool { true }
    func startStream() throws { onStart() }
    func stopStream() throws { onStop() }
}

final class ExtensionSinkSource: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    private let streamFormats: [CMIOExtensionStreamFormat]
    private unowned let hub: CameraHub
    private var client: CMIOExtensionClient?

    init(localizedName: String, streamID: UUID, formats: [CMIOExtensionStreamFormat], hub: CameraHub) {
        self.streamFormats = formats
        self.hub = hub
        super.init()
        stream = CMIOExtensionStream(localizedName: localizedName, streamID: streamID, direction: .sink,
                                     clockType: .hostTime, source: self)
    }

    /// The host sends buffers in the size of the chosen ratio (presets or a custom size);
    /// each buffer carries its own size, so sizes not listed here work as well.
    var formats: [CMIOExtensionStreamFormat] { streamFormats }

    var availableProperties: Set<CMIOExtensionProperty> {
        [.streamActiveFormatIndex, .streamFrameDuration, .streamSinkBufferQueueSize,
         .streamSinkBuffersRequiredForStartup, .streamSinkBufferUnderrunCount, .streamSinkEndOfData]
    }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let p = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { p.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { p.frameDuration = CMTime(value: 1, timescale: LumixCamShared.frameRate) }
        // Room for one frame per camera in use (the host may send several sizes per tick).
        if properties.contains(.streamSinkBufferQueueSize) { p.sinkBufferQueueSize = 4 }
        if properties.contains(.streamSinkBuffersRequiredForStartup) { p.sinkBuffersRequiredForStartup = 1 }
        return p
    }

    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {}

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        self.client = client
        return true
    }

    func startStream() throws {
        guard let client else { throw NSError(domain: "LumixCam", code: 1) }
        hub.startSink(client: client)
    }

    func stopStream() throws { hub.stopSink() }
}

// MARK: - Provider

final class ExtensionProviderSource: NSObject, CMIOExtensionProviderSource {
    private(set) var provider: CMIOExtensionProvider!
    private var hub: CameraHub!

    init(clientQueue: DispatchQueue?) {
        super.init()
        provider = CMIOExtensionProvider(source: self, clientQueue: clientQueue)
        hub = CameraHub(provider: provider)
    }

    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) { hub.clientDisconnected(client) }

    var availableProperties: Set<CMIOExtensionProperty> { [.providerManufacturer] }

    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let p = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerManufacturer) { p.manufacturer = "LumixCam" }
        return p
    }

    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}
