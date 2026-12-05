import AppKit
import Observation
import SwiftUI

// MARK: - Values

/// Glass variant of the loupe. Maps to `Glass.regular`, `.clear` and `.identity` (no glass) on macOS 26+.
enum GlassVariant: String, Codable, CaseIterable, Identifiable {
    case regular, clear, identity

    var id: String { rawValue }

    var label: String {
        switch self {
        case .regular: return "Regular"
        case .clear: return "Clear"
        case .identity: return "Aus (identity)"
        }
    }
}

/// Font weight choices for the value in the loupe.
enum TuningFontWeight: String, Codable, CaseIterable, Identifiable {
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black

    var id: String { rawValue }

    var weight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

/// `glassEffectTransition` of the loupe glass (macOS 26+). `.system` applies no modifier.
enum GlassTransitionChoice: String, Codable, CaseIterable, Identifiable {
    case system, matchedGeometry, materialize, identity

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System (kein Modifier)"
        case .matchedGeometry: return "matchedGeometry"
        case .materialize: return "materialize"
        case .identity: return "identity"
        }
    }
}

/// Material used for the loupe before macOS 26 (no Liquid Glass there).
enum TuningMaterial: String, Codable, CaseIterable, Identifiable {
    case ultraThin, thin, regular, thick, ultraThick, bar

    var id: String { rawValue }

    var material: Material {
        switch self {
        case .ultraThin: return .ultraThinMaterial
        case .thin: return .thinMaterial
        case .regular: return .regularMaterial
        case .thick: return .thickMaterial
        case .ultraThick: return .ultraThickMaterial
        case .bar: return .bar
        }
    }
}

/// All tunable values of the glass loupe on the exposure wheels.
/// The defaults below are the shipped design; the "Glas-Tuning" panel overrides them at runtime
/// and its "Als Swift-Code kopieren" button produces a replacement for the block between the markers.
struct GlassTuningValues: Codable, Equatable {
    // BEGIN GLASS TUNING DEFAULTS
    var glassVariant: GlassVariant = .regular
    var interactive: Bool = false
    var tintOpacity: Double = 0.35
    var useCustomTint: Bool = false
    var customTintRed: Double = 1
    var customTintGreen: Double = 1
    var customTintBlue: Double = 1
    var cornerRadius: Double = 10
    var loupeHeight: Double = 34
    var drumExtraHeight: Double = 6
    var magnification: Double = 1.3
    var minWidth: Double = 50
    var widthPerCharacter: Double = 9
    var widthPadding: Double = 22
    var clearanceMargin: Double = 4
    var fontSize: Double = 17
    var fontWeight: TuningFontWeight = .semibold
    var labelBackgroundOpacity: Double = 0.55
    var labelPadding: Double = 4
    var labelCornerRadius: Double = 4
    var markerStubHeight: Double = 5
    var animationDuration: Double = 0.2
    var fallbackStrokeOpacity: Double = 0.6
    var fallbackStrokeWidth: Double = 1
    var glassTransition: GlassTransitionChoice = .system
    var fallbackMaterial: TuningMaterial = .ultraThin
    var effectsEnabled: Bool = false
    var refractionStrength: Double = 4
    var refractionEdgeWidth: Double = 8
    var dispersion: Double = 0.8
    var frostRadius: Double = 0
    var grain: Double = 0
    var highlightStrength: Double = 0.35
    var highlightAngle: Double = 315
    var highlightSize: Double = 0.45
    var rimLightOpacity: Double = 0.5
    var rimLightWidth: Double = 1
    var innerShadowOpacity: Double = 0
    var innerShadowRadius: Double = 3
    var shadowOpacity: Double = 0.25
    var shadowRadius: Double = 4
    var shadowOffsetY: Double = 2
    // END GLASS TUNING DEFAULTS

    /// Drum height of a wheel row; follows the loupe height (default 34 + 6 = 40).
    var drumHeight: Double { loupeHeight + drumExtraHeight }
    /// Gap in the row's marker line where the loupe sits (default 34 = loupe height).
    var markerGap: Double { loupeHeight }

    func loupeWidth(for label: String) -> Double {
        Swift.max(minWidth, Double(label.count) * widthPerCharacter + widthPadding)
    }

    var customTint: Color { Color(.sRGB, red: customTintRed, green: customTintGreen, blue: customTintBlue) }

    var fontWeightValue: Font.Weight { fontWeight.weight }

