import AppKit
import SwiftUI

/// Content of the `MenuBarExtra` (style `.window`): the HUD controls, then rows for the HUD, the
/// main window, the settings and quitting.
///
///     MenuBarExtra {
///         MenuBarContentView().appEnvironment(model)
///     } label: {
///         MenuBarStatusLabel().appEnvironment(model)
///     }
///     .menuBarExtraStyle(.window)
struct MenuBarContentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var hud = HUDPanelController.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HUDContent()
                .padding([.horizontal, .top], HUDMetrics.padding)
            Divider().padding(.horizontal, 6)
            VStack(spacing: 0) {
                MenuRowButton(hud.isVisible ? "Schwebende Steuerung ausblenden" : "Schwebende Steuerung zeigen",
                              systemImage: hud.isVisible ? "rectangle.on.rectangle.slash" : "rectangle.on.rectangle") {
                    hud.toggle(model: model)
                }
                .help("Schwebendes Bedienfeld (HUD) über allen Fenstern, auch über Discord/Zoom im Vollbild")
                MenuRowButton("Schwebende Steuerung zurücksetzen", systemImage: "arrow.up.right.square") {
                    hud.resetPosition(model: model)
                }
                .help("Setzt die schwebende Steuerung oben rechts auf den Bildschirm und zeigt sie")
                MenuRowButton("WebcamWizard öffnen", systemImage: "macwindow") {
                    MainWindowOpener.open(openWindow: openWindow)
                }
                MenuRowButton("Einstellungen …", systemImage: "gearshape", shortcut: "⌘,") {
                    NSApp.activate()
                    openSettings()
                }
                Divider().padding(.horizontal, 6).padding(.vertical, 3)
                MenuRowButton("Beenden", systemImage: "power", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
                .help("WebcamWizard beenden – die virtuelle Kamera zeigt dann kein Bild mehr")
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .frame(width: HUDMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Row of the menu bar extra that looks like a menu item: symbol, title, shortcut, highlight on
/// hover.
struct MenuRowButton: View {
    let title: String
    let systemImage: String
    var shortcut: String?
    let action: () -> Void

    @State private var hovering = false

    init(_ title: String, systemImage: String, shortcut: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .frame(width: 18)
                    .foregroundStyle(hovering ? Color.white : Color.secondary)
                Text(title)
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(hovering ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(hovering ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Brings the main window to the front, from the menu bar extra or the HUD.
@MainActor
enum MainWindowOpener {
    /// Scene ID the main `WindowGroup` should get (`WindowGroup("WebcamWizard", id: MainWindowOpener.windowID)`),
    /// so a closed main window can be opened again.
    static let windowID = "main"

    /// Activates the app and orders an existing main window front (also a minimized one). If none
    /// exists (closed), opens a new one through `openWindow` (needs `windowID` on the WindowGroup).
    static func open(openWindow: OpenWindowAction?) {
        NSApp.activate()
        if let window = existingMainWindow() {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: windowID)
        }
    }

    /// A normal window of the app: not the HUD or another panel, not the menu bar extra, not the
    /// settings or glass tuning window; visible or minimized (a closed one does not count).
    static func existingMainWindow() -> NSWindow? {
        NSApp.windows.first { window in
            let id = window.identifier?.rawValue ?? ""
            return !(window is NSPanel)
                && window.canBecomeMain
                && window.styleMask.contains(.titled)
                && (window.isVisible || window.isMiniaturized)
                && !id.localizedCaseInsensitiveContains("settings")
                && !id.hasPrefix(GlassTuning.windowID)
        }
    }
}
