import Foundation

/// Panasonic PTP vendor operations.
/// Codes looked up from libgphoto2 (camlibs/ptp2/ptp.h); implementation is our own.
public enum PanasonicOp {
    public static let getProperty: UInt16 = 0x9402
    public static let setProperty: UInt16 = 0x9403
    public static let listProperty: UInt16 = 0x9108
    public static let recCtrlAFAE: UInt16 = 0x9405
    public static let liveview: UInt16 = 0x9412
    public static let getLiveViewParameters: UInt16 = 0x9414
    public static let setLiveViewParameters: UInt16 = 0x9415
    public static let liveviewImage: UInt16 = 0x9706

    public static let liveviewStart: UInt32 = 0x0D00_0010
    public static let liveviewStop: UInt32 = 0x0D00_0011
    public static let liveviewParamsCurrent: UInt32 = 0x0D80_0011
    public static let liveviewParamsAll: UInt32 = 0x0D80_0012
    public static let afOneShot: UInt32 = 0x0300_0024
    /// AF lock / AF-OFF release (Rec Ctrl AF/AE).
    public static let afaeLockClear: UInt32 = 0x0300_0025
    /// AF OFF: pauses autofocus like the camera's AF-OFF button (from LUMIX Tether).
    public static let afOff: UInt32 = 0x0300_002F

    /// Recording control with data ("Rec Ctrl"); param 1 and the data header carry the control ID.
    /// Found in LUMIX Tether's PTP library (libgphoto2 calls 0x9416 "ManualFocusDrive").
    public static let recCtrlWithData: UInt16 = 0x9416
    public static let afAreaStart: UInt32 = 0x0300_00A1  // data: x u16, y u16 (0…1000)
    public static let afAreaMove: UInt32 = 0x0300_00A2   // data: x u16, y u16
    public static let afAreaReset: UInt32 = 0x0300_00A3  // back to the centre
    public static let afAreaEnd: UInt32 = 0x0300_00A4
}

