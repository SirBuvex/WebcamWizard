import Foundation

/// Constants shared by the host app and the camera extension.
enum LumixCamShared {
    /// Visible name prefix of the virtual cameras ("WebcamWizard 16:9", …). Only names changed in
    /// extension 1.3.2; device and stream IDs stay, so video apps keep their camera choice.
    static let deviceName = "WebcamWizard"
    /// Name prefix up to extension 1.3.1 (8); still recognised while that version runs.
    static let legacyDeviceName = "LUMIX GH7"
    static let deviceModel = "LumixCam Virtual Camera"
    static let deviceUUID = UUID(uuidString: "6A3C1D2E-4B5F-4C6D-9E7F-1A2B3C4D5E6F")!
    static let sourceStreamUUID = UUID(uuidString: "0F2E6B1A-7C3D-4E5F-8A9B-2C3D4E5F6A7B")!
    static let sinkStreamUUID = UUID(uuidString: "9B8A7C6D-5E4F-4A3B-8C2D-1E0F9A8B7C6D")!

    static let extensionBundleID = "com.webcamwizard.WebcamWizard.CameraExtension"

    static let width = 1920
    static let height = 1080
    static let frameRate: Int32 = 30

    // MARK: Output formats
    //
    // The virtual camera exists once per aspect ratio ("WebcamWizard 16:9", "WebcamWizard 4:3", …),
    // each offering exactly one native format, plus two free ratios "WebcamWizard Preset A (5:4)"
    // and "WebcamWizard Preset B (2.35:1)" (group "Benutzerdefiniertes Seitenverhältnis" in the app). Published are: the preset chosen in the app, both
    // custom cameras A and B (always, with their current ratio in the name), and every camera an
    // app still streams from: those keep their format and crop/bars until the app closes them
    // (see the control channel below).
    // The host renders one frame per camera in use (the chosen one plus the streaming ones), in
    // that camera's pixel size; the extension routes frames by size. Sizes are unique per camera:
    // A and B use disjoint size classes and never a preset size (see `slotFormat`).

    struct OutputFormat: Hashable {
        let width: Int
        let height: Int
        var aspect: Double { Double(width) / Double(height) }
        /// Ratio for display: "5:4" for simple ratios, else "2.35:1" / "1:1.85".
        var ratioLabel: String {
            if let preset = LumixCamShared.presets.first(where: { $0.format == self }) { return preset.label }
            return LumixCamShared.ratioLabel(aspect)
        }
    }

    struct Preset: Identifiable {
        let label: String
        let format: OutputFormat
        let deviceID: UUID
        let streamID: UUID
        var id: String { label }
    }

    fileprivate static func ids(_ tag: String) -> (UUID, UUID) {
        (UUID(uuidString: "3D1F7A20-6C4B-4E1A-9B21-\(tag)00000001")!, UUID(uuidString: "3D1F7A20-6C4B-4E1A-9B21-\(tag)00000002")!)
    }

    private static func preset(_ label: String, _ w: Int, _ h: Int, _ tag: String) -> Preset {
        let (d, s) = ids(tag)
        return Preset(label: label, format: OutputFormat(width: w, height: h), deviceID: d, streamID: s)
    }

    /// Fixed cameras with stable IDs, so video apps remember which one was chosen.
    /// Order matters: index 0 (16:9) and 1 (4:3) were the only formats of earlier versions.
    static let presets: [Preset] = [
        preset("16:9", 1920, 1080, "16A9"),
        preset("4:3", 1440, 1080, "04A3"),
        preset("1:1", 1080, 1080, "01A1"),
        preset("9:16", 1080, 1920, "9A16"),
        preset("21:9", 2560, 1080, "21A9"),
        preset("3:2", 1620, 1080, "03A2"),
        preset("4:5", 1080, 1350, "04A5"),
    ]

    static let wide = presets[0].format
    static let standard = presets[1].format

    // MARK: Custom cameras A and B

