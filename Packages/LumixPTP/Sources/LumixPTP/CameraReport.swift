import Foundation
@preconcurrency import ImageCaptureCore

/// Description of one live view frame for the camera report: sizes and the Panasonic header
/// in front of the JPEG. Holds no picture data (the camera image may show the user).
public struct LiveFrameSample: Equatable, Sendable {
    /// Bytes of header kept at most.
    public static let headerLimit = 1024

    public let responseCode: UInt16
    public let totalBytes: Int
    /// Offset of the JPEG start marker (FF D8), nil when the frame has no JPEG.
    public let jpegOffset: Int?
    /// Length of the JPEG (start marker to end marker or end of data).
    public let jpegBytes: Int?
    /// All bytes before the JPEG start (at most `headerLimit`), never reaching into the JPEG.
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

/// One entry of the tag sequence in a live view header.
public struct HeaderTag: Equatable, Sendable {
    public let offset: Int
    public let tag: UInt32
    /// Declared length field as the camera sends it.
    public let length: UInt32
    /// 4 bytes between length and value (on a DC-GH7: 01 00 01 00), nil in the plain layout.
    public let attributes: Data?
    public let value: Data

    /// First 4 value bytes as little-endian number, if there are at least 4.
    public var number: UInt32? { ByteReader(value).u32(at: 0) }
}

/// How a header entry is laid out after tag and length.
public enum HeaderTagLayout: String, Sendable, CaseIterable {
    /// [tag][length][4 attribute bytes][value of `length` bytes] (seen on a DC-GH7).
    case attributesThenValue
    /// [tag][length][4 attribute bytes + value, together `length` bytes].
    case attributesInsideLength
    /// [tag][length][value].
    case plain
}

extension LiveFrameSample {
    public static let tagJPEGOffset: UInt32 = 0x1700_0001
    public static let tagJPEGLength: UInt32 = 0x1700_0002

