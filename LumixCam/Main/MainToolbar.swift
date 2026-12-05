import SwiftUI

/// Toolbar of the main window: source, format, passe-partout, Freeze/Live, effects and exposure.
/// The send status in the middle comes from `sendStatusToolbarItem()`. No keyboard shortcuts here
/// (they live in the menus); the tooltips name them.
struct MainToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            SourceMenu()
        }
        ToolbarItemGroup(placement: .primaryAction) {
            FormatMenu()
            PassepartoutControlGroup()
            FreezeLiveButton(size: .compact, showsShortcut: false)
            EffectsToolbarMenu()
            ExposureToolbarButton()
        }
    }
}

/// The send status as the toolbar's middle item. It is a display, not a control: from macOS 26 on
/// the toolbar would put every item on a shared Liquid Glass background, which turns the pill
/// into a second, button-like capsule around it – so that background is switched off there.
/// macOS 14/15 draw no such background. Separate from `MainToolbar`, because the availability
/// check works in a view modifier from macOS 14.0 on (the toolbar builder needs 14.5).
private struct SendStatusToolbarItem: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.toolbar {
                ToolbarItem(placement: .principal) { SendStatusPill() }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .principal) { SendStatusPill() }
            }
        }
    }
}

extension View {
    /// Adds the send status pill in the middle of the window toolbar (see `SendStatusToolbarItem`).
    func sendStatusToolbarItem() -> some View {
        modifier(SendStatusToolbarItem())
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
            PassepartoutControlGroup(drawsCapsule: true).fixedSize()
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

/// Format of the webcam output: camera format for newly opened cameras and fill / whole picture.
/// The passe-partout format has its own menu beside the switch (`PassepartoutFormatMenu`).
struct FormatMenu: View {
    @EnvironmentObject var model: AppModel
    /// Stretches to the available width (sidebar live header).
    var fillsWidth = false

    var body: some View {
        Menu {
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
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "aspectratio")
                Text(model.outputRatioLabel).lineLimit(1)
            }
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        }
        // In the sidebar the menu takes all the width the row leaves; a long title is cut off
        // instead of pushing the passe-partout controls beside it.
        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        .help("Format der Webcam-Ausgabe: Kameraformat und Füllen/Ganzes Bild. Im Call die Kamera „\(model.outputCameraName)“ wählen. Das Passe-partout-Format steht im Menü neben dem Passe-partout-Schalter.")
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
            .accessibilityLabel("Passe-partout")
            .accessibilityValue(model.passepartout ? "an" : "aus")
        case .sidebar:
            Toggle("Passe-partout", isOn: $model.passepartout)
                .toggleStyle(.switch)
                .help(help)
                .accessibilityValue(model.passepartout ? "an" : "aus")
        }
    }

    private var help: String { Self.helpText(model) }

    static func helpText(_ model: AppModel) -> String {
        "Passe-partout \(model.passepartout ? "aus" : "an") – \(AppShortcut.passepartout.label). Balken zeigen ein Fenster im Passe-partout-Format (\(model.passepartoutLabel)); Kameraformat und Kameraname bleiben gleich."
    }
}

/// Passe-partout format (live, with check mark), next / previous and "Eigenes Verhältnis
/// bearbeiten …" (sidebar tab "Passe-partout"). Stays selectable while the passe-partout is off
/// (the format is then ready for switching it on); its title is dimmed then where the style
/// allows it. Toolbar: second segment of `PassepartoutControlGroup`; sidebar: in
/// `SidebarPassepartoutUnit`, right of the switch.
struct PassepartoutFormatMenu: View {
    enum Style {
        /// Own bordered pop-up with a fixed width.
        case standalone
        /// Borderless, inside the sidebar's passe-partout unit (`SidebarPassepartoutUnit`).
        case plain
        /// Second segment of `PassepartoutControlGroup` (toolbar).
        case segment
    }

    @EnvironmentObject var model: AppModel
    @AppStorage(UIKeys.sidebarTab) private var sidebarTab: SidebarTab = .defaultTab
    var style: Style = .standalone
    static let width: CGFloat = 92

