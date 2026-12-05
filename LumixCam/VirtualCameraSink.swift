import CoreMediaIO
import CoreVideo
import Foundation

/// Feeds frames into the sink stream of the LumixCam camera extension via the CoreMediaIO C API.
/// `connect` runs on `controlQueue` (CoreMediaIO lookups can block for a long time, so never
/// on the main thread), `send` on the frame pump: all state is guarded by a lock. If the
/// extension's queue stays full for over a second (extension restarted or reinstalled), the
/// sink disconnects so the next periodic `connect` reconnects it.
final class VirtualCameraSink: @unchecked Sendable {
    /// Serial queue for everything that starts or stops the stream, so a delayed stop can
    /// never overtake a later start.
    let controlQueue = DispatchQueue(label: "lumixcam.sink.control", qos: .utility)
    private let lock = NSLock()
    private var deviceID: CMIODeviceID = 0
    private var streamID: CMIOStreamID = 0
    private var queue: CMSimpleQueue?
    /// One format description per frame size (several sizes are sent while an app still
    /// streams a camera with an older setting).
    private var formatDescriptions: [LumixCamShared.OutputFormat: CMFormatDescription] = [:]
    private var fullSince: Date?
    private var sourceStreamID: CMIOStreamID?
    /// Last format sent to the extension and to which device; only touched on `controlQueue`.
    private var sentWanted: (device: CMIODeviceID, format: LumixCamShared.OutputFormat)?
    /// Last A/B settings sent to the extension and to which device; only touched on `controlQueue`.
    private var sentSlots: (device: CMIODeviceID, value: String)?
    /// A/B settings chosen in the app (guarded by `lock`).
    private var customSlots: [LumixCamShared.SlotConfig] = []
    /// Why the last connect attempt failed (for the log); only touched on `controlQueue`.
    private(set) var lastFailure: String?

    var isConnected: Bool { lock.withLock { queue != nil } }

    /// Finds the extension's device and starts its sink stream. Returns false if the
    /// extension is not installed/active yet.
    @discardableResult
    func connect() -> Bool {
        if isConnected { return true }
        guard let device = Self.findDevice() else { lastFailure = "Gerät nicht gefunden"; return false }
        let streams = Self.objectIDs(of: device, selector: CMIOObjectPropertySelector(kCMIODevicePropertyStreams))
        guard let sink = Self.sinkStream(in: streams) else { lastFailure = "Sink-Stream fehlt (\(streams.count) Streams)"; return false }

        var unmanagedQueue: Unmanaged<CMSimpleQueue>?
        let altered: CMIODeviceStreamQueueAlteredProc = { _, _, _ in }
        let queueStatus = CMIOStreamCopyBufferQueue(sink, altered, nil, &unmanagedQueue)
        guard queueStatus == noErr, let q = unmanagedQueue?.takeRetainedValue() else {
            lastFailure = "Puffer nicht verfügbar (\(queueStatus))"; return false
        }
        let startStatus = CMIODeviceStartStream(device, sink)
        guard startStatus == noErr else { lastFailure = "Stream-Start fehlgeschlagen (\(startStatus))"; return false }
        lastFailure = nil
        sentWanted = nil
        sentSlots = nil

        let source = streams.first { $0 != sink }
        lock.withLock {
            deviceID = device
            streamID = sink
            sourceStreamID = source
            queue = q
            fullSince = nil
        }
        return true
    }

