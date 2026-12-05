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

/// Shutter display: time (1/50) or angle (180°) at a given frame rate. Video frame rate
/// cannot be read or set over USB on the GH7, so the user enters it here.
enum ShutterDisplay {
    static let angleKey = "shutterAsAngle"
    static let fpsKey = "shutterAngleFPS"
    static let fpsChoices: [Double] = [23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 100, 120]

    static func fpsLabel(_ fps: Double) -> String {
        fps == fps.rounded() ? "\(Int(fps)) fps" : String(format: "%g fps", fps)
    }
}

struct ShutterDisplaySettings: View {
    @AppStorage(ShutterDisplay.angleKey) private var asAngle = false
    @AppStorage(ShutterDisplay.fpsKey) private var fps = 25.0

    var body: some View {
        Toggle("Verschlusszeit als Winkel (°)", isOn: $asAngle)
        Picker("Bildfrequenz für Winkel", selection: $fps) {
            ForEach(ShutterDisplay.fpsChoices, id: \.self) { Text(ShutterDisplay.fpsLabel($0)).tag($0) }
        }
        .disabled(!asAngle)
        Text("Winkel = Verschlusszeit × Bildfrequenz × 360°. Die Bildfrequenz der Kamera lässt sich per USB nicht auslesen – bitte passend zur Kamera einstellen.")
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
