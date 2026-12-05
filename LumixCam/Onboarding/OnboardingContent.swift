import SwiftUI

// MARK: - When the tour shows

/// Settings keys and the rule for when "Funktionen vorstellen" opens by itself.
///
/// It opens once on the first start and once after an update that raises `featureVersion`
/// (a release with a new main feature). Closing the window in any way counts as seen. Users who
/// tick "Nach Updates nicht mehr zeigen" only get it from Hilfe › Funktionen vorstellen … again.
enum OnboardingKeys {
    /// Feature version of the tour the user has seen last ("" = never).
    static let seenVersion = "onboardingSeenVersion"
    /// "Nach Updates nicht mehr zeigen".
    static let autoShowDisabled = "onboardingAutoShowDisabled"

    /// Raise this (and only this) when a release brings a new main feature worth showing again.
    /// 1.7: new window, menu bar control and floating controls; nobody has seen a tour before.
    static let featureVersion = "1.7"

    /// Keys an earlier version of the app wrote on a user change: present means "update". Only the
    /// persistent domain counts (registered defaults are not a sign of an earlier version).
    private static let earlierKeys = ["outputAspect", "fill16x9", "mirror", "passepartout", "passepartoutFormat",
                                      "freezeMode", "freezeTransitionKind", "lutPath", SettingsTab.storageKey, UIKeys.sidebarTab]

    static func shouldShowAtLaunch(_ defaults: UserDefaults = .standard) -> Bool {
        if defaults.bool(forKey: autoShowDisabled) { return false }
        let seen = defaults.string(forKey: seenVersion) ?? ""
        return seen.compare(featureVersion, options: .numeric) == .orderedAscending
    }

    static func markSeen(_ defaults: UserDefaults = .standard) {
        defaults.set(featureVersion, forKey: seenVersion)
    }

    /// First start (no tour seen and no settings of an earlier version) or update.
    static func mode(_ defaults: UserDefaults = .standard) -> OnboardingMode {
        if defaults.string(forKey: seenVersion) != nil { return .tour }
        let stored = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        return earlierKeys.contains { stored[$0] != nil } ? .whatsNew : .firstStart
    }
}

/// Why the tour is on screen; only the welcome page reads differently.
enum OnboardingMode {
    /// First start of the app.
    case firstStart
    /// First start after an update with a new main feature.
    case whatsNew
    /// Opened from the Help menu.
    case tour
}

// MARK: - Pages

/// One page of the tour.
enum OnboardingPage: Int, CaseIterable, Identifiable {
    case welcome, formats, freeze, effects, inCall, setup

    var id: Int { rawValue }

    /// Shown as "Neu in 1.7" in the update mode.
    var isNewInFeatureVersion: Bool { self == .inCall }

    func title(_ mode: OnboardingMode) -> String {
        switch self {
        case .welcome: mode == .whatsNew ? "Neu in WebcamWizard \(OnboardingKeys.featureVersion)" : "Willkommen bei WebcamWizard"
        case .formats: "Formate und Passe-partout"
        case .freeze: "Freeze und Galerie"
        case .effects: "Effekte"
        case .inCall: "Steuerung im Call"
        case .setup: "Bereit für den Call"
        }
    }

    func subtitle(_ mode: OnboardingMode) -> String {
        switch self {
        case .welcome:
            mode == .whatsNew
                ? "Neue Oberfläche, Steuerung in der Menüleiste und mehr – hier ein kurzer Überblick."
                : "Deine unterstützte Lumix-DSLM wird zur Webcam und auch reguläre Webcams erhalten neue Effekte und Funktionen „\(LumixCamShared.deviceName)“ – für Zoom, Teams, Discord und Co."
        case .formats: "Bestimme, in welchem Seitenverhältnis die Webcam im Call ankommt, und sorge mit schwarzen einanimierten Balken für dramatische Effekte."
        case .freeze: "Friere dein aktuelles Kamerabild ein oder spiele ein Loop ab um unbemerkt aus dem Bild zu verschwinden."
        case .effects: "Simuliere eine schlechte Internetverbindung und hab Spaß mit deinen Freunden."
        case .inCall: "Bedienen, ohne das Call-Fenster zu verlassen."
        case .setup: "So kommt dein Bild in die Videocall-App."
        }
    }