/// A camera setting the app exposes. `readCode` is used for Get/ListProperty,
/// `writeCode` (the "_Param" variant) for SetProperty.
public enum LumixSetting: String, CaseIterable, Identifiable, Sendable {
    case iso, shutter, aperture, exposureCompensation, whiteBalance, colorTemperature
    /// Shutter angle in 1/100 degree. Used instead of `shutter` when the camera is set to
    /// angle display in creative video mode (then the shutter time cannot be set).
    case shutterAngle
    /// Photo style ("Bildstil"), which also selects the colour space (e.g. V-Log, ARRI LogC3).
    case photoStyle
    /// Zebra display: 0 off, 1 Zebra 1, 2 Zebra 2, 3 Zebra 1+2 (found on a DC-GH7).
    case zebra
    /// Focus peaking display: 0 off, 1 on (found on a DC-GH7).
    case focusPeaking
    /// Focus mode (AFS/AFC/AFF/MF). Lumix Remote Control Library: AF_Config_…_AF_Mode_Param,
    /// sub-property 0x02000071 of the AF config group 0x02000070 ("AF mode value", spec 4.8.1).
    case afMode
    /// AF area mode (1-Feld, Verfolgung, Zone, …), sub-property 0x02000072 ("AF area value", spec 4.8.2).
    /// 21 (Gesamtes Feld / Full Area) is newer than the spec; found in LUMIX Tether's value table.
    case afArea
    /// Subject detection on/off (0x02000077, library: AF_Automatic_Reco_Param).
    case afDetection
    /// Detected subject: human, animal, car, … (0x02000076, library: AF_Auto_Recog_AFMode_Param).
    case afSubject
    /// Detected part of the subject, e.g. eye/face/body (0x02000078, library: AF_Auto_Recog_Parts_Param).
    case afSubjectParts

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .iso: return "ISO"
        case .shutter: return "Verschlusszeit"
        case .aperture: return "Blende"
        case .exposureCompensation: return "Belichtungskorrektur"
        case .whiteBalance: return "Weißabgleich"
        case .colorTemperature: return "Farbtemperatur"
        case .shutterAngle: return "Verschlusswinkel"
        case .photoStyle: return "Bildstil"
        case .zebra: return "Zebras"
        case .focusPeaking: return "Focus Peaking"
        case .afMode: return "Fokusmodus"
        case .afArea: return "AF-Modus"
        case .afDetection: return "Motiverkennung"
        case .afSubject: return "Erkennen"
        case .afSubjectParts: return "Erkennungsbereich"
        }
    }

    public var readCode: UInt32 {
        switch self {
        case .iso: return 0x0200_0020
        case .shutter: return 0x0200_0030
        case .aperture: return 0x0200_0040
        case .exposureCompensation: return 0x0200_0060
        case .whiteBalance: return 0x0200_0050
        case .colorTemperature: return 0x0200_0052
        case .shutterAngle: return 0x0200_0034
        case .photoStyle: return 0x0200_0011
        case .zebra: return 0x0200_00E7
        case .focusPeaking: return 0x0200_00EA
        case .afMode: return 0x0200_0071
        case .afArea: return 0x0200_0072
        case .afDetection: return 0x0200_0077
        case .afSubject: return 0x0200_0076
        case .afSubjectParts: return 0x0200_0078
        }
    }

    public var writeCode: UInt32 {
        switch self {
        case .iso: return 0x0200_0021
        case .shutter: return 0x0200_0031
        case .aperture: return 0x0200_0041
        case .exposureCompensation: return 0x0200_0061
        case .whiteBalance: return 0x0200_0051
        case .colorTemperature: return 0x0200_0052
        case .shutterAngle: return 0x0200_0034
        case .photoStyle: return 0x0200_0011
        case .zebra: return 0x0200_00E7
        case .focusPeaking: return 0x0200_00EA
        case .afMode, .afArea, .afDetection, .afSubject, .afSubjectParts: return readCode
        }
    }

    /// Size in bytes of the property value.
    public var valueSize: Int {
        switch self {
        case .iso, .shutter: return 4
        case .aperture, .exposureCompensation, .whiteBalance, .colorTemperature, .shutterAngle, .photoStyle, .zebra, .focusPeaking,
             .afMode, .afArea, .afDetection, .afSubject, .afSubjectParts: return 2
        }
    }

    /// Human-readable value.
    public func format(_ raw: UInt32) -> String {
        switch self {
        case .iso:
            switch raw {
            case 0xFFFF_FFFF: return "Auto"
            case 0xFFFF_FFFE: return "i-Auto"
            default: return raw & 0x1000_0000 != 0 ? "L.\(raw & 0x0FFF_FFFF)" : "\(raw)"
            }
        case .shutter:
            if raw == 0xFFFF_FFFF { return "Bulb" }
            if raw & 0x8000_0000 != 0 {
                let ms = raw & 0x7FFF_FFFF
                return ms % 1000 == 0 ? "\(ms / 1000)\"" : String(format: "%.1f\"", Double(ms) / 1000)
            }
            return raw % 1000 == 0 ? "1/\(raw / 1000)" : String(format: "1/%.1f", Double(raw) / 1000)
        case .aperture:
            return String(format: "f/%.1f", Double(raw) / 10)
        case .exposureCompensation:
            let thirds = raw & 0x8000 != 0 ? -Int(raw & 0x7FFF) : Int(raw)
            if thirds == 0 { return "±0 EV" }
            let whole = abs(thirds) / 3, frac = ["", "⅓", "⅔"][abs(thirds) % 3]
            return (thirds < 0 ? "−" : "+") + (whole == 0 ? frac : "\(whole)\(frac)") + " EV"
        case .whiteBalance:
            return Self.whiteBalanceNames[UInt16(truncatingIfNeeded: raw)] ?? String(format: "0x%04X", raw)
        case .colorTemperature:
            return "\(raw) K"
        case .zebra:
            return ["Aus", "Zebra 1", "Zebra 2", "Zebra 1+2"].indices.contains(Int(raw))
                ? ["Aus", "Zebra 1", "Zebra 2", "Zebra 1+2"][Int(raw)] : "Wert \(raw)"
        case .focusPeaking:
            return raw == 0 ? "Aus" : "An"
        case .photoStyle:
            return Self.photoStyleNames[UInt16(truncatingIfNeeded: raw)] ?? String(format: "Stil 0x%02X", raw)
        case .shutterAngle:
            let degrees = Double(raw) / 100
            return degrees == degrees.rounded() ? "\(Int(degrees))°" : String(format: "%.1f°", degrees)
        case .afMode:
            return Self.afModeNames[UInt16(truncatingIfNeeded: raw)] ?? "Modus \(raw)"
        case .afArea:
            return Self.afAreaNames[UInt16(truncatingIfNeeded: raw)] ?? "AF-Feld \(raw)"
        case .afDetection:
            return raw == 0 ? "Aus" : "An"
        case .afSubject:
            return Self.afSubjectNames[UInt16(truncatingIfNeeded: raw)] ?? "Motiv \(raw)"
        case .afSubjectParts:
            return Self.afSubjectPartNames[UInt16(truncatingIfNeeded: raw)] ?? "Bereich \(raw)"
        }
    }

    // MARK: Focus values
    // Values from the Lumix Remote Control Library API Specification (sections 4.8.1/4.8.2) and,
    // for what the 2020 spec lacks (Full Area, subject detection), LUMIX Tether's value tables.

    /// 0x02000071. Spec 4.8.1.
    public static let afModeNames: [UInt16: String] = [
        0: "AF", 1: "AF Makro", 2: "AF Makro (digital)", 3: "MF (manuell)",
        4: "AFS (einzeln)", 5: "AFC (kontinuierlich)", 6: "AFF (flexibel)",
    ]
    public static let afModeMF: UInt32 = 3

    /// 0x02000072. Spec 4.8.2; 21 = Full Area (LUMIX Tether).
    public static let afAreaNames: [UInt16: String] = [
        0: "1-Feld", 1: "Gesichtserkennung", 2: "Verfolgung", 3: "Punkt", 4: "49-Feld",
        5: "Benutzerdef. Multi", 6: "225-Feld", 7: "9-Feld", 8: "5-Feld", 9: "3-Feld (schnell)",
        10: "3-Feld", 11: "1-Feld (schnell)", 12: "Touch-AF", 13: "Touch-AF (frei)", 14: "1-Feld+",
        15: "Zone (vert./horiz.)", 16: "Zone (Quadrat)", 17: "Zone (oval)",
        18: "Benutzerdef. 1", 19: "Benutzerdef. 2", 20: "Benutzerdef. 3", 21: "Gesamtes Feld",
    ]
    /// Menu order of a current Lumix (GH7/S5II), used to sort the camera's list.
    public static let afAreaOrder: [UInt32] = [2, 21, 6, 4, 1, 15, 16, 17, 18, 19, 20, 5, 14, 0, 11, 3, 9, 10, 8, 7, 12, 13]

    /// 0x02000076. 0–3 are older models (G9/S5 style), 4–10 the newer subject list (GH7, S5II).
    public static let afSubjectNames: [UInt16: String] = [
        0: "Aus", 1: "Mensch (Gesicht/Auge/Körper)", 2: "Mensch + Tier", 3: "Gesicht/Auge",
        4: "Mensch", 5: "Tier", 6: "Auto", 7: "Motorrad", 8: "Zug", 9: "Flugzeug", 10: "Fahrrad",
    ]

    /// 0x02000078. Which part of the detected subject gets focus.
    public static let afSubjectPartNames: [UInt16: String] = [
        0: "Auge/Gesicht/Körper", 1: "Auge/Gesicht", 2: "Tierkörper", 3: "Tierauge/-körper",
        4: "Ganzes Auto", 5: "Auto: Priorität", 6: "Ganzes Motorrad", 7: "Motorrad: Helm",
        8: "Zug: Spitze", 9: "Zug: Priorität", 10: "Ganzes Flugzeug", 11: "Flugzeug: Nase",
        12: "Ganzes Fahrrad", 13: "Fahrrad: Priorität", 14: "Mensch (Street)",
    ]

    /// Parts that belong to a subject (0x02000076 → 0x02000078). Nil: the camera's list is used as is.
    public static func afSubjectParts(for subject: UInt32) -> [UInt32]? {
        switch subject {
        case 1, 4: return [0, 1, 14]
        case 5: return [3, 2]
        case 6: return [4, 5]
        case 7: return [6, 7]
        case 8: return [8, 9]
        case 9: return [10, 11]
        case 10: return [12, 13]
        default: return nil
        }
    }

    /// Photo style codes as reported by a DC-GH7. Standard … Flat, V-Log and ARRI LogC3 were
    /// confirmed one by one on the camera; the rest follow the camera's menu order, which the
    /// camera's own list of allowed styles matches (confirmed by the user against the menu).
    public static let photoStyleNames: [UInt16: String] = [
        0x00: "Standard", 0x01: "Vivid", 0x02: "Natural", 0x2C: "L.ClassicNeo", 0x12: "Flat",
        0x04: "Landschaft", 0x05: "Porträt", 0x03: "Monochrom", 0x0F: "L.Monochrome", 0x11: "L.Monochrome D",
        0x2D: "L.Monochrome S", 0x32: "LEICA Monochrom", 0x29: "Cinelike D2", 0x2A: "Cinelike V2",
        0x0E: "Like709", 0x28: "V-Log", 0x33: "ARRI LogC3", 0x31: "Real Time LUT", 0x2B: "Hybrid Log Gamma",
        0x13: "My Photo Style 1", 0x14: "My Photo Style 2", 0x15: "My Photo Style 3", 0x16: "My Photo Style 4",
    ]

    /// Photo styles that deliver a log image (need a LUT for a normal look).
    public static let logPhotoStyles: Set<UInt32> = [0x28, 0x33]

    static let whiteBalanceNames: [UInt16: String] = [
        0x0002: "Auto", 0x0004: "Tageslicht", 0x0005: "Leuchtstoff", 0x0006: "Glühlampe",
        0x0007: "Blitz", 0x8008: "Bewölkt", 0x8009: "Weiß-Set", 0x800A: "S/W",
        0x800B: "Preset 1", 0x800C: "Preset 2", 0x800D: "Preset 3", 0x800E: "Preset 4",
        0x800F: "Schatten", 0x8010: "Farbtemp. 1", 0x8011: "Farbtemp. 2",
        0x8012: "Farbtemp. 3", 0x8013: "Farbtemp. 4", 0x8014: "Auto kühl", 0x8015: "Auto warm",
    ]
}