    /// Tries to read the header as a tag sequence: [tag u32][length u32] and then, depending on
    /// the layout, 4 attribute bytes and the value. Tries every layout at starts 0, 4 and 8 and
    /// keeps the reading with the most entries (ties: the one that reaches furthest). Every tag
    /// must share the first tag's top byte and every length must fit; at the first implausible
    /// entry the sequence ends. Nil when fewer than 2 entries fit. Report info only.
    public static func parseTags(_ header: Data) -> (tags: [HeaderTag], end: Int, layout: HeaderTagLayout)? {
        let r = ByteReader(header)
        var best: (tags: [HeaderTag], end: Int, layout: HeaderTagLayout)?
        for layout in HeaderTagLayout.allCases {
            for start in [0, 4, 8] {
                var tags: [HeaderTag] = []
                var off = start
                var family: UInt32?
                while let tag = r.u32(at: off), let length = r.u32(at: off + 4) {
                    let top = tag >> 24
                    guard top != 0, family == nil || family == top, length <= UInt32(header.count) else { break }
                    let len = Int(length)
                    let attrStart = off + 8
                    let valueStart: Int, valueCount: Int, hasAttributes: Bool
                    switch layout {
                    case .attributesThenValue: valueStart = attrStart + 4; valueCount = len; hasAttributes = true
                    case .attributesInsideLength:
                        guard len >= 4 else { valueStart = -1; valueCount = 0; hasAttributes = true; break }
                        valueStart = attrStart + 4; valueCount = len - 4; hasAttributes = true
                    case .plain: valueStart = attrStart; valueCount = len; hasAttributes = false
                    }
                    guard valueStart >= 0, valueStart + valueCount <= header.count else { break }
                    family = top
                    tags.append(HeaderTag(offset: off, tag: tag, length: length,
                                          attributes: hasAttributes ? Data(r.data[attrStart ..< attrStart + 4]) : nil,
                                          value: Data(r.data[valueStart ..< valueStart + valueCount])))
                    off = valueStart + valueCount
                }
                guard tags.count >= 2 else { continue }
                if best == nil || tags.count > best!.tags.count || (tags.count == best!.tags.count && off > best!.end) {
                    best = (tags, off, layout)
                }
            }
        }
        return best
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
        /// Every command actually tried, for the summary at the top.
        var checks: [(label: String, ok: Bool, result: String)] = []
        func add(_ s: String = "") { lines.append(s) }

        /// Sends one read command; returns data (also on a non-OK answer) and the result text.
        func send(_ code: UInt16, _ params: [UInt32], label: String) async -> (data: Data?, ok: Bool, result: String) {
            let answer: (data: Data?, ok: Bool, result: String)
            if connectionLost {
                answer = (nil, false, "übersprungen (Verbindung verloren)")
            } else {
                do {
                    let (data, response) = try await transport.send(PTPCommand(code: code, params: params), outData: nil)
                    answer = (data, response.isOK, "\(PTPResponseCode.describe(response.code)) (0x\(hex16(response.code)))")
                } catch {
                    if LumixCameraError.isFatal(error) { connectionLost = true }
                    answer = (nil, false, "Fehler: \(error)")
                }
            }
            checks.append(("0x\(hex16(code)) \(label)", answer.ok, answer.ok ? "OK" : answer.result))
            return answer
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
        let summaryIndex = lines.count

        // DeviceInfo
        add()
        add("== GetDeviceInfo (0x1001) ==")
        let infoAnswer = await send(PTPOp.getDeviceInfo, [], label: "GetDeviceInfo")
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
            let answer = await send(PanasonicOp.getLiveViewParameters, [param],
                                    label: param == PanasonicOp.liveviewParamsAll ? "Live-View-Größen" : "Live-View-Größe aktuell")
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
            let list = await send(PanasonicOp.listProperty, [setting.readCode, 0, 0], label: "\(setting.label) (Liste)")
            add("  0x9108: \(list.result), \(list.data?.count ?? 0) Bytes")
            if let data = list.data, !data.isEmpty {
                if list.ok, let d = PanasonicCodec.parseListProperty(data, valueSize: setting.valueSize) {
                    add("    gelesen: aktuell \(setting.format(d.current)) [0x\(hex32(d.current))], \(d.allowed.count) erlaubte Werte")
                }
                lines += Self.hexDump(data, indent: "    ")
            }
            let get = await send(PanasonicOp.getProperty, [setting.readCode], label: "\(setting.label) (Wert)")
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
        if case .skip = context.liveFrames {} else if !connectionLost || !samples.isEmpty {
            let good = samples.filter { $0.responseCode == PTPResponseCode.ok && $0.jpegOffset != nil }.count
            let n = Self.reportFrameCount
            checks.append(("0x\(hex16(PanasonicOp.liveviewImage)) Live-Bild", good == n,
                           good == n ? "OK, \(good)/\(n)" : "\(good)/\(n) mit JPEG"))
        }
        for (i, s) in samples.enumerated() {
            let jpeg = s.jpegOffset.map { "JPEG ab Byte \($0), \(s.jpegBytes ?? 0) Bytes" } ?? "kein JPEG gefunden"
            add("Bild \(i + 1): \(PTPResponseCode.describe(s.responseCode)) (0x\(hex16(s.responseCode))), \(s.totalBytes) Bytes, \(jpeg)")
            let cut = s.jpegOffset.map { $0 > s.header.count } ?? (s.totalBytes > s.header.count)
            add("  Kopfdaten (\(s.header.count) Bytes\(cut ? ", gekürzt auf \(LiveFrameSample.headerLimit)" : "")):")
            lines += Self.hexDump(s.header, indent: "    ")
            if let parsed = LiveFrameSample.parseTags(s.header) {
                add("  Als Tag/Länge gelesen (\(parsed.tags.count) Einträge, Bytes \(parsed.tags.first?.offset ?? 0)–\(parsed.end), Aufbau \(parsed.layout.rawValue)):")
                for t in parsed.tags {
                    let preview = t.value.prefix(32).map { String(format: "%02x", $0) }.joined(separator: " ")
                    let attrs = t.attributes.map { " Attr " + $0.map { String(format: "%02x", $0) }.joined(separator: " ") + "," } ?? ""
                    let number = t.value.count == 4 ? t.number.map { " = \($0)" } ?? "" : ""
                    add("    @\(t.offset) Tag 0x\(hex32(t.tag)), Länge 0x\(String(format: "%X", t.length)),\(attrs) Wert \(t.value.count) Bytes\(number): \(preview)\(t.value.count > 32 ? " …" : "")")
                }
                let camOffset = parsed.tags.first { $0.tag == LiveFrameSample.tagJPEGOffset }?.number
                let camLength = parsed.tags.first { $0.tag == LiveFrameSample.tagJPEGLength }?.number
                if camOffset != nil || camLength != nil {
                    let ours = s.jpegOffset.map { "ab Byte \($0), Länge \(s.jpegBytes ?? 0)" } ?? "kein JPEG"
                    add("  Kamera meldet JPEG ab Byte \(camOffset.map(String.init) ?? "–"), Länge \(camLength.map(String.init) ?? "–"); gefunden (FFD8…FFD9): \(ours)")
                }
            } else {
                add("  Keine plausible Tag/Länge-Folge erkannt (nur Hex).")
            }
        }

        if connectionLost {
            add()
            add("Hinweis: Die Verbindung zur Kamera ging während des Berichts verloren; weitere Befehle wurden nicht gesendet.")
        }
        add()
        add("Ende des Berichts.")

        // Summary at the top: failures first.
        var summary: [String] = ["", "== Unterstützung (getestet) =="]
        summary.append("Panasonic meldet Herstellerbefehle nicht in GetDeviceInfo; maßgeblich sind die Testergebnisse unten.")
        let failed = checks.filter { !$0.ok }, passed = checks.filter(\.ok)
        if failed.isEmpty {
            summary.append("Alle \(checks.count) Aufrufe OK.")
        } else {
            summary.append("Nicht unterstützt oder fehlgeschlagen (\(failed.count)):")
            summary += failed.map { "  ✗ \($0.label): \($0.result)" }
            summary.append("OK (\(passed.count)):")
        }
        summary += passed.map { "  ✓ \($0.label): \($0.result)" }
        if case .skip(let reason) = context.liveFrames { summary.append("  – 0x\(hex16(PanasonicOp.liveviewImage)) Live-Bild: übersprungen (\(reason))") }
        lines.insert(contentsOf: summary, at: summaryIndex)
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
