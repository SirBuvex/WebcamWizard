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
        keepOnScreen(panel)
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
        Self.discardSavedFrameIfOffScreen()
        let defaults = UserDefaults.standard
        let atLaunch = defaults.object(forKey: UIKeys.hudShowAtLaunch) as? Bool ?? UIKeys.hudShowAtLaunchDefault
        if atLaunch { show(model: model) } else { setVisible(false) }
    }

    private func setVisible(_ visible: Bool) {
        isVisible = visible
        UserDefaults.standard.set(visible, forKey: UIKeys.hudVisible)
    }

    /// Puts the HUD back to its default place (top right below the menu bar) and shows it.
    func resetPosition(model: AppModel) {
        if let panel {
            panel.setFrameOrigin(Self.defaultOrigin(for: panel.frame.size))
            keepOnScreen(panel)
        } else {
            NSWindow.removeFrame(usingName: Self.frameAutosaveName)
        }
        show(model: model)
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
        // Before the first layout `fittingSize` can be zero; the default place was then computed for
        // width 0 and the HUD grew past the right screen edge (1.7.0). Use the known width instead.
        let fitting = hosting.fittingSize
        let size = CGSize(width: fitting.width > 0 ? fitting.width : HUDMetrics.width,
                          height: fitting.height > 0 ? fitting.height : 240)
        let panel = HUDPanel(contentRect: NSRect(origin: .zero, size: size))
        panel.contentView = hosting
        // A saved position counts only if the HUD (at its current size, same top-left corner) is
        // fully visible on a screen that exists now; otherwise (other display setup, a position
        // saved by an older version) it starts at the default place. The autosave then stores the
        // corrected position, so a broken one is fixed at the next start.
        if panel.setFrameUsingName(Self.frameAutosaveName) {
            let saved = panel.frame
            let rect = NSRect(x: saved.minX, y: saved.maxY - size.height, width: size.width, height: size.height)
            if !Self.isFullyVisible(rect) {
                panel.setFrame(NSRect(origin: Self.defaultOrigin(for: size), size: size), display: false)
            }
        } else {
            panel.setFrameOrigin(Self.defaultOrigin(for: size))
        }
        panel.setFrameAutosaveName(Self.frameAutosaveName)
        self.panel = panel
        fit(to: size)
        keepOnScreen(panel)
        observeScreens()
        return panel
    }

    private var screenObserver: NSObjectProtocol?

    /// Displays added, removed or rearranged: pull the HUD back into view.
    private func observeScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel else { return }
                self.keepOnScreen(panel)
            }
        }
    }

    /// Resizes the panel to the content's size, keeping its top-left corner, and keeps it on screen
    /// (a wider or taller HUD must not grow past the screen edge).
    private func fit(to size: CGSize) {
        guard let panel, size.width > 0, size.height > 0, panel.frame.size != size else { return }
        let top = panel.frame.maxY
        panel.setFrame(NSRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        keepOnScreen(panel)
    }

    /// Distance to the screen edges (default place and clamping).
    private static let margin: CGFloat = 20
    /// Smallest distance to the screen edges when clamping a position the user chose.
    private static let clampMargin: CGFloat = 8

    /// Top right of the screen, 20 pt below the menu bar and from the right edge.
    private static func defaultOrigin(for size: CGSize) -> CGPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: max(visible.minX + margin, visible.maxX - size.width - margin),
                       y: visible.maxY - size.height - margin)
    }

    /// At start, also with the HUD hidden: forgets a saved position that is not fully visible on a
    /// screen that exists now (e.g. the one saved by 1.7.0 past the right edge), so the next "zeigen"
    /// starts at the default place.
    private static func discardSavedFrameIfOffScreen() {
        guard let saved = UserDefaults.standard.string(forKey: "NSWindow Frame \(frameAutosaveName)") else { return }
        // Format: "x y w h screenX screenY screenW screenH".
        let numbers = saved.split(separator: " ").compactMap { Double($0) }
        guard numbers.count >= 4 else { return }
        let rect = NSRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        if !isFullyVisible(rect) { NSWindow.removeFrame(usingName: frameAutosaveName) }
    }

    /// The rect lies completely within the visible area of one screen.
    private static func isFullyVisible(_ rect: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.contains(rect) }
    }

    /// Screen showing the largest part of the rect (nil: none).
    private static func screen(for rect: NSRect) -> NSScreen? {
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for screen in NSScreen.screens {
            let part = screen.visibleFrame.intersection(rect)
            guard !part.isNull else { continue }
            let area = part.width * part.height
            if area > bestArea {
                best = screen
                bestArea = area
            }
        }
        return best
    }

    /// Clamps the panel completely into the visible area (without menu bar and Dock) of the screen
    /// it is mostly on; off every screen it goes to the default place. Too large for the screen:
    /// the top-left corner stays visible (close button and status).
    private func keepOnScreen(_ panel: NSPanel) {
        let frame = panel.frame
        guard let screen = Self.screen(for: frame) else {
            panel.setFrameOrigin(Self.defaultOrigin(for: frame.size))
            return
        }
        let area = screen.visibleFrame.insetBy(dx: Self.clampMargin, dy: Self.clampMargin)
        let x = max(area.minX, min(frame.minX, area.maxX - frame.width))
        let y = min(area.maxY - frame.height, max(area.minY, frame.minY))
        let origin = CGPoint(x: x.rounded(), y: y.rounded())
        if origin != frame.origin { panel.setFrameOrigin(origin) }
    }
}
