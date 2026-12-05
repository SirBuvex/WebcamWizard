import SwiftUI

/// Entry point: `-renderUI <folder>` renders the UI offscreen (no SwiftUI scenes, no windows on
/// screen, no hardware) and quits; otherwise the normal app.
@main
enum WebcamWizardMain {
    @MainActor
    static func main() {
        if UIRenderHarness.requested {
            UIRenderHarness.run()
        } else {
            LumixCamApp.main()
        }
    }
}

/// Owns the one camera model of the app, so the main window, menu commands, menu bar extra, HUD
/// and settings all share it. Created on first use; never in the design preview (no hardware).
@MainActor
final class AppModelOwner: ObservableObject {
    static let shared = AppModelOwner()

    /// `-designPreview`: shows only the exposure wheel design with sample values (no camera access).
    static let designPreview = CommandLine.arguments.contains("-designPreview")

    private var created: AppModel?

    /// The app's model; nil in the design preview.
    var model: AppModel? {
        guard !Self.designPreview else { return nil }
        if let created { return created }
        let model = AppModel()
        created = model
        return model
    }
}

struct LumixCamApp: App {
    private static let designPreview = AppModelOwner.designPreview

    init() {
        ShutterDisplay.prepareDefaults()
    }

    var body: some Scene {
        WindowGroup("WebcamWizard") {
            if Self.designPreview {
                DesignPreviewRoot()
            } else if let model = AppModelOwner.shared.model {
                MainWindow(model: model)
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

extension View {
    /// Injects the model and its parts as environment objects (main window, settings, HUD,
    /// render harness).
    func appEnvironment(_ model: AppModel) -> some View {
        environmentObject(model)
            .environmentObject(model.installer)
            .environmentObject(model.preview)
            .environmentObject(model.webcam)
            .environmentObject(model.freezes)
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

/// The main window with the app's model (owned by `AppModelOwner`).
private struct MainWindow: View {
    let model: AppModel

    var body: some View {
        ContentView()
            .appEnvironment(model)
    }
}