    /// The two custom cameras, shown as "Preset A" / "Preset B" under "Benutzerdefiniertes
    /// Seitenverhältnis" (until 1.2 "Eigenes A/B"; only the display name changed, keys and IDs
    /// stay). A keeps the IDs of the single custom camera of version 1.1, so video apps that
    /// remembered "Eigenes" now get A.
    enum CustomSlot: String, CaseIterable, Identifiable {
        case a = "A", b = "B"
        var id: String { rawValue }
        /// Heading of the custom cameras in the app.
        static let groupTitle = "Benutzerdefiniertes Seitenverhältnis"
        /// Display name ("Preset A"); camera name and UI use it, keys and IDs do not.
        var displayName: String { "Preset \(rawValue)" }
        /// Picker tag in the app and key of the camera in the extension.
        var key: String { "custom\(rawValue)" }
        var ids: (UUID, UUID) { self == .a ? LumixCamShared.ids("CA57") : LumixCamShared.ids("CB57") }
        /// Size class: (width + height) / 2 is even for A, odd for B. So A and B can never get
        /// the same pixel size, not even an old size still streamed and a new one.
        var parity: Int { self == .a ? 0 : 1 }
        func name(_ label: String) -> String { "\(LumixCamShared.deviceName) \(displayName) (\(label))" }
    }

    /// Current setting of a custom camera: pixel size and the ratio shown in its name.
    struct SlotConfig: Hashable {
        let slot: CustomSlot
        let format: OutputFormat
        let label: String
        var name: String { slot.name(label) }
    }

    /// Custom camera a non-preset size belongs to (by its size class).
    static func slot(ofSize format: OutputFormat) -> CustomSlot? {
        if presets.contains(where: { $0.format == format }) { return nil }
        return ((format.width + format.height) / 2) % 2 == 0 ? .a : .b
    }

    /// What the extension needs to publish a camera.
    struct CameraSpec: Equatable {
        let key: String
        let name: String
        let format: OutputFormat
        let deviceID: UUID
        let streamID: UUID
    }

    static func presetCamera(_ p: Preset) -> CameraSpec {
        CameraSpec(key: p.label, name: "\(deviceName) \(p.label)", format: p.format, deviceID: p.deviceID, streamID: p.streamID)
    }

    static func slotCamera(_ c: SlotConfig) -> CameraSpec {
        CameraSpec(key: c.slot.key, name: c.name, format: c.format, deviceID: c.slot.ids.0, streamID: c.slot.ids.1)
    }

    /// Name of the camera that gets frames of this size: a preset, the current A/B setting, or
    /// (an older A/B size still streamed) the slot by size class with the ratio of the size.
    static func cameraName(for format: OutputFormat, slots: [SlotConfig]) -> String {
        if let p = presets.first(where: { $0.format == format }) { return presetCamera(p).name }
        if let c = slots.first(where: { $0.format == format }) { return c.name }
        return (slot(ofSize: format) ?? .a).name(ratioLabel(format.aspect))
    }

    // MARK: Custom ratio

    static let minSide = 480
    static let maxLandscapeWidth = 2560
    static let maxPortraitHeight = 1920
    static let aspectRange: ClosedRange<Double> = Double(minSide) / Double(maxPortraitHeight) ... Double(maxLandscapeWidth) / Double(minSide)

    /// Sanity limits for frame sizes the extension accepts from the host.
    static func isPlausible(width: Int, height: Int) -> Bool {
        (minSide ... maxLandscapeWidth).contains(width) && (minSide ... maxLandscapeWidth).contains(height)
    }

