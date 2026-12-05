import AppKit
import SwiftUI

/// Sidebar tab "Passe-partout" (1.7.5): on/off, format, own ratio (taken over with ⏎), bar color and
/// the transition of the bars. The switch and the format menu beside it (live header, toolbar) stay as shortcuts;
/// all of these use the same model properties and keys.
struct PassepartoutTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section("Passe-partout") {
                PassepartoutToggle(style: .sidebar)
                Picker("Format", selection: $model.passepartoutFormat) {
                    ForEach(AppModel.passepartoutFormatChoices, id: \.self) { key in
                        Text(model.passepartoutChoiceLabel(key)).tag(key)
                    }
                }
                .help("Fenster innerhalb der Balken; wirkt live, mit dem gewählten Übergang. Weiter / zurück: \(AppShortcut.formatNext.label) / \(AppShortcut.formatPrevious.label).")
                PassepartoutCustomFields()
                BarColorRow()
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                BarsTransitionRows()
            } header: {
                Text("Übergang: Balken einblenden")
            }
        }
        .formStyle(.grouped)
    }

    /// What goes out right now.
    private var statusText: String {
        if !model.passepartout { return "Aus – die Kamera zeigt \(model.outputRatioLabel) ohne Balken." }
        if model.passepartoutSetting == nil {
            return "An, aber gleich dem Kameraformat \(model.outputRatioLabel): keine Balken."
        }
        return "Die Kamera zeigt \(model.outputRatioLabel) mit Balken, Fenster \(model.passepartoutLabel)."
    }
}

extension AppModel {
    /// Label of a passe-partout format choice (format picker of this tab and `PassepartoutFormatMenu`).
    func passepartoutChoiceLabel(_ key: String) -> String {
        if key == Self.passepartoutCustomKey {
            return "Eigenes (\(Self.ratioText(passepartoutCustomWidth, passepartoutCustomHeight)))"
        }
        if let slot = LumixCamShared.CustomSlot.allCases.first(where: { $0.key == key }) {
            return slot.uiName + (slotConfig(slot).map { "  (\($0.label))" } ?? "")
        }
        return key
    }
}

/// "Balken einblenden": transition of the passe-partout bars, with the preview demo.
struct BarsTransitionRows: View {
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
                .help("Bei heller Balkenfarbe sieht die Vignette wie ein Schleier aus. Die Balkenfarbe steht oben in diesem Tab.")
        }
        if transition == .glitch {
            Label("Flackert stark – ungeeignet bei Fotosensibilität.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .help("Flackert kurz und stark – für lichtempfindliche Zuschauer (Fotosensibilität) ungeeignet.")
        }
    }
}

/// Own passe-partout ratio. Typing changes nothing; ⏎ takes it over, leaving a field or Esc
/// puts back the last value taken over.
struct PassepartoutCustomFields: View {
    @EnvironmentObject var model: AppModel
    @State private var widthText = ""
    @State private var heightText = ""
    @FocusState private var focusedField: Field?
    private enum Field { case width, height }

    private static let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2)).grouping(.never)

    /// Number typed in a field; accepts both decimal comma and point ("2,35" or "2.35").
    private static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return Double(t)
    }

    /// Puts the last values taken over back into the fields.
    private func reset() {
        widthText = model.passepartoutCustomWidth.formatted(Self.numberFormat)
        heightText = model.passepartoutCustomHeight.formatted(Self.numberFormat)
    }

    /// ⏎: takes over both fields if valid (with the chosen transition), else resets them.
    private func commit() {
        if let w = Self.parse(widthText), let h = Self.parse(heightText) {
            model.commitPassepartoutCustom(width: w, height: h)
        }
        // Shows the numbers as stored – or the old ones if the input was invalid.
        reset()
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("Breite", text: $widthText)
                    .focused($focusedField, equals: .width)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                Text(":")
                TextField("Höhe", text: $heightText)
                    .focused($focusedField, equals: .height)
                    .frame(width: 64)
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .onSubmit(commit)
            .onExitCommand(perform: reset)
            // Leaving a field without ⏎ discards what was typed.
            .onChange(of: focusedField) { _, _ in reset() }
            .onAppear(perform: reset)
            .onChange(of: model.passepartoutCustomWidth) { _, _ in reset() }
            .onChange(of: model.passepartoutCustomHeight) { _, _ in reset() }
        } label: {
            Text("Eigenes Verhältnis")
            // The fields hold the ratio of the choice "Eigenes …" only, not the active format.
            if model.passepartoutFormat == AppModel.passepartoutCustomKey {
                Text("Breite : Höhe, ⏎ übernimmt")
            } else {
                Text("Nur für Format „Eigenes …“ – aktiv ist \(model.passepartoutChoiceLabel(model.passepartoutFormat))")
            }
        }
        .help("Format „Eigenes …“ des Passe-partouts: beliebiges positives Verhältnis, z. B. 10:1, 1:8, 32:9 oder 2.76:1, Komma oder Punkt. Erst ⏎ übernimmt den Wert (mit dem gewählten Übergang); Esc oder Verlassen des Feldes verwirft die Eingabe.")
        if !model.passepartoutCustomValid {
            Text("Ungültige Eingabe (Breite und Höhe müssen größer als 0 sein) – es bleibt \(model.passepartoutLabel).")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

/// Color of all bars (passe-partout and the edges of "Ganzes Bild"), with a reset to black.
struct BarColorRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        LabeledContent("Balkenfarbe") {
            HStack(spacing: 8) {
                if model.barColor != .black {
                    Button("Schwarz") { model.barColor = .black }
                        .help("Balkenfarbe auf Schwarz zurücksetzen.")
                }
                ColorPicker("Balkenfarbe", selection: barColorBinding, supportsOpacity: false)
                    .labelsHidden()
            }
        }
        .help("Farbe aller Balken (Passe-partout und Ränder bei „Ganzes Bild“), auch außerhalb eines Übergangs.")
    }

    private var barColorBinding: Binding<Color> {
        Binding {
            Color(.sRGB, red: model.barColor.r, green: model.barColor.g, blue: model.barColor.b)
        } set: { color in
            guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
            let new = BarColor(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
            if new != model.barColor { model.barColor = new }
        }
    }
}
