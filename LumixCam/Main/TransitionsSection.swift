import AppKit
import SwiftUI

/// The two freeze transitions of the freeze tab, named after their moment and built alike:
/// picker, short description, duration, strength (if any), test. The bars transition is in
/// `PassepartoutTab`.
struct TransitionsSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Section {
            FreezeTransitionRows(transition: $model.freezeTransition,
                                 showsPreroll: true,
                                 help: "Beim Zurück zu Live. Ein gerade aufgenommener Freeze beginnt immer sofort (ohne Übergang).",
                                 test: .init(disabledReason: model.freezeTesting ? "Test läuft gerade"
                                                 : (model.freezeActive ? "Nicht während eines Freeze" : nil),
                                             help: "Friert kurz das aktuelle Bild ein (ohne es zu speichern) und kehrt mit diesem Übergang zu Live zurück – auch im Stream zu sehen.") {
                                     model.testFreezeTransition()
                                 })
        } header: {
            Text("Übergang: Freeze → Live")
        }
        Section {
            FreezeTransitionRows(transition: $model.galleryTransition,
                                 help: "Gilt für die ganze Galerie: mit diesem Übergang wechselt der Stream zu einem Freeze, den du in der Galerie-Leiste anklickst.",
                                 test: .init(disabledReason: "Zum Testen ein Bild der Galerie anklicken", help: "", action: nil))
        } header: {
            Text("Übergang: Galerie → Stream")
        }
    }
}

/// "Testen" with an optional reason why it is not possible right now (shown next to it).
struct TransitionTest {
    var disabledReason: String?
    var help: String
    var action: (() -> Void)?
}

struct TransitionTestRow: View {
    let title: String
    let systemImage: String
    let test: TransitionTest

    var body: some View {
        HStack(spacing: 8) {
            Button {
                test.action?()
            } label: {
                Label(title, systemImage: systemImage)
            }
            .disabled(test.disabledReason != nil || test.action == nil)
            .help(test.disabledReason ?? test.help)
            if let reason = test.disabledReason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Duration slider with value readout; double-click on the label sets `defaultValue` (if given).
struct DurationSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue: Double?
    var help: String

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: $value, in: range)
                Text(value.formatted(.number.precision(.fractionLength(1))) + " s")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text("Dauer")
                .onTapGesture(count: 2) { if let defaultValue { value = defaultValue } }
        }
        .help(help)
    }
}

/// Short description of a transition: one line visible, the whole text as tooltip.
struct TransitionSummary: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(text)
    }
}

/// One freeze transition (back to live or into a gallery freeze): picker, description, duration,
/// strength for the "Schlechte Verbindung" category, test.
private struct FreezeTransitionRows: View {
    @Binding var transition: FreezeTransition
    /// Freeze → Live: "Netz erholt sich" gets the breakdown before it (preroll).
    var showsPreroll = false
    let help: String
    let test: TransitionTest
    /// One strength for the whole "Schlechte Verbindung" group (both transitions).
    @AppStorage(FreezeTransition.connectionStrengthKey) private var connectionStrength = 0.5
    @AppStorage(FreezeTransition.recoveryPrerollKey) private var preroll = FreezeTransition.recoveryPrerollDefault

    var body: some View {
        Picker("Übergang", selection: $transition.kind) {
            ForEach(FreezeTransitionKind.Category.allCases, id: \.self) { category in
                let items = FreezeTransitionKind.allCases.filter { $0.category == category }
                if category == .standard {
                    ForEach(items) { Text($0.label).tag($0) }
                } else {
                    Section(category.rawValue) {
                        ForEach(items) { Text($0.label).tag($0) }
                    }
                }
            }
        }
        .help(help)
        TransitionSummary(text: transition.kind.summary)
        if transition.kind != .cut {
            DurationSlider(value: $transition.duration, range: FreezeTransition.durationRange,
                           help: "Wie lange der Übergang dauert.")
        }
        if showsPreroll, transition.kind == .recovery {
            LabeledContent {
                HStack {
                    Slider(value: $preroll, in: FreezeTransition.recoveryPrerollRange)
                    Text(preroll.formatted(.number.precision(.fractionLength(1))) + " s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } label: {
                Text("Vorlauf")
                    .onTapGesture(count: 2) { preroll = FreezeTransition.recoveryPrerollDefault }
            }
            .help("Wie lange das Netz im Freeze zuerst einbricht (Drops, Hänger, bis es unscharf ist), bevor es sich ins Livebild erholt. 0 s: kein Vorlauf. Läuft „Verbindung bricht ein“ (⌥⌘1) oder ein „Kurzer Einbruch“ gerade, entfällt der Vorlauf: die Erholung übernimmt den Effekt und schaltet ihn aus. Doppelklick auf „Vorlauf“: \(FreezeTransition.recoveryPrerollDefault.formatted(.number.precision(.fractionLength(1)))) s")
        }
        if transition.kind.category == .connection {
            LabeledContent {
                HStack {
                    Text("subtil").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $connectionStrength, in: 0 ... 1)
                    Text("übertrieben").font(.caption).foregroundStyle(.secondary)
                }
            } label: {
                Text("Stärke")
            }
            .help("Gilt für alle Übergänge „Schlechte Verbindung“: links realistisch und kurz gestört, rechts mehr Aussetzer, längere Hänger, gröbere Artefakte.")
        }
        if transition.kind == .datamosh {
            DatamoshOptionsRows(inTransition: true)
        }
        TransitionTestRow(title: "Testen", systemImage: "play.circle", test: test)
    }
}
