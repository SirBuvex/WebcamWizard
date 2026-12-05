import SwiftUI

// MARK: - Settings keys of the new UI

/// `@AppStorage` keys introduced with the UI rework (1.7), with their defaults. Existing keys keep
/// their names and stay where they are.
enum UIKeys {
    /// Log under the preview (View › Protokoll, ⌥⌘L).
    static let showLog = "showLog"
    static let showLogDefault = false
    /// Selected sidebar tab (raw value of the tab enum of the sidebar).
    static let sidebarTab = "sidebarTab"
    /// Floating HUD shown right now.
    static let hudVisible = "hudVisible"
    static let hudVisibleDefault = false
    /// Show the HUD when the app starts.
    static let hudShowAtLaunch = "hudShowAtLaunch"
    static let hudShowAtLaunchDefault = false
    /// Badge on the Dock icon while a freeze or an effect goes out.
    static let dockBadge = "dockBadge"
    static let dockBadgeDefault = true
    /// Developer mode: shows the glass tuning menu (⌥⌘G) outside of `-designPreview`.
    static let developerMode = "developerMode"
    static let developerModeDefault = false
}

// MARK: - Keyboard shortcuts

/// One keyboard shortcut of the app with the text shown next to buttons and in tooltips.
/// All shortcuts live here; the effect shortcuts come from `LiveEffectKind.shortcutKey` /
/// `triggerKey` (see `effectToggle(_:)` / `effectTrigger(_:)`).
struct AppShortcut {
    let key: KeyEquivalent
    let modifiers: EventModifiers
    /// For display, e.g. "⇧⌘F".
    let label: String

    var keyboardShortcut: KeyboardShortcut { KeyboardShortcut(key, modifiers: modifiers) }

    init(_ key: KeyEquivalent, _ modifiers: EventModifiers, label: String) {
        self.key = key
        self.modifiers = modifiers
        self.label = label
    }

    /// Freeze / back to live.
    static let freeze = AppShortcut("f", [.command, .shift], label: "⇧⌘F")
    /// Passe-partout on/off.
    static let passepartout = AppShortcut("p", [.command, .option], label: "⌥⌘P")
    /// Next / previous passe-partout format ([ ] would collide with ⌥5/⌥6 on German keyboards).
    static let formatNext = AppShortcut(.rightArrow, [.command, .option], label: "⌥⌘→")
    static let formatPrevious = AppShortcut(.leftArrow, [.command, .option], label: "⌥⌘←")
    /// Alignment aid (only while a freeze goes out).
    static let align = AppShortcut("a", [.command, .option], label: "⌥⌘A")
    // The floating HUD has no shortcut on purpose: ⇧⌘H opened the help in Discord, and app
    // shortcuts only work while WebcamWizard is in front anyway. It opens from the menu bar extra.
    /// Log on/off.
    static let log = AppShortcut("l", [.command, .option], label: "⌥⌘L")
    /// All effects off.
    static let effectsAllOff = AppShortcut("0", [.command, .option], label: "⌥⌘0")
    /// Glass tuning panel (developer mode or `-designPreview` only).
    static let glassTuning = AppShortcut("g", [.command, .option], label: "⌥⌘G")

    /// Number of gallery freezes reachable by shortcut.
    static let galleryShortcutCount = 9
    /// Send gallery freeze `n` (1 … 9): ⌃⌘n.
    static func galleryFreeze(_ n: Int) -> AppShortcut? {
        guard (1 ... galleryShortcutCount).contains(n), let c = String(n).first else { return nil }
        return AppShortcut(KeyEquivalent(c), [.command, .control], label: "⌃⌘\(n)")
    }

    /// Sidebar tab `n` (1 … 5: Kamera, Bild, Passe-partout, Freeze, Effekte): ⌘n.
    static func sidebarTab(_ n: Int) -> AppShortcut? {
        guard (1 ... 9).contains(n), let c = String(n).first else { return nil }
        return AppShortcut(KeyEquivalent(c), [.command], label: "⌘\(n)")
    }

    /// Effect on/off (⌥⌘1 …), from `LiveEffectKind.shortcutKey`.
    static func effectToggle(_ kind: LiveEffectKind) -> AppShortcut? {
        kind.shortcutKey.map { AppShortcut(KeyEquivalent($0), [.command, .option], label: kind.shortcutLabel) }
    }

    /// Burst "jetzt auslösen" (⌃⌥⌘1 …), from `LiveEffectKind.triggerKey`.
    static func effectTrigger(_ kind: LiveEffectKind) -> AppShortcut? {
        kind.triggerKey.map { AppShortcut(KeyEquivalent($0), [.command, .option, .control], label: kind.triggerLabel) }
    }
}

extension View {
    /// `keyboardShortcut` with an `AppShortcut` (nil: none).
    func appShortcut(_ shortcut: AppShortcut?) -> some View {
        keyboardShortcut(shortcut?.keyboardShortcut)
    }
}

// MARK: - Display terms

extension LiveEffectKind {
    /// Name shown in the UI ("Hänger" for the fake freeze); `label` stays for the log and old views.
    var displayLabel: String {
        switch self {
        case .freezeFake: "Hänger"
        default: label
        }
    }
}

extension LumixCamShared.CustomSlot {
    /// Name in the UI ("Eigene Kamera A"); the real camera names keep "Preset A" (see `name(_:)`).
    var uiName: String { "Eigene Kamera \(rawValue)" }
    /// Heading of the two custom cameras in the UI.
    static let uiGroupTitle = "Eigene Kameras"
}