    /// Swift source for the defaults block above, with the current values.
    var swiftCode: String {
        func num(_ v: Double) -> String {
            let rounded = (v * 1000).rounded() / 1000
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        }
        let lines = [
            "var glassVariant: GlassVariant = .\(glassVariant.rawValue)",
            "var interactive: Bool = \(interactive)",
            "var tintOpacity: Double = \(num(tintOpacity))",
            "var useCustomTint: Bool = \(useCustomTint)",
            "var customTintRed: Double = \(num(customTintRed))",
            "var customTintGreen: Double = \(num(customTintGreen))",
            "var customTintBlue: Double = \(num(customTintBlue))",
            "var cornerRadius: Double = \(num(cornerRadius))",
            "var loupeHeight: Double = \(num(loupeHeight))",
            "var drumExtraHeight: Double = \(num(drumExtraHeight))",
            "var magnification: Double = \(num(magnification))",
            "var minWidth: Double = \(num(minWidth))",
            "var widthPerCharacter: Double = \(num(widthPerCharacter))",
            "var widthPadding: Double = \(num(widthPadding))",
            "var clearanceMargin: Double = \(num(clearanceMargin))",
            "var fontSize: Double = \(num(fontSize))",
            "var fontWeight: TuningFontWeight = .\(fontWeight.rawValue)",
            "var labelBackgroundOpacity: Double = \(num(labelBackgroundOpacity))",
            "var labelPadding: Double = \(num(labelPadding))",
            "var labelCornerRadius: Double = \(num(labelCornerRadius))",
            "var markerStubHeight: Double = \(num(markerStubHeight))",
            "var animationDuration: Double = \(num(animationDuration))",
            "var fallbackStrokeOpacity: Double = \(num(fallbackStrokeOpacity))",
            "var fallbackStrokeWidth: Double = \(num(fallbackStrokeWidth))",
            "var glassTransition: GlassTransitionChoice = .\(glassTransition.rawValue)",
            "var fallbackMaterial: TuningMaterial = .\(fallbackMaterial.rawValue)",
            "var effectsEnabled: Bool = \(effectsEnabled)",
            "var refractionStrength: Double = \(num(refractionStrength))",
            "var refractionEdgeWidth: Double = \(num(refractionEdgeWidth))",
            "var dispersion: Double = \(num(dispersion))",
            "var frostRadius: Double = \(num(frostRadius))",
            "var grain: Double = \(num(grain))",
            "var highlightStrength: Double = \(num(highlightStrength))",
            "var highlightAngle: Double = \(num(highlightAngle))",
            "var highlightSize: Double = \(num(highlightSize))",
            "var rimLightOpacity: Double = \(num(rimLightOpacity))",
            "var rimLightWidth: Double = \(num(rimLightWidth))",
            "var innerShadowOpacity: Double = \(num(innerShadowOpacity))",
            "var innerShadowRadius: Double = \(num(innerShadowRadius))",
            "var shadowOpacity: Double = \(num(shadowOpacity))",
            "var shadowRadius: Double = \(num(shadowRadius))",
            "var shadowOffsetY: Double = \(num(shadowOffsetY))",
        ]
        return (["// BEGIN GLASS TUNING DEFAULTS"] + lines + ["// END GLASS TUNING DEFAULTS"])
            .map { "    " + $0 }
            .joined(separator: "\n")
    }
}

extension GlassTuningValues {
    /// Tolerant decoding: a missing or unreadable key keeps its default, so values saved by an
    /// older build (without the newer fields) are kept instead of being thrown away.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) {
            if let decoded = try? c.decodeIfPresent(T.self, forKey: key) { value = decoded }
        }
        read(.glassVariant, into: &glassVariant)
        read(.interactive, into: &interactive)
        read(.tintOpacity, into: &tintOpacity)
        read(.useCustomTint, into: &useCustomTint)
        read(.customTintRed, into: &customTintRed)
        read(.customTintGreen, into: &customTintGreen)
        read(.customTintBlue, into: &customTintBlue)
        read(.cornerRadius, into: &cornerRadius)
        read(.loupeHeight, into: &loupeHeight)
        read(.drumExtraHeight, into: &drumExtraHeight)
        read(.magnification, into: &magnification)
        read(.minWidth, into: &minWidth)
        read(.widthPerCharacter, into: &widthPerCharacter)
        read(.widthPadding, into: &widthPadding)
        read(.clearanceMargin, into: &clearanceMargin)
        read(.fontSize, into: &fontSize)
        read(.fontWeight, into: &fontWeight)
        read(.labelBackgroundOpacity, into: &labelBackgroundOpacity)
        read(.labelPadding, into: &labelPadding)
        read(.labelCornerRadius, into: &labelCornerRadius)
        read(.markerStubHeight, into: &markerStubHeight)
        read(.animationDuration, into: &animationDuration)
        read(.fallbackStrokeOpacity, into: &fallbackStrokeOpacity)
        read(.fallbackStrokeWidth, into: &fallbackStrokeWidth)
        read(.glassTransition, into: &glassTransition)
        read(.fallbackMaterial, into: &fallbackMaterial)
        read(.effectsEnabled, into: &effectsEnabled)
        read(.refractionStrength, into: &refractionStrength)
        read(.refractionEdgeWidth, into: &refractionEdgeWidth)
        read(.dispersion, into: &dispersion)
        read(.frostRadius, into: &frostRadius)
        read(.grain, into: &grain)
        read(.highlightStrength, into: &highlightStrength)
        read(.highlightAngle, into: &highlightAngle)
        read(.highlightSize, into: &highlightSize)
        read(.rimLightOpacity, into: &rimLightOpacity)
        read(.rimLightWidth, into: &rimLightWidth)
        read(.innerShadowOpacity, into: &innerShadowOpacity)
        read(.innerShadowRadius, into: &innerShadowRadius)
        read(.shadowOpacity, into: &shadowOpacity)
        read(.shadowRadius, into: &shadowRadius)
        read(.shadowOffsetY, into: &shadowOffsetY)
    }
}

