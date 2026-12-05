import AppKit
import SwiftUI

/// The three transitions of the freeze tab, named after their moment and built alike:
/// picker, short description, duration, strength (if any), test.
struct TransitionsSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Section {
            BarsTransitionRows()
        } header: {
            Text("Übergang: Balken einblenden")
        }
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

private struct TransitionTestRow: View {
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
private struct DurationSlider: View {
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
private struct TransitionSummary: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(text)
    }
}

/// "Balken einblenden": transition of the passe-partout bars, with the preview demo.
private struct BarsTransitionRows: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let transition = model.passepartoutTransition
        Picker("Übergang", selection: $model.passepartoutTransition) {
            ForEach(MatteTransition.Category.allCases, id: \.self) { category in
                let items = MatteTransition.allCases.filter { $0.category == category }
                if category == .standard {
                    ForEach(items) { Text($0.label).tag($0) }
                } else {
                    Section(category.rawValue) {
                        ForEach(items) { Text($0.label).tag($0) }
                    }
                }
            }
        }
        .help("Wie die Balken beim Ein-/Ausschalten und beim Wechsel des Passe-partout-Formats erscheinen – im Stream und in der Vorschau.")
        TransitionSummary(text: transition.summary)
        DurationSlider(value: $model.transitionDuration, range: transition.durationRange,
                       defaultValue: transition.defaultDuration,
                       help: "Wird je Übergang gespeichert. Doppelklick auf „Dauer“: Standard (\(transition.defaultDuration.formatted(.number.precision(.fractionLength(1)))) s)")
        TransitionTestRow(title: model.demoPlaying ? "Stopp" : "Testen (nur Vorschau)",
                          systemImage: model.demoPlaying ? "stop.circle" : "play.circle",
                          test: TransitionTest(disabledReason: nil,
                                               help: model.passepartoutSetting == nil
                                                   ? "Spielt den Übergang nur in der Vorschau ab: aus → ein → aus. Der Stream ändert sich nicht. Ohne Live-Bild mit einem Testbild."
                                                   : "Spielt den Übergang nur in der Vorschau ab: aktuelles Format → Vergleichsformat → aktuelles. Der Stream ändert sich nicht. Ohne Live-Bild mit einem Testbild.") {
            if model.demoPlaying { model.stopTransitionDemo() } else { model.playTransitionDemo() }
        })
        if transition == .vignette, model.barColor.luminance > 0.35 {
            Label("Vignette wirkt nur mit dunkler Balkenfarbe.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .help("Bei heller Balkenfarbe sieht die Vignette wie ein Schleier aus. Die Balkenfarbe steht in den Einstellungen unter „Ausgabe“.")
        }
        if transition == .glitch {
            Label("Flackert stark – ungeeignet bei Fotosensibilität.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .help("Flackert kurz und stark – für lichtempfindliche Zuschauer (Fotosensibilität) ungeeignet.")
        }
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
            .help("Wie lange das Netz im Freeze zuerst einbricht (Drops, Hänger, bis es unscharf ist), bevor es sich ins Livebild erholt. 0 s: kein Vorlauf. Läuft „Verbindung bricht ein“ gerade, entfällt der Vorlauf: die Erholung übernimmt den Effekt und schaltet ihn aus. Doppelklick auf „Vorlauf“: \(FreezeTransition.recoveryPrerollDefault.formatted(.number.precision(.fractionLength(1)))) s")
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
        TransitionTestRow(title: "Testen", systemImage: "play.circle", test: test)
    }
}
