import AppKit
import SwiftUI

/// Output: camera format of the virtual camera, fill or whole picture, custom cameras A/B. The
/// passe-partout (own ratio, bar color, transition) is in the sidebar tab "Passe-partout".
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
                .help("Füllen: Das Format wird ganz ausgefüllt, was übersteht, wird abgeschnitten. Ganzes Bild: Das ganze Kamerabild ist zu sehen, mit Rändern in der Balkenfarbe (Tab „Passe-partout“). Mit Passe-partout gilt das für das Fenster innerhalb der Balken.")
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
                Label("Passe-partout an/aus, Format, eigenes Verhältnis, Balkenfarbe (auch für die Ränder bei „Ganzes Bild“) und Übergang: im Hauptfenster, Seitenleiste › Passe-partout (\(SidebarTab.passepartout.shortcut?.label ?? "")).", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