// MARK: - Store

/// Live tuning store shared by all wheels and the tuning panel. Persisted in UserDefaults.
@Observable
final class GlassTuning {
    static let shared = GlassTuning()
    static let storageKey = "glassTuning"
    static let windowID = "glassTuning"

    var values: GlassTuningValues {
        didSet { save() }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode(GlassTuningValues.self, from: data) {
            values = stored
        } else {
            values = GlassTuningValues()
        }
    }

    var isDefault: Bool { values == GlassTuningValues() }

    func reset() {
        values = GlassTuningValues()
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    private func save() {
        if values == GlassTuningValues() {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(values) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - Panel

/// Content of the "Glas-Tuning" window: live controls for every loupe value.
struct GlassTuningPanel: View {
    @Bindable private var tuning = GlassTuning.shared
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Glas") {
                    Picker("Variante", selection: $tuning.values.glassVariant) {
                        ForEach(GlassVariant.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Interactive", isOn: $tuning.values.interactive)
                    slider("Tönung Deckkraft", $tuning.values.tintOpacity, 0...1, 0.01, digits: 2)
                    Toggle("Eigene Tönungsfarbe (sonst Trommelfarbe)", isOn: $tuning.values.useCustomTint)
                    if tuning.values.useCustomTint {
                        ColorPicker("Tönungsfarbe", selection: customTintBinding, supportsOpacity: false)
                    }
                    slider("Eckradius", $tuning.values.cornerRadius, 0...20, 0.5, digits: 1)
                    if #available(macOS 26.0, *) {
                        Picker("Übergang (glassEffectTransition)", selection: $tuning.values.glassTransition) {
                            ForEach(GlassTransitionChoice.allCases) { Text($0.label).tag($0) }
                        }
                    } else {
                        Picker("Fallback Material", selection: $tuning.values.fallbackMaterial) {
                            ForEach(TuningMaterial.allCases) { Text($0.rawValue).tag($0) }
                        }
                        slider("Fallback Rand-Deckkraft", $tuning.values.fallbackStrokeOpacity, 0...1, 0.05, digits: 2)
                        slider("Fallback Randbreite", $tuning.values.fallbackStrokeWidth, 0...3, 0.25, digits: 2)
                    }
                }
                Section {
                    Toggle("Eigene Glas-Effekte", isOn: $tuning.values.effectsEnabled)
                    if tuning.values.effectsEnabled {
                        slider("Lichtbrechung Stärke", $tuning.values.refractionStrength, 0...12, 0.25, digits: 2)
                        slider("Lichtbrechung Randbreite", $tuning.values.refractionEdgeWidth, 1...20, 0.5, digits: 1)
                        slider("Dispersion (RGB-Versatz)", $tuning.values.dispersion, 0...4, 0.1, digits: 1)
                        slider("Frost (Blur)", $tuning.values.frostRadius, 0...6, 0.1, digits: 1)
                        slider("Körnung", $tuning.values.grain, 0...1, 0.05, digits: 2)
                        slider("Glanz Stärke", $tuning.values.highlightStrength, 0...1, 0.05, digits: 2)
                        slider("Glanz Winkel (°)", $tuning.values.highlightAngle, 0...360, 5, digits: 0)
                        slider("Glanz Größe", $tuning.values.highlightSize, 0.05...1, 0.05, digits: 2)
                        slider("Randlicht Deckkraft", $tuning.values.rimLightOpacity, 0...1, 0.05, digits: 2)
                        slider("Randlicht Breite", $tuning.values.rimLightWidth, 0...3, 0.25, digits: 2)
                        slider("Innenschatten Deckkraft", $tuning.values.innerShadowOpacity, 0...1, 0.05, digits: 2)
                        slider("Innenschatten Radius", $tuning.values.innerShadowRadius, 0...10, 0.5, digits: 1)
                        slider("Schatten Deckkraft", $tuning.values.shadowOpacity, 0...1, 0.05, digits: 2)
                        slider("Schatten Radius", $tuning.values.shadowRadius, 0...16, 0.5, digits: 1)
                        slider("Schatten Versatz Y", $tuning.values.shadowOffsetY, -8...8, 0.5, digits: 1)
                    }
                } header: {
                    Text("Glas-Effekte (eigene Schicht)")
                } footer: {
                    Text("Liquid Glass bietet öffentlich nur Variante, Tönung, Interactive und Form. Lichtbrechung, Dispersion, Frost, Glanz, Randlicht und Schatten werden hier zusätzlich mit SwiftUI-Ebenen nachgebildet (Brechung/Dispersion/Frost auf der vergrößerten Trommel). Standard: aus.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Lupe") {
                    slider("Höhe", $tuning.values.loupeHeight, 20...48, 1, digits: 0)
                    slider("Trommel über Lupe", $tuning.values.drumExtraHeight, 0...16, 1, digits: 0,
                           suffix: " (Trommel \(Int(tuning.values.drumHeight)))")
                    slider("Vergrößerung", $tuning.values.magnification, 1...2, 0.05, digits: 2)
                    slider("Mindestbreite", $tuning.values.minWidth, 30...90, 1, digits: 0)
                    slider("pt pro Zeichen", $tuning.values.widthPerCharacter, 5...14, 0.5, digits: 1)
                    slider("Rand (Breite)", $tuning.values.widthPadding, 0...40, 1, digits: 0)
                    slider("Abstand Skalenzahlen", $tuning.values.clearanceMargin, 0...20, 1, digits: 0)
                    slider("Marker-Stück Höhe", $tuning.values.markerStubHeight, 0...12, 0.5, digits: 1)
                }
                Section("Zahl") {
                    slider("Schriftgröße", $tuning.values.fontSize, 11...24, 0.5, digits: 1)
                    Picker("Gewicht", selection: $tuning.values.fontWeight) {
                        ForEach(TuningFontWeight.allCases) { Text($0.rawValue).tag($0) }
                    }
                    slider("Hinterlegung Deckkraft", $tuning.values.labelBackgroundOpacity, 0...1, 0.05, digits: 2)
                    slider("Hinterlegung Padding", $tuning.values.labelPadding, 0...12, 0.5, digits: 1)
                    slider("Hinterlegung Radius", $tuning.values.labelCornerRadius, 0...12, 0.5, digits: 1)
                }
                Section("Animation") {
                    slider("Dauer (s)", $tuning.values.animationDuration, 0...1, 0.05, digits: 2)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Zurücksetzen") { tuning.reset() }
                    .disabled(tuning.isDefault)
                Spacer()
                if copied {
                    Text("Kopiert").font(.caption).foregroundStyle(.secondary)
                }
                Button("Als Swift-Code kopieren") { copyCode() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .padding(12)
        }
        .frame(minWidth: 400, idealWidth: 420, minHeight: 500, idealHeight: 760)
    }

    private var customTintBinding: Binding<Color> {
        Binding {
            tuning.values.customTint
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            tuning.values.customTintRed = Double(rgb.redComponent)
            tuning.values.customTintGreen = Double(rgb.greenComponent)
            tuning.values.customTintBlue = Double(rgb.blueComponent)
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ step: Double, digits: Int, suffix: String = "") -> some View {
        LabeledContent {
            HStack {
                Slider(value: value, in: range, step: step)
                Text(String(format: "%.\(digits)f", value.wrappedValue) + suffix)
                    .monospacedDigit()
                    .frame(minWidth: 44, alignment: .trailing)
                    .fixedSize()
            }
        } label: {
            Text(title)
        }
    }

    private func copyCode() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(tuning.values.swiftCode, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

/// Menu item that opens the tuning window.
struct GlassTuningMenuButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Glas-Tuning …") { openWindow(id: GlassTuning.windowID) }
            .keyboardShortcut("g", modifiers: [.command, .option])
    }
}