    var body: some View {
        switch style {
        case .standalone:
            menu
                .frame(width: Self.width, alignment: .leading)
        case .plain:
            menu
                .menuStyle(.borderlessButton)
                .fixedSize()
        case .segment:
            menu
        }
    }

    private var menu: some View {
        Menu {
            Picker("Passe-partout-Format", selection: $model.passepartoutFormat) {
                ForEach(AppModel.passepartoutFormatChoices, id: \.self) { key in
                    Text(model.passepartoutChoiceLabel(key)).tag(key)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Nächstes Format – \(AppShortcut.formatNext.label)") { model.stepPassepartoutFormat(by: 1) }
            Button("Voriges Format – \(AppShortcut.formatPrevious.label)") { model.stepPassepartoutFormat(by: -1) }
            Divider()
            Button("Eigenes Verhältnis bearbeiten …") {
                sidebarTab = .passepartout
            }
            .help("Zeigt den Tab „Passe-partout“ der Seitenleiste (\(SidebarTab.passepartout.shortcut?.label ?? "")).")
        } label: {
            Text(model.passepartoutLabel)
                .lineLimit(1)
                .foregroundStyle(model.passepartout ? .primary : .secondary)
                .frame(maxWidth: style == .standalone ? .infinity : nil, alignment: .leading)
        }
        .help(help)
        .accessibilityLabel("Passe-partout-Format")
        .accessibilityValue(model.passepartoutLabel)
    }

    private var help: String {
        "Passe-partout-Format \(model.passepartoutLabel) (live, \(AppShortcut.formatNext.label) / \(AppShortcut.formatPrevious.label)): Fenster innerhalb der Balken.\(model.passepartout ? "" : " Wirkt, sobald das Passe-partout an ist.")"
    }
}

/// Toolbar: passe-partout on/off and its format menu as two segments in one capsule with a thin
/// divider, like "Teilen | Tags" in the Finder. Drawn by hand: a ControlGroup shows no divider
/// under Liquid Glass and its on state is hard to see. On: the icon segment is filled with the
/// accent color (white icon), the format in primary color. Off: no fill, icon and format dimmed.
/// From macOS 26 on the toolbar puts its glass capsule around it; on macOS 14/15 (and in the
/// offscreen toolbar row) it draws its own capsule.
struct PassepartoutControlGroup: View {
    @EnvironmentObject var model: AppModel
    /// Draws its own capsule; nil: only where the toolbar has no Liquid Glass (macOS 14/15).
    var drawsCapsule: Bool?

    private var ownCapsule: Bool {
        if let drawsCapsule { return drawsCapsule }
        if #available(macOS 26.0, *) { return false }
        return true
    }

    var body: some View {
        let on = model.passepartout
        HStack(spacing: 0) {
            Button {
                model.passepartout.toggle()
            } label: {
                Image(systemName: "rectangle.center.inset.filled")
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .frame(width: 30, height: 22)
                    .background {
                        if on { Capsule().fill(Color.accentColor) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 3)
            .padding(.trailing, 5)
            .help(PassepartoutToggle.helpText(model))
            .accessibilityLabel("Passe-partout")
            .accessibilityValue(on ? "an" : "aus")
            .accessibilityAddTraits(on ? .isSelected : [])

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1, height: 16)
                .accessibilityHidden(true)

            PassepartoutFormatMenu(style: .plain)
                .padding(.leading, 6)
                .padding(.trailing, 6)
        }
        .padding(.vertical, 2)
        .background {
            if ownCapsule { Capsule().fill(.quaternary.opacity(0.6)) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Passe-partout")
    }
}

/// Sidebar: the passe-partout switch and its format menu as one unit (shared rounded background,
/// divider between them), set apart from the output format menu. Fixed parts only on the
/// switch's left, so the switch never moves.
struct SidebarPassepartoutUnit: View {
    var body: some View {
        HStack(spacing: 8) {
            PassepartoutToggle(style: .sidebar)
                .fixedSize()
            Divider()
                .frame(height: 18)
            PassepartoutFormatMenu(style: .plain)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 2)
        .frame(width: Self.width)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Passe-partout")
    }

    static let width: CGFloat = 220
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