/// Current value plus the values the camera currently accepts.
public struct PropertyDescriptor: Equatable, Sendable {
    public var current: UInt32
    public var allowed: [UInt32]
}

public struct LiveViewSize: Hashable, Sendable, CustomStringConvertible {
    public var width: UInt16
    public var height: UInt16
    public var x: UInt16
    public var frequency: UInt16
    public var description: String { "\(width)×\(height) @\(frequency)" }
}

/// AF area: centre (x, y) and size on a 0…1000 scale of the image.
public struct AFArea: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
}

/// Pure parsers/encoders for Panasonic data phases (unit-tested).
public enum PanasonicCodec {
    /// GetProperty 0x020001D1: [code][size][x u16][y u16][w u16][h u16][flags u32].
    public static func parseAFArea(_ data: Data) -> AFArea? {
        let r = ByteReader(data)
        guard r.u32(at: 4).map({ $0 >= 8 }) == true,
              let x = r.u16(at: 8), let y = r.u16(at: 10), let w = r.u16(at: 12), let h = r.u16(at: 14),
              w > 0, h > 0 else { return nil }
        return AFArea(x: Int(x), y: Int(y), width: Int(w), height: Int(h))
    }

    /// GetProperty (0x9402) data: [propcode u32][valuesize u32][value].
    public static func parseGetProperty(_ data: Data) -> UInt32? {
        let r = ByteReader(data)
        guard let size = r.u32(at: 4) else { return nil }
        return r.value(at: 8, size: Int(size))
    }