    var points: [OnboardingPoint] {
        switch self {
        case .welcome:
            [
                OnboardingPoint("camera", "Lumix per USB (PC-Tether) oder eine Webcam als Quelle"),
                OnboardingPoint("video", "Im Call die Kamera „\(LumixCamShared.deviceName) …“ wählen"),
                OnboardingPoint("sparkles", "Freeze, Formate und Effekte – live, der Call läuft weiter"),
            ]
        case .formats:
            [
                OnboardingPoint("rectangle.ratio.16.to.9", "Kameraformat wählen, dazu „Eigene Kamera A/B“ mit freiem Seitenverhältnis"),
                OnboardingPoint("rectangle.center.inset.filled", "Passe-partout: Balken in deiner Farbe, mit Übergang",
                                shortcut: AppShortcut.passepartout.label),
                OnboardingPoint("arrow.left.arrow.right", "Format wechseln",
                                shortcut: "\(AppShortcut.formatPrevious.label) \(AppShortcut.formatNext.label)"),
            ]
        case .freeze:
            [
                OnboardingPoint("pause.circle", "Freeze und zurück zu Live, mit Übergang", shortcut: AppShortcut.freeze.label),
                OnboardingPoint("square.stack", "Jeder Freeze landet in der Galerie – ein Klick sendet ihn erneut",
                                shortcut: "⌃⌘1–9"),
                OnboardingPoint("viewfinder", "Ausrichthilfe: vor „Zurück zu Live“ wieder genau in Position",
                                shortcut: AppShortcut.align.label),
            ]
        case .effects:
            [
                OnboardingPoint("tv", "Dauereffekte wie Glitch, VHS oder Niedrige Bitrate", shortcut: "⌥⌘1–7"),
                OnboardingPoint("antenna.radiowaves.left.and.right.slash", "„Schlechte Verbindung“: einzelne Aussetzer auf Knopfdruck"),
                OnboardingPoint("xmark.octagon", "Notschalter: alle Effekte sofort aus", shortcut: AppShortcut.effectsAllOff.label),
            ]
        case .inCall:
            [
                OnboardingPoint("camera.aperture", "Menüleisten-Symbol: Status, Freeze, Galerie und Effekte mit einem Klick"),
                OnboardingPoint("rectangle.on.rectangle", "Schwebende Steuerung über allen Fenstern – auch neben Calls im Vollbild"),
                OnboardingPoint("menubar.rectangle", "Alle Befehle und Kürzel in den Menüs „Steuerung“ und „Effekte“"),
            ]
        case .setup:
            []
        }
    }

    /// The page as one sentence for VoiceOver (title, subtitle, points).
    func accessibilitySummary(_ mode: OnboardingMode) -> String {
        ([title(mode), subtitle(mode)] + points.map(\.accessibilityText)).joined(separator: ". ")
    }
}

/// One line on a page: symbol, text, optional shortcut.
struct OnboardingPoint: Identifiable {
    let symbol: String
    let text: String
    var shortcut: String?

    var id: String { text }

    init(_ symbol: String, _ text: String, shortcut: String? = nil) {
        self.symbol = symbol
        self.text = text
        self.shortcut = shortcut
    }

    var accessibilityText: String {
        shortcut.map { "\(text), Kurzbefehl \($0)" } ?? text
    }
}

// MARK: - Page state

/// Current page of the tour; shared by the window (arrow keys) and the view.
@MainActor
final class OnboardingState: ObservableObject {
    @Published private(set) var page: OnboardingPage = .welcome
    /// +1 forward, -1 back: direction of the page transition.
    @Published private(set) var direction = 1
    let mode: OnboardingMode

    init(mode: OnboardingMode, page: OnboardingPage = .welcome) {
        self.mode = mode
        self.page = page
    }

    var isFirst: Bool { page == OnboardingPage.allCases.first }
    var isLast: Bool { page == OnboardingPage.allCases.last }

    func go(to target: OnboardingPage) {
        guard target != page else { return }
        direction = target.rawValue > page.rawValue ? 1 : -1
        page = target
    }

    func next() {
        if let target = OnboardingPage(rawValue: page.rawValue + 1) { go(to: target) }
    }

    func previous() {
        if let target = OnboardingPage(rawValue: page.rawValue - 1) { go(to: target) }
    }
}

// MARK: - Still pictures

private struct OnboardingStillKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// No loops and no entrance animations (offscreen renders). "Bewegung reduzieren" does the
    /// same on its own.
    var onboardingStill: Bool {
        get { self[OnboardingStillKey.self] }
        set { self[OnboardingStillKey.self] = newValue }
    }
}
