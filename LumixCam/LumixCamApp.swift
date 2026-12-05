import AppKit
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

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        ShutterDisplay.prepareDefaults()
    }

    var body: some Scene {
        WindowGroup("WebcamWizard", id: MainWindowOpener.windowID) {
            if Self.designPreview {
                DesignPreviewRoot()
            } else if let model = AppModelOwner.shared.model {
                MainWindow(model: model)
            }
        }
        .windowResizability(Self.designPreview ? .contentSize : .automatic)
        .commands {
            WebcamWizardCommands(model: AppModelOwner.shared.model)
            OnboardingCommands(model: AppModelOwner.shared.model)
        }

        Window("Glas-Tuning", id: GlassTuning.windowID) {
            GlassTuningPanel()
        }
        .windowResizability(.contentMinSize)
        .defaultPosition(.topTrailing)

        Settings {
            if let model = AppModelOwner.shared.model {
                AppSettingsView()
                    .appEnvironment(model)
            } else {
                // Design preview: no camera model, only the appearance settings.
                AppearanceSettingsView()
            }
        }

        // Only with the real model (not in the design preview).
        MenuBarExtra(isInserted: .constant(!Self.designPreview)) {
            if let model = AppModelOwner.shared.model {
                MenuBarContentView()
                    .appEnvironment(model)
            }
        } label: {
            if let model = AppModelOwner.shared.model {
                MenuBarStatusLabel()
                    .appEnvironment(model)
            } else {
                Image(systemName: MenuBarSymbol.symbolName)
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// Starts the parts that live outside the windows once per app run: the floating HUD (if "beim
/// Start zeigen" is on) and the Dock badge.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let model = AppModelOwner.shared.model else { return }
        HUDPanelController.shared.showAtLaunchIfNeeded(model: model)
        DockBadgeController.shared.start(model: model)
        OnboardingWindowController.shared.showAtLaunchIfNeeded(model: model)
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
