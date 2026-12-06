import Foundation
@preconcurrency import ImageCaptureCore

/// Description of one live view frame for the camera report: sizes and the Panasonic header
/// in front of the JPEG. Holds no picture data (the camera image may show the user).
public struct LiveFrameSample: Equatable, Sendable {
    /// Bytes of header kept at most.
    public static let headerLimit = 64

    public let responseCode: UInt16
    public let totalBytes: Int
    /// Offset of the JPEG start marker (FF D8), nil when the frame has no JPEG.
    public let jpegOffset: Int?
    /// Length of the JPEG (start marker to end marker or end of data).
    public let jpegBytes: Int?
    /// Up to 64 bytes from the start of the data, never reaching into the JPEG.
    public let header: Data

    public init(data: Data, responseCode: UInt16) {
        let range = PanasonicCodec.jpegRange(data)
        self.responseCode = responseCode
        totalBytes = data.count
        jpegOffset = range?.lowerBound
        jpegBytes = range.map { $0.count }
        header = Data(data.prefix(min(Self.headerLimit, range?.lowerBound ?? Self.headerLimit)))
    }
}

extension PanasonicCodec {
    /// Range of the JPEG inside a live view frame (FF D8 … FF D9), nil without start marker.
    /// Not used per frame by the pump (see `extractJPEG`), only for diagnostics.
    public static func jpegRange(_ data: Data) -> Range<Int>? {
        let bytes = [UInt8](data)
        guard bytes.count > 4 else { return nil }
        guard let start = (0 ..< bytes.count - 1).first(where: { bytes[$0] == 0xFF && bytes[$0 + 1] == 0xD8 }) else { return nil }
        var end = bytes.count
        var i = bytes.count - 2
        while i > start {
            if bytes[i] == 0xFF && bytes[i + 1] == 0xD9 { end = i + 2; break }
            i -= 1
        }
        return start ..< end
    }
}

/// What the camera report does about live view frames.
public enum CameraReportLiveFrames: Sendable {
    /// Live view runs (the app's frame pump): describe frames it fetches anyway, send nothing extra.
    case fromRunningLiveView
    /// Live view is off and nothing is sent: start it briefly without changing the size, then stop.
    case temporaryLiveView
    /// Leave live view alone; the reason goes into the report.
    case skip(reason: String)
}

/// Facts about the environment the package cannot know itself.
public struct CameraReportContext: Sendable {
    public var appName: String
    public var appVersion: String
    /// Name ImageCaptureCore gives the camera (e.g. "DC-GH7").
    public var cameraName: String?
    public var liveFrames: CameraReportLiveFrames

    public init(appName: String, appVersion: String, cameraName: String?, liveFrames: CameraReportLiveFrames) {
        self.appName = appName
        self.appVersion = appVersion
        self.cameraName = cameraName
        self.liveFrames = liveFrames
    }
}

/// Diagnostic report that owners of other Lumix models can send in. Read-only: it sends no
/// command that changes the camera (no size change, no AF, no setting), contains no picture
/// data and no serial number.
public struct CameraReport: Sendable {
    public var createdAt: Date
    /// Model from DeviceInfo, else the ImageCaptureCore name.
    public var model: String?
    public var text: String

    /// Suggested file name, e.g. "Kamera-Bericht-DC-GH7-2026-12-06-1403.txt".
    public var suggestedFileName: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let model = (model ?? "Lumix").unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return "Kamera-Bericht-\(model.isEmpty ? "Lumix" : model)-\(f.string(from: createdAt)).txt"
    }
}

// MARK: - Collecting

extension LumixCamera {
    /// Number of live view frames described in the report.
    public static let reportFrameCount = 3

