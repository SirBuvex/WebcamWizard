import SwiftUI

/// Menu bar commands of the app: "Steuerung", "Effekte", additions to "Darstellung" and the glass
/// tuning item. Every shortcut of the app lives here (see `AppShortcut`); the buttons in the
/// windows only name them in their tooltips.
struct WebcamWizardCommands: Commands {
    /// The app's model; nil in the design preview (no menus that need the camera).
    let model: AppModel?

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            ViewMenuItems()
        }
        if let model {
            CommandMenu("Steuerung") {
                ControlMenuItems(model: model, library: model.freezes)
            }
            CommandMenu("Effekte") {
                EffectsCommandItems()
            }
        }
        CommandGroup(before: .windowList) {
            GlassTuningMenuItems()
        }
    }
}

/// Menu "Steuerung": Freeze/Live, passe-partout, gallery freezes, alignment aid, HUD.
struct ControlMenuItems: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: FreezeLibrary
    @ObservedObject var aid = AlignmentAidController.shared
    @ObservedObject var hud = HUDPanelController.shared

    var body: some View {
        Button(model.freezeActive ? "Zurück zu Live" : "Freeze") { model.toggleFreeze() }
            .appShortcut(.freeze)
        Divider()
        Toggle("Passe-partout", isOn: $model.passepartout)
            .appShortcut(.passepartout)
        Button("Nächstes Passe-partout-Format") { model.stepPassepartoutFormat(by: 1) }
            .appShortcut(.formatNext)
        Button("Voriges Passe-partout-Format") { model.stepPassepartoutFormat(by: -1) }
            .appShortcut(.formatPrevious)
        Divider()
        Section("Galerie-Freeze senden") {
            if library.items.isEmpty {
                Button("Galerie ist leer") {}
                    .disabled(true)
            }
            // Same order and numbers as the gallery strip.
            ForEach(Array(library.items.prefix(AppShortcut.galleryShortcutCount).enumerated()), id: \.element.id) { index, item in
                Button(item.name) { model.sendFreeze(item) }
                    .appShortcut(.galleryFreeze(index + 1))
            }
        }
        Divider()
        Toggle(aid.freezeActive ? "Ausrichthilfe (nur Vorschau)" : "Ausrichthilfe (nur während eines Freeze)", isOn: $aid.shown)
            .appShortcut(.align)
            .disabled(!aid.freezeActive)
        Button(hud.isVisible ? "Schwebende Steuerung (HUD) ausblenden" : "Schwebende Steuerung (HUD) zeigen") {
            hud.toggle(model: model)
        }
        .appShortcut(.hud)
    }
}

/// Additions to the menu "Darstellung": log, sidebar tabs, appearance.
struct ViewMenuItems: View {
    @AppStorage(UIKeys.showLog) private var showLog = UIKeys.showLogDefault
    @AppStorage(UIKeys.sidebarTab) private var tab: SidebarTab = .defaultTab

    var body: some View {
        Toggle("Protokoll", isOn: $showLog)
            .appShortcut(.log)
        Divider()
        ForEach(SidebarTab.allCases) { t in
            Toggle(t.title, isOn: Binding(get: { tab == t }, set: { _ in tab = t }))
                .appShortcut(t.shortcut)
        }
        Divider()
        Menu("Erscheinungsbild") {
            AppearancePicker()
                .pickerStyle(.inline)
                .labelsHidden()
        }
    }
}

/// "Glas-Tuning …" (⌥⌘G), only in the design preview or with the developer mode on.
struct GlassTuningMenuItems: View {
    @AppStorage(UIKeys.developerMode) private var developerMode = UIKeys.developerModeDefault

    var body: some View {
        if AppModelOwner.designPreview || developerMode {
            GlassTuningMenuButton()
            Divider()
        }
    }
}
