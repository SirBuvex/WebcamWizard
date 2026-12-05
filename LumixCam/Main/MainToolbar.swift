import SwiftUI

/// Key of the selected tab of the settings window (string raw value, e.g. "ausgabe").
enum SettingsTabKey {
    static let key = "settingsTab"
    static let source = "quelle"
    static let output = "ausgabe"
    static let virtualCamera = "virtuelleKamera"
    static let appearance = "erscheinungsbild"
}

/// Toolbar of the main window: source, format, passe-partout, Freeze/Live, effects, exposure and
/// the send status. No keyboard shortcuts here (they live in the menus); the tooltips name them.
struct MainToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            SourceMenu()
        }
        ToolbarItem(placement: .principal) {
            SendStatusPill()
        }
        ToolbarItemGroup(placement: .primaryAction) {
            FormatMenu()
            PassepartoutToggle(style: .toolbar)
            FreezeLiveButton(size: .compact, showsShortcut: false)
            EffectsToolbarMenu()
            ExposureToolbarButton()
        }
    }
}

/// The toolbar's content as a plain row (for the offscreen render, where the window toolbar is
/// not drawn).
struct MainToolbarRow: View {
    var body: some View {
        HStack(spacing: 10) {
            SourceMenu().fixedSize()
            Spacer(minLength: 8)
            SendStatusPill()
            Spacer(minLength: 8)
            FormatMenu().fixedSize()
            PassepartoutToggle(style: .toolbar)
            FreezeLiveButton(size: .compact, showsShortcut: false)
            EffectsToolbarMenu().fixedSize()
            ExposureToolbarButton()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

// MARK: - Source

/// Source picker (Lumix / webcams) and "Neu verbinden".
struct SourceMenu: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var webcam: WebcamController

    var body: some View {
        Menu {
            Picker("Quelle", selection: Binding(get: { model.source }, set: { model.selectSource($0) })) {
                Text("Lumix (USB, PC-Tether)").tag(VideoSource.lumix)
                if !webcam.devices.isEmpty || model.source.webcamID != nil {
                    Section("Webcams") {
                        ForEach(webcam.devices) { d in Text(d.name).tag(VideoSource.webcam(d.id)) }
                        if let id = model.source.webcamID, !webcam.devices.contains(where: { $0.id == id }) {
                            Text("Getrennte Webcam").tag(VideoSource.webcam(id))
                        }
                    }
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button {
                model.reconnect()
            } label: {
                Label("Lumix neu verbinden", systemImage: "arrow.triangle.2.circlepath")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.source == .lumix ? "camera" : "web.camera")
                Text(model.sourceName).lineLimit(1)
                if model.source == .lumix, model.cameraName == nil || model.connectionProblem != nil {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
        }
        .help(sourceHelp)
    }

    private var sourceHelp: String {
        var text = "Quelle: \(model.sourceName)."
        if model.source == .lumix {
            if model.cameraName == nil { text += " Keine Kamera verbunden." }
            if let problem = model.connectionProblem { text += " \(problem)" }
        }
        return text + " Format, Passe-partout, Freeze, LUT und Bildregler gelten für jede Quelle; Belichtung und Fokus nur für die Lumix."
    }
}

// MARK: - Format

/// Passe-partout format (live, with check mark), camera format for newly opened cameras,
/// fill / whole picture, and "Eigenes Verhältnis bearbeiten …" (settings, tab "Ausgabe").
struct FormatMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTabKey.key) private var settingsTab = SettingsTabKey.output
    /// Stretches to the available width (sidebar live header).
    var fillsWidth = false

    var body: some View {
        Menu {
            Section("Passe-partout-Format (live)") {
                Picker("Passe-partout-Format", selection: $model.passepartoutFormat) {
                    ForEach(AppModel.passepartoutFormatChoices, id: \.self) { key in
                        Text(passepartoutChoiceLabel(key)).tag(key)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Button("Nächstes Format – \(AppShortcut.formatNext.label)") { model.stepPassepartoutFormat(by: 1) }
                Button("Voriges Format – \(AppShortcut.formatPrevious.label)") { model.stepPassepartoutFormat(by: -1) }
            }
            Section("Kameraformat (neu geöffnete Kameras)") {
                Picker("Kameraformat", selection: $model.outputAspect) {
                    ForEach(LumixCamShared.presets) { p in
                        Text("\(p.label)  (\(p.format.width)×\(p.format.height))").tag(p.label)
                    }
                    ForEach(LumixCamShared.CustomSlot.allCases) { slot in
                        Text(slot.uiName + (model.slotConfig(slot).map { "  (\($0.label))" } ?? "")).tag(slot.key)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section("Bild im Format") {
                Picker("Bild im Format", selection: $model.outputFill) {
                    Text("Füllen (zuschneiden)").tag(true)
                    Text("Ganzes Bild (Ränder)").tag(false)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Divider()
            Button("Eigenes Verhältnis bearbeiten …") {
                settingsTab = SettingsTabKey.output
                openSettings()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "aspectratio")
                Text(title).lineLimit(1)
            }
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        }
        .help("Passe-partout-Format (live, \(AppShortcut.formatNext.label) / \(AppShortcut.formatPrevious.label)), Kameraformat und Füllen/Ganzes Bild. Im Call die Kamera „\(model.outputCameraName)“ wählen.")
    }

    /// "16:9" or "16:9 · Fenster 4:3" while the passe-partout shows bars.
    private var title: String {
        model.passepartoutSetting != nil ? "\(model.outputRatioLabel) · Fenster \(model.passepartoutLabel)" : model.outputRatioLabel
    }

    private func passepartoutChoiceLabel(_ key: String) -> String {
        if key == AppModel.passepartoutCustomKey {
            let w = model.passepartoutCustomWidth, h = model.passepartoutCustomHeight
            return "Eigenes (\(AppModel.ratioText(w, h)))"
        }
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == key }) {
            return slot.uiName + (model.slotConfig(slot).map { "  (\($0.label))" } ?? "")
        }
        return key
    }
}

// MARK: - Passe-partout

/// Passe-partout on/off (⌥⌘P in the menu).
struct PassepartoutToggle: View {
    enum Style { case toolbar, sidebar }

    @EnvironmentObject var model: AppModel
    var style: Style = .sidebar

    var body: some View {
        switch style {
        case .toolbar:
            Toggle(isOn: $model.passepartout) {
                Label("Passe-partout", systemImage: "rectangle.center.inset.filled")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .help(help)
        case .sidebar:
            Toggle("Passe-partout", isOn: $model.passepartout)
                .toggleStyle(.switch)
                .help(help)
        }
    }

    private var help: String {
        "Passe-partout \(model.passepartout ? "aus" : "an") – \(AppShortcut.passepartout.label). Balken zeigen ein Fenster im Passe-partout-Format (\(model.passepartoutLabel)); Kameraformat und Kameraname bleiben gleich."
    }
}

// MARK: - Effects

/// Toolbar menu of all effects (generic): toggles with shortcut, bursts "jetzt auslösen", all off.
struct EffectsToolbarMenu: View {
    @ObservedObject var effects = LiveEffectsController.shared

    private var continuous: [LiveEffectKind] {
        LiveEffectKind.allCases.filter { !LiveEffectKind.connectionBursts.contains($0) }
    }

    var body: some View {
        Menu {
            Section("Dauereffekte") {
                ForEach(continuous) { kind in
                    Toggle(isOn: effects.binding(kind).enabled) {
                        Text(Self.title(kind.displayLabel, kind.shortcutLabel))
                    }
                }
            }
            if !LiveEffectKind.connectionBursts.isEmpty {
                Section("Schlechte Verbindung – jetzt auslösen") {
                    ForEach(LiveEffectKind.connectionBursts) { kind in
                        Button(Self.title(kind.displayLabel, kind.triggerLabel)) { effects.trigger(kind) }
                    }
                }
                Menu("Schlechte Verbindung – zufällig wiederkehrend") {
                    ForEach(LiveEffectKind.connectionBursts) { kind in
                        Toggle(kind.displayLabel, isOn: effects.binding(kind).enabled)
                    }
                }
            }
            Divider()
            Button(Self.title("Alle aus", AppShortcut.effectsAllOff.label)) { effects.allOff() }
                .disabled(effects.shown.isEmpty)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(effects.shown.isEmpty ? Color.primary : LiveTint.effect)
                Text(effects.shown.isEmpty ? "Effekte" : "Effekte (\(effects.shown.count))")
            }
        }
        .help(effects.shown.isEmpty ? "Effekte ein- und ausschalten" : "Aktiv: " + effects.shown.map(\.displayLabel).joined(separator: ", "))
    }

    private static func title(_ name: String, _ shortcut: String) -> String {
        shortcut.isEmpty ? name : "\(name)   \(shortcut)"
    }
}

// MARK: - Exposure

/// Toolbar button with a popover: Lumix exposure wheels, the webcam's controls, or a short note.
struct ExposureToolbarButton: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var webcam: WebcamController
    @State private var shown = false

    var body: some View {
        Button {
            shown.toggle()
        } label: {
            Label("Belichtung", systemImage: "camera.aperture")
                .labelStyle(.iconOnly)
        }
        .help(model.source == .lumix ? "Belichtung der Lumix (Räder, Korrektur, Weißabgleich)" : "Regler der Webcam")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            ExposurePopoverContent()
                .environmentObject(model)
                .environmentObject(webcam)
        }
    }
}

/// Content of the exposure popover (also rendered on its own).
struct ExposurePopoverContent: View {
    @EnvironmentObject var model: AppModel
    /// false: plain stack instead of the Form (ImageRenderer, which cannot draw a Form).
    var usesForm = true

    var body: some View {
        if model.source == .lumix {
            if model.cameraName == nil {
                Label("Keine Kamera verbunden", systemImage: "camera")
                    .foregroundStyle(.secondary)
                    .padding(20)
            } else if !usesForm {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Belichtung").font(.headline)
                        Spacer()
                        ExposureRefreshButton()
                    }
                    ExposureControls()
                }
                .padding(16)
                .frame(width: 420)
            } else {
                Form {
                    Section {
                        ExposureControls()
                    } header: {
                        HStack {
                            Text("Belichtung")
                            Spacer()
                            ExposureRefreshButton()
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 420, height: 640)
            }
        } else {
            Form {
                Section("Webcam") { WebcamControlsView() }
            }
            .formStyle(.grouped)
            .frame(width: 380, height: 320)
        }
    }
}
