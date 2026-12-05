import SwiftUI

// Compact live controls shared by the sidebar live header, the toolbar, the HUD and the menu bar
// extra. They only read and call the model and the shared controllers – no logic of their own.

// MARK: - Colors

/// Status colors, defined only here: live (green), freeze (orange), effects (pink, as the effects
/// banner). The alignment aid (preview only, the stream still shows the freeze) uses cyan, so it
/// stays clearly apart from the orange freeze; its contour lines are cyan as well.
enum LiveTint {
    static let live = Color.green
    static let freeze = Color.orange
    static let effect = Color(red: 1, green: 0.2, blue: 0.55)
    /// Alignment aid: frame, "AUSRICHTEN" banner (see `AlignmentRenderer` for the contour lines).
    static let alignment = Color.cyan
}

/// Size variant of the live controls.
enum LiveControlSize {
    /// HUD, menu bar, toolbar.
    case compact
    /// Sidebar live header, preview footer.
    case regular
}

// MARK: - Send status

/// What goes out right now, computed from the model and the effects.
struct SendStatus: Equatable {
    var sourceName: String
    var isFreeze: Bool
    var isLoop: Bool
    /// "Übergang testen" is running (a short freeze that is not saved).
    var isTesting = false
    /// Effects switched on.
    var activeEffects: [LiveEffectKind] = []
    /// Switched on or a triggered burst running now (what the banner lists).
    var shownEffects: [LiveEffectKind] = []

    @MainActor
    init(model: AppModel, effects: LiveEffectsController) {
        sourceName = model.sourceName
        isFreeze = model.freezeActive
        isLoop = model.activeFreezeIsLoop
        isTesting = model.freezeTesting
        activeEffects = effects.active
        shownEffects = effects.shown
    }

    init(sourceName: String, isFreeze: Bool, isLoop: Bool = false, isTesting: Bool = false,
         activeEffects: [LiveEffectKind] = [], shownEffects: [LiveEffectKind]? = nil) {
        self.sourceName = sourceName
        self.isFreeze = isFreeze
        self.isLoop = isLoop
        self.isTesting = isTesting
        self.activeEffects = activeEffects
        self.shownEffects = shownEffects ?? activeEffects
    }

    var effectCount: Int { shownEffects.count }
    var hasEffects: Bool { !shownEffects.isEmpty }
    /// "LIVE" / "FREEZE".
    var modeText: String { isFreeze ? "FREEZE" : "LIVE" }
    var modeColor: Color { isFreeze ? LiveTint.freeze : LiveTint.live }
    var modeSymbol: String { isFreeze ? (isLoop ? "repeat" : "snowflake") : "dot.radiowaves.left.and.right" }
    /// "1 Effekt" / "2 Effekte", nil without effects.
    var effectsText: String? {
        switch effectCount {
        case 0: nil
        case 1: "1 Effekt"
        default: "\(effectCount) Effekte"
        }
    }
    /// "Sendet: LIVE" / "Sendet: FREEZE · 2 Effekte".
    var text: String {
        ["Sendet: \(modeText)", effectsText].compactMap { $0 }.joined(separator: " · ")
    }
    /// Longer text for tooltips and accessibility.
    var detail: String {
        var parts = ["Quelle: \(sourceName)."]
        if isTesting {
            parts.append("Übergang wird getestet.")
        } else if isFreeze {
            parts.append(isLoop ? "Gesendet wird eine Freeze-Schleife." : "Gesendet wird ein Standbild.")
        } else {
            parts.append("Gesendet wird das Live-Bild.")
        }
        if hasEffects {
            parts.append("Effekte: " + shownEffects.map(\.displayLabel).joined(separator: ", ") + " (alle aus: \(AppShortcut.effectsAllOff.label)).")
        }
        return parts.joined(separator: " ")
    }
}

/// Status capsule for a given status (no environment needed): green LIVE / orange FREEZE, plus a
/// pink "n Effekte" part.
struct SendStatusBadge: View {
    let status: SendStatus
    var size: LiveControlSize = .regular
    /// Shows "Sendet: " before LIVE/FREEZE (regular only).
    var showsPrefix = true

    var body: some View {
        HStack(spacing: 0) {
            Label(size == .regular && showsPrefix ? "Sendet: \(status.modeText)" : status.modeText,
                  systemImage: status.modeSymbol)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(status.modeColor)
                .foregroundStyle(.black)
            if let effects = status.effectsText {
                Label(effects, systemImage: "wand.and.stars")
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .background(LiveTint.effect)
                    .foregroundStyle(.white)
            }
        }
        .font(size == .regular ? .caption.weight(.bold) : .caption2.weight(.bold))
        .labelStyle(PillLabelStyle(spacing: size == .regular ? 4 : 3))
        .lineLimit(1)
        .fixedSize()
        .clipShape(Capsule())
        .help(status.detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.text)
        .accessibilityHint(status.detail)
    }

    private var horizontalPadding: CGFloat { size == .regular ? 8 : 6 }
    private var verticalPadding: CGFloat { size == .regular ? 4 : 2 }
}

private struct PillLabelStyle: LabelStyle {
    let spacing: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}

