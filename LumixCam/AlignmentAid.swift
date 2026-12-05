import SwiftUI

// MARK: - Controller

/// Alignment aid: while a freeze goes out, the big preview can show the live picture with the
/// freeze laid over it, to get back into position before going live again. Preview only – the
/// virtual camera keeps getting the freeze. One per app: the menu and the window share it.
@MainActor
final class AlignmentAidController: ObservableObject {
    static let shared = AlignmentAidController()

    /// A freeze is being sent (set by the model).
    @Published private(set) var freezeActive = false
    /// Shown right now (only has an effect while a freeze is sent). Set at every freeze start
    /// from `autoShow`, toggled by the switch and ⌥⌘A.
    @Published var shown = false { didSet { push() } }
    /// Show automatically as soon as a freeze starts.
    @Published var autoShow: Bool { didSet { UserDefaults.standard.set(autoShow, forKey: "alignAuto") } }
    @Published var mode: AlignmentMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "alignMode"); push() }
    }
    @Published var opacity: Double {
        didSet { UserDefaults.standard.set(opacity, forKey: "alignOpacity"); push() }
    }
    @Published var reference: AlignmentReference {
        didSet { UserDefaults.standard.set(reference.rawValue, forKey: "alignReference"); push() }
    }

    /// Receives the settings to apply (nil: off). Set by the model (→ output stage).
    var onChange: ((AlignmentSettings?) -> Void)? { didSet { push() } }

    private init() {
        let d = UserDefaults.standard
        autoShow = d.object(forKey: "alignAuto") as? Bool ?? false
        mode = AlignmentMode(rawValue: d.string(forKey: "alignMode") ?? "") ?? .overlay
        opacity = min(max(d.object(forKey: "alignOpacity") as? Double ?? 0.5, 0.1), 0.9)
        reference = AlignmentReference(rawValue: d.string(forKey: "alignReference") ?? "") ?? .current
    }

    var settings: AlignmentSettings { AlignmentSettings(mode: mode, opacity: opacity, reference: reference) }
    /// The aid is on screen right now.
    var active: Bool { freezeActive && shown }

    /// From the model: a freeze started (`testing`: the short transition test, never aligned)
    /// or ended.
    func freezeChanged(active: Bool, testing: Bool = false) {
        let started = active && !freezeActive
        freezeActive = active
        if testing || !active { shown = false } else if started { shown = autoShow }
        push()
    }

    func toggle() {
        guard freezeActive else { return }
        shown.toggle()
    }

    private func push() { onChange?(active ? settings : nil) }
}

// MARK: - Views

/// Sidebar controls (in the freeze section).
struct AlignmentAidControls: View {
    @ObservedObject var aid = AlignmentAidController.shared

    var body: some View {
        Toggle(isOn: $aid.shown) {
            Text("Ausrichthilfe zeigen")
        }
        .disabled(!aid.freezeActive)
        .help("Nur in der Vorschau: zeigt während eines Freeze das Live-Bild mit dem Freeze darüber, damit du dich vor dem Zurückwechseln wieder genau in Position bringen kannst. Der Stream zeigt weiter den Freeze. Kürzel ⌥⌘A (nur während eines Freeze).")
        Toggle("Automatisch an, solange ein Freeze aktiv ist", isOn: $aid.autoShow)
            .help("Schaltet die Ausrichthilfe bei jedem neuen Freeze ein (nicht beim „Übergang testen“). Mit ⌥⌘A lässt sie sich währenddessen aus- und wieder einschalten.")
        Picker("Darstellung", selection: $aid.mode) {
            ForEach(AlignmentMode.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .help(AlignmentMode.allCases.map { "\($0.label): \($0.help)" }.joined(separator: "\n"))
        if aid.mode == .overlay {
            LabeledContent {
                HStack {
                    Slider(value: $aid.opacity, in: 0.1 ... 0.9)
                    Text("\(Int((aid.opacity * 100).rounded())) %")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } label: {
                Text("Deckkraft Freeze")
            }
        }
        Picker("Bezugsbild bei Schleifen", selection: $aid.reference) {
            ForEach(AlignmentReference.allCases) { Text($0.label).tag($0) }
        }
        .help("Gesendetes Bild: das Bild, das gerade rausgeht – genau von ihm startet der Übergang zurück zu Live (es bewegt sich mit der Schleife). Letztes Bild: bei einer frisch aufgenommenen Schleife der Moment, in dem Freeze gedrückt wurde; steht still. Erstes Bild: steht ebenfalls still. Bei Standbildern ohne Bedeutung.")
    }
}

/// Footer button next to "Ausrichten": the options of the alignment aid in a popover.
struct AlignmentOptionsButton: View {
    @State private var shown = false

    var body: some View {
        Button {
            shown.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .buttonStyle(.borderless)
        .help("Optionen der Ausrichthilfe (automatisch an, Darstellung, Deckkraft, Bezugsbild)")
        .accessibilityLabel("Optionen der Ausrichthilfe")
        .popover(isPresented: $shown, arrowEdge: .top) {
            Form {
                Section("Ausrichthilfe (nur Vorschau)") { AlignmentAidControls() }
            }
            .formStyle(.grouped)
            .frame(width: 400, height: 280)
        }
    }
}

/// Menu item with ⌥⌘A (in the "Darstellung" menu).
struct AlignmentAidMenuItem: View {
    @ObservedObject var aid = AlignmentAidController.shared

    var body: some View {
        Toggle("Ausrichthilfe (nur Vorschau)", isOn: $aid.shown)
            .keyboardShortcut("a", modifiers: [.command, .option])
            .disabled(!aid.freezeActive)
    }
}

/// Unmistakable notice while the preview shows live instead of what is sent.
struct AlignmentBanner: View {
    var body: some View {
        PreviewBanner(text: "AUSRICHTEN – Stream zeigt weiter den Freeze",
                      short: "AUSRICHTEN – Stream: Freeze",
                      systemImage: "square.on.square.dashed",
                      background: .orange, foreground: .black)
            .help("Die Vorschau zeigt das Live-Bild mit dem Freeze darüber, damit du dich ausrichten kannst. Gesendet wird weiter der Freeze – erst „Zurück zu Live“ wechselt den Stream. Ausschalten mit ⌥⌘A.")
    }
}

/// Match indicator: how well live and freeze line up (measured at low resolution).
struct AlignmentMatchBadge: View {
    let match: Double?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
            Text("Deckung")
            if let match {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(color(match)).frame(width: 80 * match)
                }
                .frame(width: 80, height: 6)
                Text("\(Int((match * 100).rounded())) %")
                    .monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
            } else {
                Text("–")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.black.opacity(0.65), in: Capsule())
        .help("Wie gut Live und Freeze übereinanderliegen (grob gemessen, Helligkeitsunterschiede werden herausgerechnet). Grün: Übergang fällt kaum auf.")
        .accessibilityElement(children: .combine)
    }

    private func color(_ m: Double) -> Color {
        m >= 0.85 ? .green : (m >= 0.6 ? .yellow : .red)
    }
}

/// Inset while aligning: what is actually sent (the freeze), small.
struct PreviewSentInset: View {
    let image: CGImage

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Gesendet (Freeze)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 200)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.cyan, lineWidth: 2))
        }
        .padding(6)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }
}
