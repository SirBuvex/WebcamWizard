import AppKit
import SwiftUI

/// App-wide light/dark choice. "system" follows the macOS setting.
enum AppearanceSetting: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Hell"
        case .dark: return "Dunkel"
        }
    }

    /// Applied through NSApp.appearance rather than .preferredColorScheme: that also covers
    /// the Settings window and menus, and switching back to "System" reliably follows macOS again.
    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Picker used both in the Settings window and in the "Darstellung" menu.
struct AppearancePicker: View {
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.system

    var body: some View {
        Picker("Erscheinungsbild", selection: $appearance) {
            ForEach(AppearanceSetting.allCases) { Text($0.label).tag($0) }
        }
        .onChange(of: appearance, initial: true) { _, new in new.apply() }
    }
}

/// Shutter display: time (1/50) or angle (180°) at a given frame rate. The GH7 reports no
/// readable video frame rate over USB (see lumix-probe LUMIX_MOVCONFIG), so "Automatisch"
/// derives it from shutter angle and time when the camera reports both, otherwise it uses the
/// last derived value or 25 fps. The live-view transfer rate is deliberately not used: it
/// depends on USB and JPEG size, not on the recording frame rate.
enum ShutterDisplay {
    static let angleKey = "shutterAsAngle"
    static let fpsKey = "shutterAngleFPS"
    /// Automatic frame rate. Default for new installs; users who already picked a rate keep it.
    static let autoKey = "shutterAngleFPSAuto"
    /// Frame rate derived from the connected camera right now (0 = none). Written by AppModel.
    static let derivedKey = "shutterAngleFPSDerived"
    /// Last frame rate derived from the camera, kept across launches (0 = never).
    static let lastDerivedKey = "shutterAngleFPSLastDerived"
    static let fallbackFPS = 25.0
    static let fpsChoices: [Double] = [23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 100, 120]

    static func fpsLabel(_ fps: Double) -> String {
        fps == fps.rounded() ? "\(Int(fps)) fps" : String(format: "%g fps", fps)
    }

    /// Call once at launch: turns "Automatisch" on only if no manual rate was ever stored,
    /// and clears the "derived now" value left over from the previous run.
    static func prepareDefaults(_ defaults: UserDefaults = .standard) {
        if defaults.object(forKey: autoKey) == nil {
            defaults.set(defaults.object(forKey: fpsKey) == nil, forKey: autoKey)
        }
        defaults.removeObject(forKey: derivedKey)
        if !fpsChoices.contains(defaults.double(forKey: lastDerivedKey)) { defaults.removeObject(forKey: lastDerivedKey) }
    }

    enum Source {
        case manual, derived, lastDerived, standard

        var label: String {
            switch self {
            case .manual: return "manuell"
            case .derived: return "abgeleitet aus Winkel und Zeit der Kamera"
            case .lastDerived: return "zuletzt von der Kamera abgeleitet"
            case .standard: return "Standard"
            }
        }
    }

    /// Frame rate used for angle display and where it comes from.
    static func resolve(auto: Bool, manual: Double, derived: Double?, lastDerived: Double) -> (fps: Double, source: Source) {
        guard auto else { return (manual, .manual) }
        if let derived, derived > 0 { return (derived, .derived) }
        if lastDerived > 0 { return (lastDerived, .lastDerived) }
        return (fallbackFPS, .standard)
    }
}

struct ShutterDisplaySettings: View {
    @AppStorage(ShutterDisplay.angleKey) private var asAngle = false
    @AppStorage(ShutterDisplay.fpsKey) private var fps = ShutterDisplay.fallbackFPS
    @AppStorage(ShutterDisplay.autoKey) private var auto = true
    @AppStorage(ShutterDisplay.derivedKey) private var derived = 0.0
    @AppStorage(ShutterDisplay.lastDerivedKey) private var lastDerived = 0.0

    /// nil = Automatisch.
    private var selection: Binding<Double?> {
        Binding(get: { auto ? nil : fps },
                set: { new in
                    if let new { fps = new; auto = false } else { auto = true }
                })
    }

    var body: some View {
        let current = ShutterDisplay.resolve(auto: auto, manual: fps, derived: derived, lastDerived: lastDerived)
        Toggle("Verschlusszeit als Winkel (°)", isOn: $asAngle)
        Picker("Bildfrequenz für Winkel", selection: selection) {
            Text("Automatisch").tag(Double?.none)
            Divider()
            ForEach(ShutterDisplay.fpsChoices, id: \.self) { Text(ShutterDisplay.fpsLabel($0)).tag(Double?.some($0)) }
        }
        .disabled(!asAngle)
        if auto {
            Text("Gilt gerade: \(ShutterDisplay.fpsLabel(current.fps)) (\(current.source.label))")
                .font(.caption)
                .foregroundStyle(asAngle ? .primary : .secondary)
        }
        Text("Winkel = Verschlusszeit × Bildfrequenz × 360°. Die Kamera meldet ihre Aufnahme-Bildfrequenz per USB nicht direkt. „Automatisch“ leitet sie aus Verschlusswinkel und -zeit ab, sobald die Kamera beides meldet (Kreativ-Video mit Winkelanzeige), sonst gilt der zuletzt abgeleitete Wert oder 25 fps. Die Live-Bild-Rate über USB hat mit der Aufnahme-Bildfrequenz nichts zu tun.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct AppearanceSettingsView: View {
    var body: some View {
        Form {
            AppearancePicker()
                .pickerStyle(.radioGroup)
            Section("Verschluss") {
                ShutterDisplaySettings()
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }
}