    /// Pixel size for a custom ratio `a:b` (e.g. 5:4, 2.35:1) or pixel size (e.g. 1280:1024).
    /// - Values that look like pixels (both ≥ 480, within the limits) are used as they are (rounded to even).
    /// - Otherwise the short side is 1080 and the long side follows from the ratio, at most
    ///   2560 wide (landscape) or 1920 high (portrait); beyond that the short side shrinks, not below 480.
    /// - All sides are even. Returns nil for invalid input. No preset mapping, no size class:
    ///   see `slotFormat` for the size a custom camera actually gets.
    static func customFormat(_ a: Double, _ b: Double) -> OutputFormat? {
        guard a.isFinite, b.isFinite, a > 0, b > 0 else { return nil }
        let r = min(max(a / b, aspectRange.lowerBound), aspectRange.upperBound)
        func even(_ x: Double) -> Int { Int((x / 2).rounded()) * 2 }
        var w: Int, h: Int
        if a >= Double(minSide), b >= Double(minSide), a <= Double(maxLandscapeWidth), b <= Double(maxLandscapeWidth),
           a >= b ? a <= Double(maxLandscapeWidth) : b <= Double(maxPortraitHeight) {
            w = even(a); h = even(b)
        } else if r >= 1 {
            h = 1080; w = even(1080 * r)
            if w > maxLandscapeWidth { w = maxLandscapeWidth; h = max(minSide, even(Double(w) / r)) }
        } else {
            w = 1080; h = even(1080 / r)
            if h > maxPortraitHeight { h = maxPortraitHeight; w = max(minSide, even(Double(h) * r)) }
        }
        return OutputFormat(width: w, height: h)
    }

    /// Pixel size of custom camera `slot` for the ratio `a:b`: `customFormat`, then the long side
    /// moved by 2 or 4 pixels (≤ 0.2 % at 1080p, invisible) so that
    /// - the size is in the slot's size class (A and B never share a size, see `CustomSlot.parity`),
    /// - the size is no preset size (A at 16:9 is 1924×1080, B 1918×1080, not 1920×1080).
    /// The extension routes frames by size, so each camera needs its own size; this is the only
    /// tag that verifiably crosses the sink (sample buffer attachments are not documented to).
    static func slotFormat(_ a: Double, _ b: Double, slot: CustomSlot) -> OutputFormat? {
        guard let base = customFormat(a, b) else { return nil }
        let r = min(max(a / b, aspectRange.lowerBound), aspectRange.upperBound)
        let landscape = base.width >= base.height
        let short = landscape ? base.height : base.width
        let maxLong = landscape ? maxLandscapeWidth : maxPortraitHeight
        let ideal = landscape ? Double(short) * r : Double(short) / r
        func make(_ long: Int) -> OutputFormat {
            landscape ? OutputFormat(width: long, height: short) : OutputFormat(width: short, height: long)
        }
        func fits(_ long: Int) -> Bool { long >= minSide && long <= maxLong }
        func inClass(_ long: Int) -> Bool { ((long + short) / 2) % 2 == slot.parity }
        // Nearest long side in the class that is no preset size (steps of 2, both directions).
        var candidates: [Int] = []
        for d in stride(from: 0, through: 40, by: 2) {
            for long in [(landscape ? base.width : base.height) + d, (landscape ? base.width : base.height) - d] {
                if fits(long), inClass(long), !presets.contains(where: { $0.format == make(long) }) { candidates.append(long) }
            }
            if !candidates.isEmpty { break }
        }
        guard let long = candidates.min(by: { abs(Double($0) - ideal) < abs(Double($1) - ideal) }) else { return nil }
        return make(long)
    }

    /// Ratio shown in the name of a custom camera: from the input, not from the pixel size
    /// (which `slotFormat` may have moved by a few pixels). Locale-independent ("4.46:1", decimal
    /// point as in "2.35:1"): it goes to the extension in `customSlotsSelector` and is the only
    /// source of the camera name, both in the app's preview and in the extension (`SlotConfig.name`).
    static func slotLabel(_ a: Double, _ b: Double) -> String? {
        guard a.isFinite, b.isFinite, a > 0, b > 0 else { return nil }
        // Small whole numbers reduced ("21:9", "10:2" → "5:1"), unless the ratio is out of range.
        if a == a.rounded(), b == b.rounded(), a <= 99, b <= 99, aspectRange.contains(a / b) {
            func gcd(_ x: Int, _ y: Int) -> Int { y == 0 ? x : gcd(y, x % y) }
            let g = gcd(Int(a), Int(b))
            return "\(Int(a) / g):\(Int(b) / g)"
        }
        return ratioLabel(min(max(a / b, aspectRange.lowerBound), aspectRange.upperBound))
    }

