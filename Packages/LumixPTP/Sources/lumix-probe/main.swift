// lumix-probe: checks that a Lumix camera in "PC(Tether)" mode delivers live view over USB.
// Usage: lumix-probe [output-dir] [frame-count]
import AppKit
import Foundation
import LumixPTP

let args = CommandLine.arguments
let outDir = URL(fileURLWithPath: args.count > 1 ? args[1] : FileManager.default.temporaryDirectory.appendingPathComponent("lumix-probe").path)
let frameCount = args.count > 2 ? Int(args[2]) ?? 30 : 30

func log(_ s: String) { print(s); fflush(stdout) }

@MainActor
func probe(_ camera: LumixCamera, name: String) async {
    do {
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        log("Verbunden mit \(name).")

        for setting in LumixSetting.allCases {
            do {
                let d = try await camera.descriptor(for: setting)
                log("  \(setting.label): \(setting.format(d.current)) (\(d.allowed.count) Werte)")
            } catch {
                log("  \(setting.label): nicht lesbar (\(error))")
            }
        }

        if let sizes = try? await camera.liveViewSizes(), !sizes.isEmpty {
            log("Live-View-Größen: \(sizes.map(\.description).joined(separator: ", "))")
        } else {
            log("Live-View-Größen: nicht abfragbar")
        }

        // LUMIX_SIZE=640x480: gewünschte Live-View-Größe (wie die Auswahl in der App).
        if let spec = ProcessInfo.processInfo.environment["LUMIX_SIZE"],
           let sizes = try? await camera.liveViewSizes(),
           let wanted = sizes.first(where: { "\($0.width)x\($0.height)" == spec }) {
            await camera.setPreferredLiveViewSize(wanted)
            log("Gewünschte Größe: \(wanted)")
        }
        try await camera.startLiveView()
        log("Live View gestartet, hole \(frameCount) Frames …")
        let start = Date()
        var bytes = 0
        var dims = ""
        for i in 0 ..< frameCount {
            let jpeg = try await camera.liveViewFrame()
            bytes += jpeg.count
            if i == 0, let rep = NSBitmapImageRep(data: jpeg) { dims = "\(rep.pixelsWide)×\(rep.pixelsHigh)" }
            try jpeg.write(to: outDir.appendingPathComponent(String(format: "frame-%03d.jpg", i)))
        }
        let secs = Date().timeIntervalSince(start)
        try? await camera.stopLiveView()
        log(String(format: "OK: %d Frames, %@, %.1f fps, Ø %d KB/Frame", frameCount, dims, Double(frameCount) / secs, bytes / frameCount / 1024))
        log("Frames gespeichert in \(outDir.path)")
        exit(0)
    } catch {
        log("FEHLER: \(error)")
        // Diagnose: rohe Antwort auf LiveviewImage ausgeben.
        for attempt in 0 ..< 5 {
            if let (data, resp) = try? await camera.transport.send(PTPCommand(code: PanasonicOp.liveviewImage), outData: nil) {
                let head = data.prefix(96).map { String(format: "%02x", $0) }.joined(separator: " ")
                log("Roh #\(attempt): Antwort \(PTPResponseCode.describe(resp.code)), \(data.count) Bytes: \(head)")
                try? data.write(to: outDir.appendingPathComponent("raw-\(attempt).bin"))
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        try? await camera.stopLiveView()
        exit(1)
    }
}

/// Diagnose-Modus (LUMIX_EXPERIMENT=1): probiert Varianten, um JPEG-Frames zu bekommen.
@MainActor
func experiment(_ camera: LumixCamera) async {
    func dump(_ label: String, _ code: UInt16, _ params: [UInt32] = []) async {
        do {
            let (data, resp) = try await camera.transport.send(PTPCommand(code: code, params: params), outData: nil)
            let jpeg = PanasonicCodec.extractJPEG(data) != nil
            log("\(label): \(PTPResponseCode.describe(resp.code)), \(data.count) B, JPEG=\(jpeg), \(data.prefix(24).map { String(format: "%02x", $0) }.joined(separator: " "))")
        } catch { log("\(label): \(error)") }
    }
    let sizes = (try? await camera.liveViewSizes()) ?? []
    if let cur = try? await camera.transport.send(PTPCommand(code: PanasonicOp.getLiveViewParameters, params: [PanasonicOp.liveviewParamsCurrent]), outData: nil) {
        log("Aktuelle LV-Parameter: \(cur.data.map { String(format: "%02x", $0) }.joined(separator: " "))")
    }
    do { try await camera.startLiveView() } catch { log("start: \(error)") }
    await dump("9706 nach Start", PanasonicOp.liveviewImage)
    if let big = sizes.last {
        do { try await camera.setLiveViewSize(big); log("Größe gesetzt: \(big)") } catch { log("Größe setzen: \(error)") }
        try? await Task.sleep(nanoseconds: 300_000_000)
        await dump("9706 nach Größe", PanasonicOp.liveviewImage)
    }
    await dump("9707", 0x9707)
    await dump("9705", 0x9705)
    await dump("9705 p=0x0d000010", 0x9705, [0x0D00_0010])
    for i in 0 ..< 5 {
        try? await Task.sleep(nanoseconds: 200_000_000)
        await dump("9706 #\(i)", PanasonicOp.liveviewImage)
    }
    try? await camera.stopLiveView()
    exit(0)
}

/// LUMIX_MOVCONFIG=1: liest die Video-Konfigurations-Properties (Bildfrequenz-Kandidaten) aus.
@MainActor
func movieConfig(_ camera: LumixCamera) async {
    let codes: [UInt32] = [0x0600_0010, 0x0600_0011, 0x0600_0012, 0x0600_0013, 0x0600_0014, 0x0200_0032, 0x0200_0081, 0x0200_0082]
    for code in codes {
        let hex = String(format: "0x%08X", code)
        if let v = try? await camera.value(of: code) { log("\(hex) Get: \(v) (\(String(format: "0x%X", v)))") }
        else { log("\(hex) Get: –") }
        if let (data, resp) = try? await camera.transport.send(PTPCommand(code: PanasonicOp.listProperty, params: [code, 0, 0]), outData: nil) {
            log("\(hex) List: \(PTPResponseCode.describe(resp.code)), \(data.count) B: \(data.prefix(64).map { String(format: "%02x", $0) }.joined(separator: " "))")
        }
    }
    exit(0)
}

/// LUMIX_WBTEST=1: setzt testweise Farbtemperatur 4000 K, liest zurück und stellt den Ausgangszustand wieder her.
@MainActor
func whiteBalanceTest(_ camera: LumixCamera) async {
    func show(_ label: String) async {
        let mode = try? await camera.descriptor(for: .whiteBalance)
        let kelvin = try? await camera.descriptor(for: .colorTemperature)
        log("\(label): Modus \(mode.map { LumixSetting.whiteBalance.format($0.current) } ?? "–") (\(mode?.allowed.count ?? 0) Werte: \(mode?.allowed.map { String(format: "0x%04X", $0) }.joined(separator: " ") ?? "")), Kelvin \(kelvin.map { "\($0.current)" } ?? "–") (\(kelvin?.allowed.count ?? 0) Werte\(kelvin.flatMap { $0.allowed.isEmpty ? nil : ", \($0.allowed.min()!)–\($0.allowed.max()!)" } ?? ""))")
    }
    await show("Vorher")
    let originalMode = (try? await camera.descriptor(for: .whiteBalance))?.current
    let originalKelvin = (try? await camera.descriptor(for: .colorTemperature))?.current
    do { try await camera.set(.whiteBalance, to: 0x8010); log("Modus Farbtemp. 1 gesetzt") } catch { log("Modus setzen: \(error)") }
    do { try await camera.set(.colorTemperature, to: 4000); log("4000 K gesetzt") } catch { log("Kelvin setzen: \(error)") }
    await show("Nachher")
    if let originalKelvin, originalKelvin > 0 { try? await camera.set(.colorTemperature, to: originalKelvin) }
    if let originalMode { try? await camera.set(.whiteBalance, to: originalMode) }
    await show("Wiederhergestellt")
    exit(0)
}

/// LUMIX_PROPS=1: rohe Antworten für Belichtungs- und Modus-Properties (Diagnose Filmmodus).
@MainActor
func propertyDump(_ camera: LumixCamera) async {
    let codes: [(String, UInt32)] = ProcessInfo.processInfo.environment["LUMIX_PROPS"] == "style"
        ? [("PhotoStyle", 0x0200_0010), ("PhotoStyle+1", 0x0200_0011), ("PhotoStyle+2", 0x0200_0012), ("PhotoStyle+3", 0x0200_0013)]
        : [
        ("ShutterSpeed", 0x0200_0030), ("ShutterSpeed_Param", 0x0200_0031), ("ShutterSpeed_RangeLimit", 0x0200_0032),
        ("Aperture", 0x0200_0040), ("Aperture_Param", 0x0200_0041),
        ("ISO", 0x0200_0020), ("ISO_Param", 0x0200_0021),
        ("CameraMode", 0x0200_0080), ("DriveMode", 0x0200_0081), ("ModePos", 0x0200_0082),
        ("CreativeMode", 0x0200_0083), ("MovConfig", 0x0600_0010), ("MovRecMode", 0x0600_0014),
        ]
    func hex(_ d: Data, _ n: Int = 96) -> String { d.prefix(n).map { String(format: "%02x", $0) }.joined(separator: " ") }
    for (name, code) in codes {
        let get = try? await camera.transport.send(PTPCommand(code: PanasonicOp.getProperty, params: [code]), outData: nil)
        let list = try? await camera.transport.send(PTPCommand(code: PanasonicOp.listProperty, params: [code, 0, 0]), outData: nil)
        log("\(name) \(String(format: "0x%08X", code))")
        log("  Get:  \(get.map { "\(PTPResponseCode.describe($0.response.code)) \($0.data.count) B: \(hex($0.data))" } ?? "–")")
        log("  List: \(list.map { "\(PTPResponseCode.describe($0.response.code)) \($0.data.count) B: \(hex($0.data, 160))" } ?? "–")")
    }
    exit(0)
}

/// LUMIX_SHUTTERTEST=1: setzt im Filmmodus testweise 1/100 und 1/48, liest zurück, stellt den Ausgangswert wieder her.
@MainActor
func shutterTest(_ camera: LumixCamera) async {
    let original = try? await camera.value(of: 0x0200_0031)
    log("Ausgangswert: \(original.map { LumixSetting.shutter.format($0) } ?? "–")")
    for raw: UInt32 in [100_000, 48_000, 125_000] {
        do {
            try await camera.set(.shutter, to: raw)
            let back = try await camera.value(of: 0x0200_0031)
            log("Gesetzt \(LumixSetting.shutter.format(raw)) → Kamera meldet \(LumixSetting.shutter.format(back))")
        } catch { log("Setzen \(LumixSetting.shutter.format(raw)): \(error)") }
    }
    if let original { try? await camera.set(.shutter, to: original) }
    log("Wiederhergestellt: \((try? await camera.value(of: 0x0200_0031)).map { LumixSetting.shutter.format($0) } ?? "–")")
    exit(0)
}

/// LUMIX_ANGLETEST=1: Verschlusswinkel (0x02000034, 1/100 Grad) lesen, 90° setzen, zurück auf den Ausgangswert.
@MainActor
func angleTest(_ camera: LumixCamera) async {
    let code: UInt32 = 0x0200_0034
    func hex(_ d: Data) -> String { d.prefix(200).map { String(format: "%02x", $0) }.joined(separator: " ") }
    if let (data, resp) = try? await camera.transport.send(PTPCommand(code: PanasonicOp.listProperty, params: [code, 0, 0]), outData: nil) {
        log("List: \(PTPResponseCode.describe(resp.code)) \(data.count) B: \(hex(data))")
        if let d = PanasonicCodec.parseListProperty(data, valueSize: 2) {
            log("Aktuell \(Double(d.current) / 100)°, erlaubt: \(d.allowed.map { String(format: "%g", Double($0) / 100) }.joined(separator: " "))")
        }
    }
    var original = try? await camera.value(of: code)
    if let forced = ProcessInfo.processInfo.environment["LUMIX_ANGLE_RESTORE"].flatMap(UInt32.init) { original = forced }
    log("Ausgangswert: \(original.map { "\(Double($0) / 100)°" } ?? "–")")
    let tests: [UInt32] = ProcessInfo.processInfo.environment["LUMIX_ANGLE_RESTORE"] == nil ? [9000, 17280] : []
    for value in tests {
        let payload = PanasonicCodec.encodeSetProperty(code: code, value: value, size: 2)
        let r = try? await camera.transport.send(PTPCommand(code: PanasonicOp.setProperty, params: [code]), outData: payload)
        try? await Task.sleep(nanoseconds: 800_000_000)
        let back = try? await camera.value(of: code)
        let shutter = try? await camera.value(of: 0x0200_0031)
        log("Setze \(Double(value) / 100)° → \(r.map { PTPResponseCode.describe($0.response.code) } ?? "–"), Kamera: \(back.map { "\(Double($0) / 100)°" } ?? "–"), Zeit \(shutter.map { LumixSetting.shutter.format($0) } ?? "–")")
    }
    if let original {
        let payload = PanasonicCodec.encodeSetProperty(code: code, value: original, size: 2)
        _ = try? await camera.transport.send(PTPCommand(code: PanasonicOp.setProperty, params: [code]), outData: payload)
    }
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    log("Wiederhergestellt: \((try? await camera.value(of: code)).map { "\(Double($0) / 100)°" } ?? "–")")
    exit(0)
}

/// LUMIX_STYLE=0x28: setzt den Bildstil (0x02000011) und liest ihn zurück.
@MainActor
func setStyle(_ camera: LumixCamera, _ value: UInt32) async {
    let code: UInt32 = 0x0200_0011
    let payload = PanasonicCodec.encodeSetProperty(code: code, value: value, size: 2)
    let r = try? await camera.transport.send(PTPCommand(code: PanasonicOp.setProperty, params: [code]), outData: payload)
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    let back = try? await camera.value(of: code)
    log("Bildstil \(String(format: "0x%02X", value)) → \(r.map { PTPResponseCode.describe($0.response.code) } ?? "–"), Kamera meldet \(back.map { String(format: "0x%02X", $0) } ?? "–")")
    exit(0)
}

/// LUMIX_SNAPSHOT=<datei>: liest alle Property-Gruppen der Kamera (GetProperty) und speichert
/// die Rohdaten. Zwei Schnappschüsse (vorher/nachher) mit LUMIX_DIFF=<vorher> vergleichen, um
/// herauszufinden, welche Property sich beim Umschalten an der Kamera ändert.
@MainActor
func snapshot(_ camera: LumixCamera, to path: String, diffWith previous: String?) async {
    var result: [String: String] = [:]
    let groups: [UInt32] = Array(stride(from: 0x0200_0000, through: 0x0200_03F0, by: 0x10))
        + Array(stride(from: 0x0300_0000, through: 0x0301_00F0, by: 0x10))
        + Array(stride(from: 0x0600_0000, through: 0x0600_00F0, by: 0x10))
        + Array(stride(from: 0x0800_0000, through: 0x0800_03F0, by: 0x10))
        + Array(stride(from: 0x0D00_0000, through: 0x0D80_00F0, by: 0x10)).filter { $0 < 0x0D00_0100 || $0 >= 0x0D80_0000 }
        + Array(stride(from: 0x1200_0000, through: 0x1201_00F0, by: 0x10))
        + Array(stride(from: 0x1600_0000, through: 0x1600_00F0, by: 0x10))
    for code in groups {
        guard let (data, resp) = try? await camera.transport.send(PTPCommand(code: PanasonicOp.getProperty, params: [code]), outData: nil),
              resp.isOK, !data.isEmpty else { continue }
        // Split the answer into its sub-properties: [code u32][size u32][value].
        let r = ByteReader(data)
        var off = 0
        while off + 8 <= data.count, let sub = r.u32(at: off), let size = r.u32(at: off + 4) {
            let end = min(data.count, off + 8 + Int(size))
            result[String(format: "0x%08X", sub)] = data[off + 8 ..< end].map { String(format: "%02x", $0) }.joined()
            off = end
        }
    }
    let json = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted])
    try? json?.write(to: URL(fileURLWithPath: path))
    log("\(result.count) Properties gespeichert in \(path)")
    if let previous, let old = (try? Data(contentsOf: URL(fileURLWithPath: previous)))
        .flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: String] }) {
        for key in Set(old.keys).union(result.keys).sorted() where old[key] != result[key] {
            log("Geändert \(key): \(old[key] ?? "–") → \(result[key] ?? "–")")
        }
    }
    exit(0)
}