    /// ListProperty (0x9108) data: header words, then current value, count, list.
    public static func parseListProperty(_ data: Data, valueSize: Int) -> PropertyDescriptor? {
        let r = ByteReader(data)
        guard let headerWords = r.u32(at: 4) else { return nil }
        let base = Int(headerWords) * 4 + 8
        guard let current = r.value(at: base, size: valueSize),
              let count = r.u32(at: base + valueSize) else { return nil }
        let listStart = base + valueSize + 4
        guard count < 4096, listStart + Int(count) * valueSize <= data.count else { return nil }
        let list = (0 ..< Int(count)).compactMap { r.value(at: listStart + $0 * valueSize, size: valueSize) }
        return PropertyDescriptor(current: current, allowed: list)
    }

    /// SetProperty (0x9403) data: [propcode u32][valuesize u32][value].
    public static func encodeSetProperty(code: UInt32, value: UInt32, size: Int) -> Data {
        var w = ByteWriter()
        w.u32(code)
        w.u32(UInt32(size))
        if size == 2 { w.u16(UInt16(truncatingIfNeeded: value)) } else { w.u32(value) }
        return w.data
    }

    /// GetLiveViewParameters (0x9414, 0x0d800012) data.
    public static func parseLiveViewSizes(_ data: Data) -> [LiveViewSize] {
        let r = ByteReader(data)
        guard let blob = r.u32(at: 4), Int(blob) <= data.count - 8, blob >= 4,
              let count = r.u16(at: 8), let structSize = r.u16(at: 10), structSize == 8,
              Int(count) * 8 <= Int(blob) - 4 else { return [] }
        return (0 ..< Int(count)).map { i in
            let o = 12 + i * 8
            return LiveViewSize(width: r.u16(at: o + 2)!, height: r.u16(at: o)!,
                                x: r.u16(at: o + 4)!, frequency: r.u16(at: o + 6)!)
        }
    }