    static func slotConfig(_ a: Double, _ b: Double, slot: CustomSlot) -> SlotConfig? {
        guard let format = slotFormat(a, b, slot: slot), let label = slotLabel(a, b) else { return nil }
        return SlotConfig(slot: slot, format: format, label: label)
    }

    /// "5:4" when a small fraction matches within 0.1 %, else "2.35:1" or "1:1.85".
    static func ratioLabel(_ aspect: Double) -> String {
        for d in 1 ... 16 {
            let n = (aspect * Double(d)).rounded()
            if n >= 1, n <= 32, abs(n / Double(d) - aspect) / aspect < 0.001 {
                return "\(Int(n)):\(d)"
            }
        }
        func short(_ x: Double) -> String {
            var s = String(format: "%.2f", x)
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
            return s
        }
        return aspect >= 1 ? "\(short(aspect)):1" : "1:\(short(1 / aspect))"
    }

    // MARK: Control channel (custom properties of the input device)
    //
    // Several cameras can be in use at once: after a change in the app, a camera that an app
    // still streams keeps its format and its crop/bars until that app closes it. The host then
    // renders one frame per streaming camera plus one for the chosen format, so the frame size
    // alone no longer tells which format is wanted. Two custom properties make it explicit:

    /// Host → extension: the format chosen in the app, "1920x1080" (settable string).
    static let wantedFormatSelector = fourCC("lcwf")
    /// Extension → host: sizes of the cameras apps currently stream from, "1920x1080,1440x1080" (read-only).
    static let streamingFormatsSelector = fourCC("lcst")
    /// Host → extension: size and name ratio of the custom cameras A and B, also when not
    /// chosen, so both exist with their current name: "A=1348x1080=5:4;B=2538x1080=2.35:1"
    /// (settable string). Set before `wantedFormatSelector`.
    static let customSlotsSelector = fourCC("lccs")

    static func propertyName(_ selector: UInt32) -> String {
        let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((selector >> $0) & 0xFF))) }
        return "4cc_\(String(chars))_glob_0000"
    }

    static func fourCC(_ s: String) -> UInt32 {
        s.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func encode(_ formats: [OutputFormat]) -> String {
        formats.map { "\($0.width)x\($0.height)" }.joined(separator: ",")
    }

    static func decode(_ string: String) -> [OutputFormat] {
        string.split(separator: ",").compactMap { part in
            let n = part.split(separator: "x").compactMap { Int($0) }
            guard n.count == 2, isPlausible(width: n[0], height: n[1]) else { return nil }
            return OutputFormat(width: n[0], height: n[1])
        }
    }

    static func encode(_ slots: [SlotConfig]) -> String {
        slots.sorted { $0.slot.rawValue < $1.slot.rawValue }
            .map { "\($0.slot.rawValue)=\($0.format.width)x\($0.format.height)=\($0.label)" }.joined(separator: ";")
    }

    static func decodeSlots(_ string: String) -> [SlotConfig] {
        string.split(separator: ";").compactMap { part in
            let f = part.split(separator: "=", maxSplits: 2).map(String.init)
            guard f.count == 3, let slot = CustomSlot(rawValue: f[0]), let format = decode(f[1]).first,
                  !f[2].isEmpty, f[2].count <= 16 else { return nil }
            return SlotConfig(slot: slot, format: format, label: f[2])
        }
    }

    /// Name of the hidden input device the host app feeds (sink stream only).
    static let inputDeviceName = "WebcamWizard Eingang"
    /// Name of the input device up to extension 1.3.1 (8).
    static let legacyInputDeviceName = "LUMIX GH7 Eingang"
}
