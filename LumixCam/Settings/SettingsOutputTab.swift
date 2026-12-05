import AppKit
import SwiftUI

/// Output: camera format of the virtual camera, fill or whole picture, custom cameras A/B, own
/// passe-partout ratio and bar color.
struct SettingsOutputTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SettingsForm {
            Section("Kameraformat") {
                Picker("Seitenverhältnis", selection: $model.outputAspect) {
                    ForEach(LumixCamShared.presets) { p in
                        Text("\(p.label)  (\(p.format.width)×\(p.format.height))").tag(p.label)
                    }
                    Section(LumixCamShared.CustomSlot.uiGroupTitle) {
                        ForEach(LumixCamShared.CustomSlot.allCases) { slot in
                            Text(slot.uiName + (model.slotConfig(slot).map { "  (\($0.label))" } ?? "")).tag(slot.key)
                        }
                    }
                }
                .help("Seitenverhältnis der virtuellen Kamera: Für jedes gibt es eine eigene Kamera „\(LumixCamShared.deviceName) …“ mit genau diesem Format. \(LumixCamShared.CustomSlot.a.uiName) und \(LumixCamShared.CustomSlot.b.uiName) sind immer vorhanden – so lässt sich in der Videocall-App zwischen zwei eigenen Verhältnissen umschalten.")
                Picker("Bild im Format", selection: $model.outputFill) {
                    Text("Füllen").tag(true)
                    Text("Ganzes Bild").tag(false)
                }
                .pickerStyle(.segmented)
                .help("Füllen: Das Format wird ganz ausgefüllt, was übersteht, wird abgeschnitten. Ganzes Bild: Das ganze Kamerabild ist zu sehen, mit Rändern in der Balkenfarbe. Mit Passe-partout gilt das für das Fenster innerhalb der Balken.")
                Label("Im Call die Kamera „\(model.outputCameraName)“ wählen.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(callHelp)
                if !model.lockedCameras.isEmpty {
                    Label("Außerdem in Benutzung (mit der Einstellung beim Öffnen): " + model.lockedCameras.map { t in
                        "„\(model.cameraName(for: t.format))“ (\(t.fill ? "zugeschnitten" : "ganzes Bild")\(model.passepartoutSetting != nil && t.format == model.outputFormat ? ", Passe-partout \(model.passepartoutLabel)" : ""))"
                    }.joined(separator: ", "), systemImage: "video.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Diese Kameras behalten ihre Einstellung, bis die Videocall-App sie schließt.")
                }
            }
            Section(LumixCamShared.CustomSlot.uiGroupTitle) {
                SettingsSlotFields(slot: .a, width: $model.customRatioWidth, height: $model.customRatioHeight)
                SettingsSlotFields(slot: .b, width: $model.customBRatioWidth, height: $model.customBRatioHeight)
            }
            Section("Passe-partout") {
                SettingsPassepartoutCustomFields()
                SettingsBarColorRow()
            }
        }
    }

    /// What the call shows and when a change applies (tooltip of the one visible sentence).
    private var callHelp: String {
        if model.passepartout {
            return "Die Kamera zeigt \(model.outputRatioLabel)\(model.passepartoutSetting != nil ? " mit Balken für \(model.passepartoutLabel)" : " (Passe-partout gleich dem Kameraformat: keine Balken)"). Balken und Passe-partout-Format ändern sich darin live; ein anderes Kameraformat gilt erst für neu geöffnete Kameras."
        }
        return "Ein Wechsel des Kameraformats gilt nur für neu geöffnete Kameras: Eine Kamera, die gerade genutzt wird, bleibt unverändert, bis die App sie schließt."
    }
}

/// Width : height of custom camera A or B, with the resulting size and the real camera name.
struct SettingsSlotFields: View {
    @EnvironmentObject var model: AppModel
    let slot: LumixCamShared.CustomSlot
    @Binding var width: Double
    @Binding var height: Double

    private static let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2)).grouping(.never)

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("Breite", value: $width, format: Self.numberFormat)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                Text(":")
                TextField("Höhe", value: $height, format: Self.numberFormat)
                    .frame(width: 64)
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
        } label: {
            Text(slot.uiName)
            Text("Breite : Höhe")
        }
        .help("Verhältnis wie 5:4 oder 2.35:1, oder Pixelmaße wie 1280:1024 (480–2560 Pixel, hochkant höchstens 1920 hoch). Mit ⏎ übernehmen. Die Pixelmaße weichen ggf. um 2–4 Pixel ab, damit A, B und die Voreinstellungen unterscheidbar bleiben. Eine Kamera, die gerade genutzt wird, bekommt den neuen Namen erst nach dem Schließen; manche Apps (z. B. Discord) zeigen ihn erst nach einem Neustart.")
        status
    }

    /// Resulting size and camera name, or the invalid-input note.
    private var status: some View {
        Group {
            if let c = model.slotConfig(slot) {
                // The name the system really publishes (CoreMediaIO), if it differs: the camera
                // is still streamed with its old setting and gets the new name once closed.
                if let published = model.publishedSlotNames[slot], published != c.name {
                    Text("Ausgabe \(c.format.width)×\(c.format.height) – Kamera heißt noch „\(published)“, neuer Name „\(c.name)“ nach dem Schließen in der Videocall-App.")
                        .foregroundStyle(.orange)
                } else {
                    Text("Ausgabe \(c.format.width)×\(c.format.height) – Kamera „\(c.name)“.")
                }
            } else {
                Text("Ungültige Eingabe – \(slot.uiName) bleibt beim alten Verhältnis\(model.chosenSlot == slot ? ", ausgegeben wird 16:9" : "").")
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Own passe-partout ratio. Typing changes nothing; ⏎ takes it over, leaving a field or Esc
/// puts back the last value taken over.
struct SettingsPassepartoutCustomFields: View {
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
            Text("Breite : Höhe, ⏎ übernimmt")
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
struct SettingsBarColorRow: View {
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
