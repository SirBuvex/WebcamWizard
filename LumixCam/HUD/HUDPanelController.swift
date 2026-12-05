import AppKit
import Combine
import SwiftUI

/// Floating HUD panel: stays above other apps' windows, on all Spaces and next to full-screen
/// apps, and never activates the app – a click in the HUD leaves Discord/Zoom in front.
final class HUDPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        animationBehavior = .utilityWindow
        title = "WebcamWizard HUD"
    }

    // Borderless windows cannot become key by default; text input would need it. With
    // `becomesKeyOnlyIfNeeded` plain buttons never make it key (no keystrokes taken from the call).
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosting view whose controls react to the first click, even while another app is active.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows and hides the floating HUD (menu bar extra, menu „Steuerung“; no shortcut). The state lives in `UIKeys.hudVisible`, so menu
/// items with `@AppStorage(UIKeys.hudVisible)` show it too.
@MainActor
final class HUDPanelController: ObservableObject {
    static let shared = HUDPanelController()

    /// Name of the saved panel position.
    static let frameAutosaveName = "WebcamWizardHUD"

    /// The HUD is on screen.
    @Published private(set) var isVisible = false

    private var panel: HUDPanel?
    private weak var model: AppModel?

    private init() {}

    /// Shows the HUD (creates the panel on first use).
    func show(model: AppModel) {
        let panel = panel(for: model)
        panel.orderFrontRegardless()
        setVisible(true)
    }

    /// Hides the HUD.
    func hide() {
        panel?.orderOut(nil)
        setVisible(false)
    }

    /// Shows or hides the HUD.
    func toggle(model: AppModel) {
        if isVisible { hide() } else { show(model: model) }
    }

    /// At app start: shows the HUD if "HUD beim Start zeigen" is on, else records it as hidden.
    func showAtLaunchIfNeeded(model: AppModel) {
        let defaults = UserDefaults.standard
        let atLaunch = defaults.object(forKey: UIKeys.hudShowAtLaunch) as? Bool ?? UIKeys.hudShowAtLaunchDefault
        if atLaunch { show(model: model) } else { setVisible(false) }
    }

    private func setVisible(_ visible: Bool) {
        isVisible = visible
        UserDefaults.standard.set(visible, forKey: UIKeys.hudVisible)
    }

    private func panel(for model: AppModel) -> HUDPanel {
        if let panel, self.model === model { return panel }
        panel?.orderOut(nil)
        self.model = model

        let root = HUDView(onClose: { [weak self] in self?.hide() })
            .appEnvironment(model)
            // Keep the panel as large as the content (gallery, effect rows change its height).
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                self?.fit(to: size)
            }
        let hosting = FirstMouseHostingView(rootView: AnyView(root))
        hosting.sizingOptions = []
        let size = hosting.fittingSize
        let panel = HUDPanel(contentRect: NSRect(origin: .zero, size: size))
        panel.contentView = hosting
        if !panel.setFrameUsingName(Self.frameAutosaveName) {
            panel.setFrameOrigin(Self.defaultOrigin(for: size))
        }
        panel.setFrameAutosaveName(Self.frameAutosaveName)
        self.panel = panel
        fit(to: size)
        keepOnScreen(panel)
        return panel
    }

    /// Resizes the panel to the content's size, keeping its top-left corner.
    private func fit(to size: CGSize) {
        guard let panel, size.width > 0, size.height > 0, panel.frame.size != size else { return }
        let top = panel.frame.maxY
        panel.setFrame(NSRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    /// Top right of the main screen, below the menu bar.
    private static func defaultOrigin(for size: CGSize) -> CGPoint {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: visible.maxX - size.width - 20, y: visible.maxY - size.height - 20)
    }

    /// Moves a saved position back on screen (e.g. after a display was disconnected).
    private func keepOnScreen(_ panel: NSPanel) {
        let frame = panel.frame
        guard !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) else { return }
        panel.setFrameOrigin(Self.defaultOrigin(for: frame.size))
    }
}
