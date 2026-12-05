import SwiftUI

@main
struct LumixCamApp: App {
    /// `-designPreview`: shows only the exposure wheel design with sample values (no camera access).
    private static let designPreview = CommandLine.arguments.contains("-designPreview")

    init() {
        ShutterDisplay.prepareDefaults()
    }

    var body: some Scene {
        WindowGroup("WebcamWizard") {
            if Self.designPreview {
                DesignPreviewRoot()
            } else {
                MainWindow()
            }
        }
        .windowResizability(Self.designPreview ? .contentSize : .automatic)
        .commands {
            CommandGroup(after: .toolbar) {
                Menu("Erscheinungsbild") {
                    AppearancePicker()
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
                AlignmentAidMenuItem()
            }
            CommandMenu("Effekte") {
                EffectsMenuItems()
            }
            CommandGroup(before: .windowList) {
                GlassTuningMenuButton()
                Divider()
            }
        }

        Window("Glas-Tuning", id: GlassTuning.windowID) {
            GlassTuningPanel()
        }
        .windowResizability(.contentMinSize)
        .defaultPosition(.topTrailing)

        Settings {
            AppearanceSettingsView()
        }
    }
}

/// Design preview window; opens the glass tuning panel next to it.
private struct DesignPreviewRoot: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ExposureDesignPreview()
            .onAppear { openWindow(id: GlassTuning.windowID) }
    }
}

/// Owns the camera model so it is only created for the real app window.
private struct MainWindow: View {
    @StateObject private var model = AppModel()

    var body: some View {
        ContentView()
            .environmentObject(model)
            .environmentObject(model.installer)
            .environmentObject(model.preview)
            .environmentObject(model.webcam)
            .environmentObject(model.freezes)
    }
}