    /// True when the connected input device is gone: the extension was updated, restarted or
    /// replaced (e.g. approved after the app started). Its device and sink stream then no longer
    /// exist under the IDs we hold, frames go nowhere and the control properties never arrive.
    /// Not detectable through `send` alone (the queue may keep draining, or no frames flow while
    /// the Lumix is not connected). Call on `controlQueue`.
    func connectionIsStale() -> Bool {
        guard let (device, stream) = lock.withLock({ queue != nil ? (deviceID, streamID) : nil }) else { return false }
        guard let current = Self.findDevice(), current == device else { return true }
        var alive = UInt32(1)
        var addr = Self.address(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsAlive))
        var used: UInt32 = 0
        if CMIOObjectHasProperty(device, &addr),
           CMIOObjectGetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &alive) == noErr,
           alive == 0 { return true }
        return !Self.objectIDs(of: device, selector: CMIOObjectPropertySelector(kCMIODevicePropertyStreams)).contains(stream)
    }

    /// Drops a stale connection (see `connectionIsStale`) without touching the vanished device.
    func dropStaleConnection() {
        lock.withLock {
            queue = nil
            formatDescriptions = [:]
            fullSince = nil
        }
        sentWanted = nil
        sentSlots = nil
    }

    func disconnect() {
        let ids: (CMIODeviceID, CMIOStreamID)? = lock.withLock {
            guard queue != nil else { return nil }
            queue = nil
            formatDescriptions = [:]
            return (deviceID, streamID)
        }
        if let (device, stream) = ids { CMIODeviceStopStream(device, stream) }
    }

    /// Enqueues one frame. Drops it if the extension's queue is full.
    func send(_ pixelBuffer: CVPixelBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let queue else { return }
        if CMSimpleQueueGetCount(queue) >= CMSimpleQueueGetCapacity(queue) {
            let since = fullSince ?? Date()
            fullSince = since
            if Date().timeIntervalSince(since) > 1 {
                // Nobody consumes the frames any more: drop the queue, the main thread reconnects.
                self.queue = nil
                self.formatDescriptions = [:]
                let (device, stream) = (deviceID, streamID)
                controlQueue.async { CMIODeviceStopStream(device, stream) }
            }
            return
        }
        fullSince = nil
        let size = LumixCamShared.OutputFormat(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        if formatDescriptions[size] == nil {
            if formatDescriptions.count > 8 { formatDescriptions = [:] }
            var fd: CMFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
                                                         formatDescriptionOut: &fd)
            formatDescriptions[size] = fd
        }
        guard let formatDescription = formatDescriptions[size] else { return }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
                                                        dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                                                        formatDescription: formatDescription, sampleTiming: &timing,
                                                        sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sampleBuffer else { return }
        CMSimpleQueueEnqueue(queue, element: Unmanaged.passRetained(sampleBuffer).toOpaque())
    }

    /// Format the video app (Zoom, Discord, FaceTime, …) chose on the virtual camera's output
    /// stream (its pixel size). Nil when not connected or not readable.
    func clientFormat() -> LumixCamShared.OutputFormat? {
        guard let source = lock.withLock({ queue != nil ? sourceStreamID : nil }) else { return nil }
        var addr = Self.address(CMIOObjectPropertySelector(kCMIOStreamPropertyFormatDescription))
        var value: Unmanaged<CMFormatDescription>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<Unmanaged<CMFormatDescription>?>.size)
        guard CMIOObjectGetPropertyData(source, &addr, 0, nil, size, &used, &value) == noErr,
              let fd = value?.takeRetainedValue() else { return nil }
        let dims = CMVideoFormatDescriptionGetDimensions(fd)
        return LumixCamShared.OutputFormat(width: Int(dims.width), height: Int(dims.height))
    }

    // MARK: - Control channel (custom properties of the extension's input device)

    /// Tells the extension which format is chosen in the app. Call on `controlQueue`.
    @discardableResult
    func setWantedFormat(_ format: LumixCamShared.OutputFormat) -> Bool {
        guard let device = lock.withLock({ queue != nil ? deviceID : nil }) else { return false }
        // Only on change or after a (re)connect: the extension may have restarted.
        if let sent = sentWanted, sent.device == device, sent.format == format { return true }
        sentWanted = nil
        var addr = Self.address(LumixCamShared.wantedFormatSelector)
        var value = LumixCamShared.encode([format]) as CFString
        let size = UInt32(MemoryLayout<CFString>.size)
        guard CMIOObjectSetPropertyData(device, &addr, 0, nil, size, &value) == noErr else { return false }
        sentWanted = (device, format)
        return true
    }

    /// Tells the extension the settings of the custom cameras A and B (also when not chosen),
    /// so both exist with their current name. Call on `controlQueue`, before `setWantedFormat`.
    /// Sent again after a (re)connect, so `pushCustomSlots` without arguments resends them.
    @discardableResult
    func pushCustomSlots(_ slots: [LumixCamShared.SlotConfig]? = nil) -> Bool {
        let (device, current): (CMIODeviceID?, [LumixCamShared.SlotConfig]) = lock.withLock {
            if let slots { customSlots = slots }
            return (queue != nil ? deviceID : nil, customSlots)
        }
        guard let device else { return false }
        let text = LumixCamShared.encode(current)
        if let sent = sentSlots, sent.device == device, sent.value == text { return true }
        sentSlots = nil
        var addr = Self.address(LumixCamShared.customSlotsSelector)
        guard CMIOObjectHasProperty(device, &addr) else { return false } // older extension
        var value = text as CFString
        let size = UInt32(MemoryLayout<CFString>.size)
        guard CMIOObjectSetPropertyData(device, &addr, 0, nil, size, &value) == noErr else { return false }
        sentSlots = (device, text)
        return true
    }

    /// False when the connected extension lacks the control channel (an older extension
    /// version is still active). Call on `controlQueue`.
    func hasControlChannel() -> Bool {
        guard let device = lock.withLock({ queue != nil ? deviceID : nil }) else { return true }
        // The A/B property came last (version 1.2); an extension with it has the others too.
        var addr = Self.address(LumixCamShared.customSlotsSelector)
        return CMIOObjectHasProperty(device, &addr)
    }

    /// Sizes of the cameras apps currently stream from; nil when not readable. Call on `controlQueue`.
    func streamingFormats() -> [LumixCamShared.OutputFormat]? {
        guard let device = lock.withLock({ queue != nil ? deviceID : nil }) else { return nil }
        guard let text = Self.string(of: device, selector: LumixCamShared.streamingFormatsSelector) else { return nil }
        return LumixCamShared.decode(text)
    }

    /// Names under which the system currently publishes the custom cameras A/B (what video apps
    /// see; a camera an app streams keeps its old name until closed). Read from CoreMediaIO by
    /// device UID, independent of the sink connection.
    static func publishedSlotNames() -> [LumixCamShared.CustomSlot: String] {
        let devices = objectIDs(of: CMIOObjectID(kCMIOObjectSystemObject),
                                selector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var names: [LumixCamShared.CustomSlot: String] = [:]
        for id in devices {
            guard let uid = string(of: id, selector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID)),
                  let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.ids.0.uuidString == uid }),
                  let name = string(of: id, selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName)) else { continue }
            names[slot] = name
        }
        return names
    }

    // MARK: - CoreMediaIO lookup

    private static func address(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector,
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func objectIDs(of object: CMIOObjectID, selector: CMIOObjectPropertySelector) -> [CMIOObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(object, &addr, 0, nil, size, &used, &ids) == noErr else { return [] }
        return ids
    }

    private static func string(of object: CMIOObjectID, selector: CMIOObjectPropertySelector) -> String? {
        var addr = address(selector)
        var value: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard CMIOObjectGetPropertyData(object, &addr, 0, nil, size, &used, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// The extension's sink stream: found by its name ("… Sink"), falling back to the second
    /// stream (order of addStream in the extension: source, sink).
    private static func sinkStream(in streams: [CMIOStreamID]) -> CMIOStreamID? {
        let suffix = " Sink"
        if let named = streams.first(where: {
            string(of: $0, selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName))?.hasSuffix(suffix) == true
        }) { return named }
        return streams.count >= 2 ? streams[1] : nil
    }

    static func findDevice() -> CMIODeviceID? {
        let devices = objectIDs(of: CMIOObjectID(kCMIOObjectSystemObject),
                                selector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        let uid = LumixCamShared.deviceUUID.uuidString
        return devices.first { id in
            if string(of: id, selector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID)) == uid { return true }
            let name = string(of: id, selector: CMIOObjectPropertySelector(kCMIOObjectPropertyName))
            return name == LumixCamShared.inputDeviceName || name == LumixCamShared.legacyInputDeviceName
        }
    }
}