/// Status capsule of the running app (model + effects).
struct SendStatusPill: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var effects = LiveEffectsController.shared
    var size: LiveControlSize = .regular
    var showsPrefix = true

    var body: some View {
        SendStatusBadge(status: SendStatus(model: model, effects: effects), size: size, showsPrefix: showsPrefix)
    }
}

// MARK: - Freeze / Live

/// Freeze / back to live with the shortcut in the label ("Freeze ⇧⌘F" / "Live ⇧⌘F"). Carries no
/// keyboard shortcut itself – ⇧⌘F lives in the menu.
struct FreezeLiveButton: View {
    @EnvironmentObject var model: AppModel
    var size: LiveControlSize = .regular
    var showsShortcut = true
    /// Stretches to the available width (sidebar live header).
    var fillsWidth = false

    var body: some View {
        let frozen = model.freezeActive
        Button {
            model.toggleFreeze()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: frozen ? "play.fill" : "snowflake")
                Text(frozen ? "Live" : "Freeze")
                if showsShortcut {
                    Text(AppShortcut.freeze.label)
                        .font(size == .regular ? .caption.monospaced() : .caption2.monospaced())
                        .opacity(0.75)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(minWidth: size == .regular ? 120 : nil)
        }
        .buttonStyle(.borderedProminent)
        .tint(frozen ? LiveTint.freeze : nil)
        .controlSize(size == .regular ? .large : .regular)
        .help(frozen ? "Zurück zum Live-Bild (mit dem gewählten Übergang) – \(AppShortcut.freeze.label)"
                     : "Freeze: Bild sofort anhalten (\(model.freezeMode.label)) und in der Galerie speichern – \(AppShortcut.freeze.label)")
        .accessibilityLabel(frozen ? "Zurück zu Live" : "Freeze")
    }
}

// MARK: - Alignment aid

/// Alignment aid on/off; disabled outside a freeze (with the reason in the tooltip).
struct AlignButton: View {
    @ObservedObject var aid = AlignmentAidController.shared
    var size: LiveControlSize = .regular
    /// Shows "Ausrichten" next to the symbol.
    var showsTitle = true

    var body: some View {
        Toggle(isOn: $aid.shown) {
            if showsTitle {
                Label("Ausrichten", systemImage: "square.on.square.dashed")
            } else {
                Image(systemName: "square.on.square.dashed")
            }
        }
        .toggleStyle(.button)
        .controlSize(size == .regular ? .regular : .small)
        .disabled(!aid.freezeActive)
        .help(aid.freezeActive
            ? "Ausrichthilfe (nur Vorschau, \(AppShortcut.align.label)): Live-Bild mit dem Freeze darüber. Der Stream zeigt weiter den Freeze."
            : "Nur während eines Freeze – Ausrichthilfe \(AppShortcut.align.label)")
        .accessibilityLabel("Ausrichten")
    }
}

// MARK: - Effect quick bar

/// Row of all effects (generic over `LiveEffectKind.allCases`): on/off per effect, for the bursts
/// also "jetzt auslösen", plus "n aktiv" and "Alle aus".
struct EffectQuickBar: View {
    enum Layout {
        /// Narrow sidebar: two wrapping groups "Dauereffekte" and "Ausbrüche".
        case sidebar
        /// HUD / menu bar: small buttons, wrapping, without group titles.
        case compact
    }

    @ObservedObject var effects = LiveEffectsController.shared
    var layout: Layout = .sidebar

    /// Effects that are switched on and stay on (no burst trigger).
    private var continuous: [LiveEffectKind] { LiveEffectKind.allCases.filter { !LiveEffectKind.connectionBursts.contains($0) } }
    private var bursts: [LiveEffectKind] { LiveEffectKind.connectionBursts }

    var body: some View {
        VStack(alignment: .leading, spacing: layout == .sidebar ? 6 : 4) {
            header
            switch layout {
            case .sidebar:
                group("Dauereffekte", continuous)
                group("Ausbrüche", bursts)
            case .compact:
                QuickFlowLayout(spacing: 4) {
                    ForEach(LiveEffectKind.quickBarOrder) { kind in EffectQuickToggle(kind: kind, size: .compact) }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if layout == .sidebar {
                Text("Effekte").font(.subheadline.weight(.semibold))
            }
            let count = effects.shown.count
            if count > 0 {
                Text("\(count) aktiv")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LiveTint.effect)
            }
            Spacer(minLength: 4)
            Button("Alle aus") { effects.allOff() }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(effects.shown.isEmpty)
                .help(effects.shown.isEmpty ? "Kein Effekt aktiv"
                                            : "Alle Effekte aus, laufende Ausbrüche brechen ab – \(AppShortcut.effectsAllOff.label)")
        }
    }

    @ViewBuilder private func group(_ title: String, _ kinds: [LiveEffectKind]) -> some View {
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                QuickFlowLayout(spacing: 4, balanced: true) {
                    ForEach(kinds) { kind in EffectQuickToggle(kind: kind, size: .regular) }
                }
            }
        }
    }
}

