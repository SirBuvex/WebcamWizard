import SwiftUI

// Content of the floating HUD and of the menu bar extra: what goes out, Freeze/Live, alignment
// aid, gallery (click sends) and the effects. Built only from the shared live controls
// (LiveControls.swift, GalleryStrip.swift); no logic of its own.

/// Width of the HUD and of the menu bar extra content.
enum HUDMetrics {
    static let width: CGFloat = 380
    static let padding: CGFloat = 12
    static let cornerRadius: CGFloat = 18
    static let thumbHeight: CGFloat = 44
}

/// The controls shared by the HUD and the menu bar extra, without a background.
struct HUDContent: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var effects = LiveEffectsController.shared
    /// Close button in the header (HUD only; hides the HUD).
    var onClose: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(spacing: 8) {
                FreezeLiveButton(size: .regular, fillsWidth: true)
                    // Fixed accent: an inactive app would draw the prominent button grey.
                    .tint(Color(nsColor: .controlAccentColor))
                AlignButton(size: .regular)
                    .controlSize(.large)
            }
            GalleryStrip(mode: .compact, thumbHeight: HUDMetrics.thumbHeight, showsFinderButton: false, showsNumbers: true)
                .frame(minHeight: 22, alignment: .leading)
            HUDEffects()
        }
        // The HUD panel is never key and the app usually inactive (the call is in front); keep
        // the controls in their active look anyway (prominent Freeze/Live button in colour).
        .environment(\.controlActiveState, .key)
    }

    private var header: some View {
        let status = SendStatus(model: model, effects: effects)
        return HStack(spacing: 8) {
            SendStatusBadge(status: status, size: .regular, showsPrefix: false)
            Text(status.sourceName)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(status.detail)
            Spacer(minLength: 4)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("HUD ausblenden – wieder zeigen über das Menüleisten-Symbol")
                .accessibilityLabel("HUD ausblenden")
            }
        }
        // Dragging the header moves the HUD panel (it has no title bar); not in the menu bar extra.
        .background { if onClose != nil { WindowDragArea() } }
    }
}

/// Effects of the HUD: "n aktiv" and "Alle aus", then all effects (generic over
/// `LiveEffectKind.allCases`) as on/off buttons, bursts with "jetzt auslösen". Uses the regular
/// size of `EffectQuickToggle` so the targets are easy to hit during a call.
struct HUDEffects: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Effekte").font(.subheadline.weight(.semibold))
                let count = effects.shown.count
                if count > 0 {
                    Text("\(count) aktiv")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LiveTint.effect)
                }
                Spacer(minLength: 4)
                Button("Alle aus") { effects.allOff() }
                    .controlSize(.small)
                    .disabled(effects.shown.isEmpty)
                    .help(effects.shown.isEmpty ? "Kein Effekt aktiv"
                                                : "Alle Effekte aus, laufende Ausbrüche brechen ab – \(AppShortcut.effectsAllOff.label)")
            }
            QuickFlowLayout(spacing: 5) {
                ForEach(LiveEffectKind.quickBarOrder) { kind in EffectQuickToggle(kind: kind, size: .regular) }
            }
        }
    }
}

/// Background of the HUD: Liquid Glass (macOS 26) or material; `.material` also for renders of
/// the offscreen window, which cannot draw glass.
enum HUDBackgroundStyle {
    case glass
    case material
}

/// The floating HUD: `HUDContent` on Liquid Glass with a fixed width.
struct HUDView: View {
    var background: HUDBackgroundStyle = .glass
    var onClose: (() -> Void)?

    var body: some View {
        HUDContent(onClose: onClose)
            .padding(HUDMetrics.padding)
            .frame(width: HUDMetrics.width)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(HUDBackground(style: background))
    }
}

private struct HUDBackground: ViewModifier {
    let style: HUDBackgroundStyle

    func body(content: Content) -> some View {
        switch style {
        case .glass:
            content.liveGlassBackground(cornerRadius: HUDMetrics.cornerRadius)
        case .material:
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: HUDMetrics.cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: HUDMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }
}

/// Transparent area that moves its window when dragged (for windows without a title bar).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