/// LUMIX_SIZECHANGE=1: wechselt bei laufendem Live View die Größe (wie die App) und prüft die Frames.
@MainActor
func sizeChangeTest(_ camera: LumixCamera) async {
    do {
        let sizes = try await camera.liveViewSizes()
        try await camera.startLiveView()
        for size in sizes.reversed() + sizes {
            for _ in 0 ..< 10 { _ = try await camera.liveViewFrame() } // like the pump, then stop fetching
            try await camera.changeLiveViewSize(size)
            let jpeg = try await camera.liveViewFrame()
            let rep = NSBitmapImageRep(data: jpeg)
            log("Gewechselt auf \(size): Frame \(rep?.pixelsWide ?? 0)×\(rep?.pixelsHigh ?? 0)")
        }
        try? await camera.stopLiveView()
        log("OK: alle Wechsel ohne Fehler")
        exit(0)
    } catch {
        log("FEHLER: \(error)")
        exit(1)
    }
}

MainActor.assumeIsolated {
    let finder = LumixCameraFinder()
    finder.onLog = { log($0) }
    finder.onConnect = { camera, name in
        Task { @MainActor in
            // LUMIX_REPORT=<datei>: Kamera-Bericht wie in der App (nur lesend, ohne Bilddaten/Seriennummer).
            if let path = ProcessInfo.processInfo.environment["LUMIX_REPORT"] {
                let report = await camera.makeReport(CameraReportContext(
                    appName: "lumix-probe", appVersion: "–", cameraName: name, liveFrames: .temporaryLiveView))
                do {
                    try report.text.write(toFile: path, atomically: true, encoding: .utf8)
                    log("Kamera-Bericht gespeichert in \(path)")
                    exit(0)
                } catch {
                    log("FEHLER: \(error)")
                    exit(1)
                }
            }
            if ProcessInfo.processInfo.environment["LUMIX_EXPERIMENT"] != nil { await experiment(camera) }
            if ProcessInfo.processInfo.environment["LUMIX_MOVCONFIG"] != nil { await movieConfig(camera) }
            if ProcessInfo.processInfo.environment["LUMIX_WBTEST"] != nil { await whiteBalanceTest(camera) }
            if ProcessInfo.processInfo.environment["LUMIX_SIZECHANGE"] != nil { await sizeChangeTest(camera) }
            // LUMIX_AFAE=0x03000025: Rec Ctrl AF/AE (0x9405) ohne Daten.
            if let v = ProcessInfo.processInfo.environment["LUMIX_AFAE"].flatMap({ UInt32($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }) {
                let r = try? await camera.transport.send(PTPCommand(code: PanasonicOp.recCtrlAFAE, params: [v]), outData: nil)
                log("AFAE \(String(format: "0x%08X", v)): \(r.map { PTPResponseCode.describe($0.response.code) } ?? "Fehler")")
                exit(0)
            }
            // LUMIX_SETRAW=0x020001D1:<hex>: setzt eine Property mit beliebigen Rohdaten und liest zurück.
            if let spec = ProcessInfo.processInfo.environment["LUMIX_SETRAW"] {
                let parts = spec.split(separator: ":")
                if parts.count == 2, let code = UInt32(parts[0].replacingOccurrences(of: "0x", with: ""), radix: 16) {
                    let hex = Array(parts[1])
                    let value = Data(stride(from: 0, to: hex.count - 1, by: 2).compactMap { UInt8(String(hex[$0 ... $0 + 1]), radix: 16) })
                    var payload = Data()
                    withUnsafeBytes(of: code.littleEndian) { payload.append(contentsOf: $0) }
                    withUnsafeBytes(of: UInt32(value.count).littleEndian) { payload.append(contentsOf: $0) }
                    payload.append(value)
                    let r = try? await camera.transport.send(PTPCommand(code: PanasonicOp.setProperty, params: [code]), outData: payload)
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    let back = try? await camera.transport.send(PTPCommand(code: PanasonicOp.getProperty, params: [code]), outData: nil)
                    log("Set \(spec): \(r.map { PTPResponseCode.describe($0.response.code) } ?? "–"), zurück: \(back.map { $0.data.map { String(format: "%02x", $0) }.joined() } ?? "–")")
                }
                exit(0)
            }
            // LUMIX_RECCTRL=0x030000A1:2003f401,0x030000A4: Aufnahmesteuerung 0x9416 nacheinander, danach AF-Feld lesen.
            if let spec = ProcessInfo.processInfo.environment["LUMIX_RECCTRL"] {
                for step in spec.split(separator: ",") {
                    let parts = step.split(separator: ":", omittingEmptySubsequences: false)
                    guard let id = UInt32(parts[0].replacingOccurrences(of: "0x", with: ""), radix: 16) else { continue }
                    let hex = parts.count > 1 ? Array(parts[1]) : []
                    let value = Data(stride(from: 0, to: max(0, hex.count - 1), by: 2).compactMap { UInt8(String(hex[$0 ... $0 + 1]), radix: 16) })
                    var payload = Data()
                    withUnsafeBytes(of: id.littleEndian) { payload.append(contentsOf: $0) }
                    withUnsafeBytes(of: UInt32(value.count).littleEndian) { payload.append(contentsOf: $0) }
                    payload.append(value)
                    let r = try? await camera.transport.send(PTPCommand(code: 0x9416, params: [id]), outData: payload)
                    log("RecCtrl \(step): \(r.map { PTPResponseCode.describe($0.response.code) } ?? "Fehler")")
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
                log("AF-Feld: \((try? await camera.afArea()).map { "\($0)" } ?? "–")")
                exit(0)
            }
            if let list = ProcessInfo.processInfo.environment["LUMIX_LIST"] {
                for code in list.split(separator: ",").compactMap({ UInt32($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }) {
                    if let (data, _) = try? await camera.transport.send(PTPCommand(code: PanasonicOp.listProperty, params: [code, 0, 0]), outData: nil) {
                        let d2 = PanasonicCodec.parseListProperty(data, valueSize: 2)
                        log("\(String(format: "0x%08X", code)): aktuell \(d2.map { "\($0.current)" } ?? "–"), erlaubt \(d2?.allowed.map(String.init).joined(separator: " ") ?? "–")")
                    }
                }
                exit(0)
            }
            if ProcessInfo.processInfo.environment["LUMIX_PROPS"] != nil { await propertyDump(camera) }
            if let path = ProcessInfo.processInfo.environment["LUMIX_SNAPSHOT"] {
                await snapshot(camera, to: path, diffWith: ProcessInfo.processInfo.environment["LUMIX_DIFF"])
            }
            if let v = ProcessInfo.processInfo.environment["LUMIX_STYLE"].flatMap({ UInt32($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }) {
                await setStyle(camera, v)
            }
            if ProcessInfo.processInfo.environment["LUMIX_SHUTTERTEST"] != nil { await shutterTest(camera) }
            if ProcessInfo.processInfo.environment["LUMIX_ANGLETEST"] != nil { await angleTest(camera) }
            await probe(camera, name: name)
        }
    }
    finder.start()
    log("Suche Lumix-Kamera (USB-Modus „PC(Tether)“) …")
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
        log(LumixCameraError.notFound.description)
        exit(2)
    }
    // Keep finder alive for the lifetime of the run loop.
    withExtendedLifetime(finder) { RunLoop.main.run() }
}