/// One effect of the quick bar: symbol as on/off button (pink when on); a burst gets a bolt next
/// to it ("jetzt auslösen", filled while it runs).
struct EffectQuickToggle: View {
    let kind: LiveEffectKind
    var size: LiveControlSize = .regular
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let on = effects.settings[kind]?.enabled == true
        let firing = effects.firing.contains(kind)
        HStack(spacing: 0) {
            Button {
                effects.toggle(kind)
            } label: {
                Image(systemName: kind.systemImage)
                    .frame(width: side, height: side)
                    .contentShape(Rectangle())
            }
            .help(toggleHelp(on: on))
            .accessibilityLabel(kind.displayLabel)
            .accessibilityValue(on ? "an" : "aus")
            if kind.transition != nil {
                Divider().frame(height: side * 0.6).opacity(0.4)
                Button {
                    effects.trigger(kind)
                } label: {
                    Image(systemName: firing ? "bolt.fill" : "bolt")
                        .frame(width: side * 0.8, height: side)
                        .contentShape(Rectangle())
                }
                .help("\(kind.displayLabel): jetzt einmal auslösen" + (kind.triggerLabel.isEmpty ? "" : " – \(kind.triggerLabel)"))
                .accessibilityLabel("\(kind.displayLabel) jetzt auslösen")
            }
        }
        .buttonStyle(.plain)
        .font(size == .regular ? .callout : .caption)
        .foregroundStyle(on || firing ? Color.white : Color.primary)
        .background(on ? LiveTint.effect : (firing ? LiveTint.effect.opacity(0.55) : Color.secondary.opacity(0.15)),
                    in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? LiveTint.effect : Color.secondary.opacity(0.25), lineWidth: 1))
    }

    private var side: CGFloat { size == .regular ? 26 : 20 }

    private func toggleHelp(on: Bool) -> String {
        var text = "\(kind.displayLabel) \(on ? "ausschalten" : "einschalten")"
        if !kind.shortcutLabel.isEmpty { text += " – \(kind.shortcutLabel)" }
        if kind.transition != nil { text += ". Eingeschaltet: Ausbrüche in zufälligen Abständen" }
        return text + ". " + kind.summary
    }
}

extension LiveEffectKind {
    /// Order of the flat quick bars (HUD, menu bar): permanent effects first, then the bursts –
    /// `allCases` has the newer permanent effects behind the bursts.
    static var quickBarOrder: [LiveEffectKind] {
        allCases.filter { !connectionBursts.contains($0) } + connectionBursts
    }
}

/// Wraps its children into rows (left-aligned). `balanced`: as many rows as needed, but filled
/// evenly (no lone last button).
struct QuickFlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 4
    var balanced = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width, subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat?, _ subviews: Subviews) -> [Row] {
        let rows = greedyRows(width: width, subviews)
        guard balanced, rows.count > 1 else { return rows }
        // Narrowest width that still needs no more rows than the greedy fill.
        let total = rows.map(\.width).reduce(0, +) + spacing * CGFloat(rows.count - 1)
        var target = (total / CGFloat(rows.count)).rounded(.up)
        let limit = width ?? total
        while target < limit {
            let candidate = greedyRows(width: target, subviews)
            if candidate.count <= rows.count { return candidate }
            target += 4
        }
        return rows
    }

    private func greedyRows(width: CGFloat?, _ subviews: Subviews) -> [Row] {
        let maxWidth = width ?? .infinity
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty, needed > maxWidth {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

// MARK: - Effects banner

/// Notice on the preview while an effect is on or a burst runs (as `EffectsBanner`, with the
/// display names of the new UI).
struct ActiveEffectsBanner: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let active = effects.shown
        if !active.isEmpty {
            PreviewBanner(text: "EFFEKT AKTIV: " + active.map(\.displayLabel).joined(separator: ", "),
                          short: active.count == 1 ? "EFFEKT: \(active[0].displayLabel)" : "\(active.count) EFFEKTE AKTIV",
                          systemImage: "wand.and.stars", font: .headline,
                          background: LiveTint.effect, foreground: .white)
                .help("Diese Effekte gehen gerade mit in den Stream. Alle aus mit \(AppShortcut.effectsAllOff.label).")
        }
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass background from macOS 26 on, regular material before.
    @ViewBuilder
    func liveGlassBackground(cornerRadius: CGFloat = 12) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

// MARK: - Previews

#Preview("Status") {
    VStack(alignment: .leading, spacing: 8) {
        SendStatusBadge(status: SendStatus(sourceName: "DC-S5M2", isFreeze: false))
        SendStatusBadge(status: SendStatus(sourceName: "DC-S5M2", isFreeze: true, isLoop: true, activeEffects: [.vhs, .glitch]))
        SendStatusBadge(status: SendStatus(sourceName: "Webcam", isFreeze: false, activeEffects: [.freezeFake]), size: .compact)
    }
    .padding()
}

#Preview("Effekte") {
    VStack(alignment: .leading, spacing: 16) {
        EffectQuickBar(layout: .sidebar).frame(width: 260)
        EffectQuickBar(layout: .compact).frame(width: 220)
            .padding(8)
            .liveGlassBackground(cornerRadius: 12)
    }
    .padding()
}