    /// GetLiveViewParameters (0x9414, 0x0d800011) data: [code u32][8 u32][height][width][x][freq].
    public static func parseCurrentLiveViewSize(_ data: Data) -> LiveViewSize? {
        let r = ByteReader(data)
        guard r.u32(at: 4) == 8, let h = r.u16(at: 8), let w = r.u16(at: 10),
              let x = r.u16(at: 12), let f = r.u16(at: 14) else { return nil }
        return LiveViewSize(width: w, height: h, x: x, frequency: f)
    }

    /// Data for 0x9416: [control id u32][length u32][payload].
    public static func encodeRecCtrl(_ id: UInt32, payload: Data = Data()) -> Data {
        var w = ByteWriter()
        w.u32(id)
        w.u32(UInt32(payload.count))
        w.bytes(payload)
        return w.data
    }

    public static func encodePosition(x: Int, y: Int) -> Data {
        var w = ByteWriter()
        w.u16(UInt16(clamping: x))
        w.u16(UInt16(clamping: y))
        return w.data
    }

    public static func encodeLiveViewSize(_ s: LiveViewSize) -> Data {
        var w = ByteWriter()
        w.u32(PanasonicOp.liveviewParamsCurrent)
        w.u32(8)
        w.u16(s.height)
        w.u16(s.width)
        w.u16(s.x)
        w.u16(s.frequency)
        return w.data
    }

    /// Live view frames carry a Panasonic header before the JPEG. Returns the JPEG bytes.
    public static func extractJPEG(_ data: Data) -> Data? {
        // Scans the buffer in place and copies only the JPEG, once (called ~30×/s with
        // 100–300 KB; the former version made two full copies via [UInt8]).
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Data? in
            let count = bytes.count
            guard count > 4 else { return nil }
            var start: Int?
            for i in 0 ..< count - 1 where bytes[i] == 0xFF && bytes[i + 1] == 0xD8 {
                start = i
                break
            }
            guard let s = start else { return nil }
            var end = count
            var i = count - 2
            while i > s {
                if bytes[i] == 0xFF && bytes[i + 1] == 0xD9 { end = i + 2; break }
                i -= 1
            }
            return Data(UnsafeRawBufferPointer(rebasing: bytes[s ..< end]))
        }
    }
}

extension LumixSetting {
    /// Focus settings of the AF config group 0x02000070.
    public var isFocusSetting: Bool {
        switch self {
        case .afMode, .afArea, .afDetection, .afSubject, .afSubjectParts: return true
        default: return false
        }
    }
}
