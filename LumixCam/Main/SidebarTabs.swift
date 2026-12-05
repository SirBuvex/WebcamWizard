import SwiftUI

/// Tabs of the sidebar (⌘1 … ⌘5 in the menu, in case order). Stored as raw value under
/// `UIKeys.sidebarTab`, e.g. `@AppStorage(UIKeys.sidebarTab) var tab: SidebarTab = .camera`.
/// Raw values never change; an unknown stored value falls back to `defaultTab`.
enum SidebarTab: String, CaseIterable, Identifiable {
    case camera = "kamera"
    case image = "bild"
    case passepartout = "passepartout"
    case freeze = "freeze"
    case effects = "effekte"

    var id: String { rawValue }

    static let defaultTab: SidebarTab = .camera

    var title: String {
        switch self {
        case .camera: "Kamera"
        case .image: "Bild"
        case .passepartout: "Passe-partout"
        case .freeze: "Freeze"
        case .effects: "Effekte"
        }
    }

    var systemImage: String {
        switch self {
        case .camera: "camera"
        case .image: "camera.filters"
        case .passepartout: "rectangle.center.inset.filled"
        case .freeze: "snowflake"
        case .effects: "wand.and.stars"
        }
    }

    /// 1 … 5, for ⌘1 … ⌘5.
    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    var shortcut: AppShortcut? { AppShortcut.sidebarTab(number) }
}

/// Right column of the main window: fixed live header, tab picker, scrolling tab content.
struct Sidebar: View {
    @AppStorage(UIKeys.sidebarTab) private var storedTab: SidebarTab = .defaultTab
    /// Fixed tab instead of the stored one (offscreen render).
    var fixedTab: SidebarTab?

    private var tab: SidebarTab { fixedTab ?? storedTab }

    var body: some View {
        VStack(spacing: 0) {
            SidebarLiveHeader()
            Divider()
            Picker("Bereich", selection: Binding(get: { tab }, set: { storedTab = $0 })) {
                ForEach(SidebarTab.allCases) { t in
                    Text(t.title).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .help(SidebarTab.allCases.map { "\($0.title) \($0.shortcut?.label ?? "")" }.joined(separator: " · "))
            Divider()
            SidebarTabContent(tab: tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Content of one sidebar tab.
struct SidebarTabContent: View {
    let tab: SidebarTab

    var body: some View {
        switch tab {
        case .camera: CameraTab()
        case .image: ImageTab()
        case .passepartout: PassepartoutTab()
        case .freeze: FreezeTab()
        case .effects: EffectsTab()
        }
    }
}

/// Fixed top of the sidebar (does not scroll): status, Freeze/Live, format and passe-partout,
/// effect buttons.
struct SidebarLiveHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SendStatusPill()
                Spacer(minLength: 0)
            }
            FreezeLiveButton(fillsWidth: true)
            HStack(spacing: 10) {
                FormatMenu(fillsWidth: true)
                    .layoutPriority(-1)
                PassepartoutToggle(style: .sidebar)
                    .fixedSize()
                PassepartoutFormatMenu()
            }
            EffectQuickBar(layout: .sidebar)
        }
        .padding(12)
    }
}
