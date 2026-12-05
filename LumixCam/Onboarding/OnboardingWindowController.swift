import AppKit
import SwiftUI

/// Shows "Funktionen vorstellen" in its own window.
///
/// Own window instead of a sheet: a sheet would hang on the main window (which may be closed when
/// the app is used from the menu bar) and lock it while open. The window is not modal: the
/// camera, the virtual camera and the main window keep running and stay usable; it can be moved
/// aside or closed at any time (Esc, ⌘W, Überspringen). Closing counts as seen.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private var window: NSWindow?

    /// At launch: once on the first start and once after an update with a new main feature.
    func showAtLaunchIfNeeded(model: AppModel) {
        guard OnboardingKeys.shouldShowAtLaunch() else { return }
        let mode = OnboardingKeys.mode()
        // Let the main window come up first; the tour then opens over it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.show(model: model, mode: mode)
        }
    }

    /// Hilfe › Funktionen vorstellen …
    func show(model: AppModel, mode: OnboardingMode = .tour) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let state = OnboardingState(mode: mode)
        let window = OnboardingWindow(contentRect: NSRect(origin: .zero, size: OnboardingMetrics.size),
                                      styleMask: [.titled, .closable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
        window.state = state
        window.title = OnboardingPage.welcome.title(mode)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenNone)
        window.delegate = self
        let root = OnboardingView(state: state) { [weak window] in window?.performClose(nil) }
            .appEnvironment(model)
        window.contentViewController = NSHostingController(rootView: root)
        window.setContentSize(OnboardingMetrics.size)
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        OnboardingKeys.markSeen()
        window = nil
    }
}

/// Tour window: ← / → turn the pages, Esc closes.
private final class OnboardingWindow: NSWindow {
    var state: OnboardingState?

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        switch (event.keyCode, plain) {
        case (124, true): state?.next() // →
        case (123, true): state?.previous() // ←
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

/// Help menu: "Funktionen vorstellen …".
struct OnboardingCommands: Commands {
    let model: AppModel?

    var body: some Commands {
        CommandGroup(before: .help) {
            if let model {
                Button("Funktionen vorstellen …") {
                    OnboardingWindowController.shared.show(model: model)
                }
                Divider()
            }
        }
    }
}