    /// Collects the camera report. Only read commands (GetDeviceInfo, GetLiveViewParameters,
    /// ListProperty, GetProperty, and live view frames as chosen in `context.liveFrames`).
    /// Stops sending once the connection is lost; the report then says so.
    public func makeReport(_ context: CameraReportContext) async -> CameraReport {
        let createdAt = Date()
        var lines: [String] = []
        var connectionLost = false
        func add(_ s: String = "") { lines.append(s) }

        /// Sends one read command; returns data (also on a non-OK answer) and the result text.
        func send(_ code: UInt16, _ params: [UInt32]) async -> (data: Data?, ok: Bool, result: String) {
            if connectionLost { return (nil, false, "übersprungen (Verbindung verloren)") }
            do {
                let (data, response) = try await transport.send(PTPCommand(code: code, params: params), outData: nil)
                return (data, response.isOK, "\(PTPResponseCode.describe(response.code)) (0x\(hex16(response.code)))")
            } catch {
                if LumixCameraError.isFatal(error) { connectionLost = true }
                return (nil, false, "Fehler: \(error)")
            }
        }

        add("\(context.appName) – Kamera-Bericht")
        add("Dieser Bericht enthält keine Bilddaten und keine Seriennummer.")
        add("Erstellt: \(ISO8601DateFormatter().string(from: createdAt))")
        add("App: \(context.appName) \(context.appVersion)")
        add("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        add("Kamera (ImageCaptureCore): \(context.cameraName ?? "–")")
        if let device = (transport as? ICCPTPTransport)?.device {
            add("USB Vendor/Product-ID: \(hex16(UInt16(truncatingIfNeeded: device.usbVendorID))):\(hex16(UInt16(truncatingIfNeeded: device.usbProductID)))")
        } else {
            add("USB Vendor/Product-ID: –")
        }

        // DeviceInfo
        add()
        add("== GetDeviceInfo (0x1001) ==")
        let infoAnswer = await send(PTPOp.getDeviceInfo, [])
        add("Ergebnis: \(infoAnswer.result)")
        var model = context.cameraName
        if let data = infoAnswer.data, infoAnswer.ok {
            let info = PTPDeviceInfo.parse(data)
            if let m = info.model, !m.isEmpty { model = m }
            lines += Self.describe(info, dataCount: data.count)
            let safe = PTPDeviceInfo.stripContainerHeader(data).prefix(info.safePrefixLength)
            add("Rohdaten ohne Seriennummer (\(safe.count) von \(data.count) Bytes):")
            lines += Self.hexDump(Data(safe))
        }

        // Live view parameters
        add()
        add("== GetLiveViewParameters (0x9414) ==")
        for (label, param) in [("alle Größen", PanasonicOp.liveviewParamsAll), ("aktuelle Größe", PanasonicOp.liveviewParamsCurrent)] {
            let answer = await send(PanasonicOp.getLiveViewParameters, [param])
            add("\(label) (Param 0x\(hex32(param))): \(answer.result), \(answer.data?.count ?? 0) Bytes")
            if let data = answer.data, !data.isEmpty {
                if param == PanasonicOp.liveviewParamsAll {
                    let sizes = PanasonicCodec.parseLiveViewSizes(data)
                    add("  gelesen: \(sizes.isEmpty ? "–" : sizes.map(\.description).joined(separator: ", "))")
                } else {
                    add("  gelesen: \(PanasonicCodec.parseCurrentLiveViewSize(data)?.description ?? "–")")
                }
                lines += Self.hexDump(data, indent: "  ")
            }
        }

        // Settings
        add()
        add("== Einstellungen: ListProperty (0x9108) und GetProperty (0x9402) ==")
        for setting in LumixSetting.allCases {
            add("\(setting.label) (\(setting.rawValue)), Code 0x\(hex32(setting.readCode)), Wertgröße \(setting.valueSize)")
            let list = await send(PanasonicOp.listProperty, [setting.readCode, 0, 0])
            add("  0x9108: \(list.result), \(list.data?.count ?? 0) Bytes")
            if let data = list.data, !data.isEmpty {
                if list.ok, let d = PanasonicCodec.parseListProperty(data, valueSize: setting.valueSize) {
                    add("    gelesen: aktuell \(setting.format(d.current)) [0x\(hex32(d.current))], \(d.allowed.count) erlaubte Werte")
                }
                lines += Self.hexDump(data, indent: "    ")
            }
            let get = await send(PanasonicOp.getProperty, [setting.readCode])
            add("  0x9402: \(get.result), \(get.data?.count ?? 0) Bytes")
            if let data = get.data, !data.isEmpty {
                if get.ok, let v = PanasonicCodec.parseGetProperty(data) {
                    add("    gelesen: \(setting.format(v)) [0x\(hex32(v))]")
                }
                lines += Self.hexDump(data, indent: "    ")
            }
        }

        // Live view frames
        add()
        add("== Live-Bilder (0x9706): nur Kopfdaten und Größen, keine Bilddaten ==")
        var samples: [LiveFrameSample] = []
        if connectionLost {
            add("Übersprungen: Verbindung verloren.")
        } else {
            switch context.liveFrames {
            case .skip(let reason):
                add("Übersprungen: \(reason)")
            case .fromRunningLiveView:
                add("Quelle: laufendes Live View der App (keine zusätzlichen Befehle).")
                samples = await sampleRunningLiveView(count: Self.reportFrameCount)
                if samples.count < Self.reportFrameCount {
                    add("Nur \(samples.count) von \(Self.reportFrameCount) Bildern in 3 s erhalten.")
                }
            case .temporaryLiveView:
                add("Quelle: Live View kurz gestartet (0x9412, ohne Größenwechsel) und wieder gestoppt.")
                if let result = await sampleTemporaryLiveView(count: Self.reportFrameCount) {
                    samples = result.samples
                    if let error = result.error {
                        add("Fehler: \(error)")
                        if LumixCameraError.isFatal(error) { connectionLost = true }
                    }
                } else {
                    add("Übersprungen: Live View läuft bereits.")
                }
            }
        }
        for (i, s) in samples.enumerated() {
            let jpeg = s.jpegOffset.map { "JPEG ab Byte \($0), \(s.jpegBytes ?? 0) Bytes" } ?? "kein JPEG gefunden"
            add("Bild \(i + 1): \(PTPResponseCode.describe(s.responseCode)) (0x\(hex16(s.responseCode))), \(s.totalBytes) Bytes, \(jpeg)")
            add("  Kopfdaten (\(s.header.count) Bytes):")
            lines += Self.hexDump(s.header, indent: "    ")
        }

        if connectionLost {
            add()
            add("Hinweis: Die Verbindung zur Kamera ging während des Berichts verloren; weitere Befehle wurden nicht gesendet.")
        }
        add()
        add("Ende des Berichts.")
        return CameraReport(createdAt: createdAt, model: model, text: lines.joined(separator: "\n") + "\n")
    }

    static func describe(_ info: PTPDeviceInfo, dataCount: Int) -> [String] {
        func codes(_ list: [UInt16]?) -> String {
            guard let list else { return "–" }
            return "(\(list.count)) " + list.map { "0x" + hex16($0) }.joined(separator: " ")
        }
        var out: [String] = []
        out.append("Hersteller: \(info.manufacturer ?? "–")")
        out.append("Modell: \(info.model ?? "–")")
        out.append("Geräte-/Firmwareversion: \(info.deviceVersion ?? "–")")
        out.append("PTP-Standardversion: \(info.standardVersion.map { "\($0)" } ?? "–")")
        out.append("Vendor-Extension: \(info.vendorExtensionID.map { "0x" + hex32($0) } ?? "–"), Version \(info.vendorExtensionVersion.map { "\($0)" } ?? "–"), „\(info.vendorExtensionDesc ?? "")“")
        out.append("Funktionsmodus: \(info.functionalMode.map { "0x" + hex16($0) } ?? "–")")
        out.append("Operationen: \(codes(info.operations))")
        out.append("Events: \(codes(info.events))")
        out.append("Device-Properties: \(codes(info.deviceProperties))")
        out.append("Aufnahmeformate: \(codes(info.captureFormats))")
        out.append("Bildformate: \(codes(info.imageFormats))")
        out.append("Seriennummer: \(info.hasSerialNumber ? "vorhanden, nicht im Bericht" : "–")")
        if let failure = info.failure { out.append("Parser: \(failure)") }
        return out
    }

    /// Hex dump, 32 bytes per line with offset.
    static func hexDump(_ data: Data, indent: String = "  ") -> [String] {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return ["\(indent)(leer)"] }
        return stride(from: 0, to: bytes.count, by: 32).map { start in
            let chunk = bytes[start ..< min(start + 32, bytes.count)]
            return indent + String(format: "%04x: ", start) + chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
        }
    }
}

private func hex16(_ v: UInt16) -> String { String(format: "%04X", v) }
private func hex32(_ v: UInt32) -> String { String(format: "%08X", v) }
