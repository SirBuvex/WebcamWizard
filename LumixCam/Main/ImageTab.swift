import LumixPTP
import SwiftUI

/// Sidebar tab "Bild": photo style, output profile, adjustments, LUT (browser sheet), reset.
struct ImageTab: View {
    @EnvironmentObject var model: AppModel
    @State private var showLUTBrowser = false

    var body: some View {
        Form {
            if model.source == .lumix, let style = model.photoStyle, !style.allowed.isEmpty {
                Section("Kamera") {
                    Picker("Bildstil der Kamera", selection: Binding(
                        get: { style.current },
                        set: { v in Task { await model.set(.photoStyle, to: v) } }
                    )) {
                        if !style.allowed.contains(style.current) {
                            Text(LumixSetting.photoStyle.format(style.current)).tag(style.current)
                        }
                        ForEach(style.allowed, id: \.self) { v in
                            Text(LumixSetting.photoStyle.format(v)).tag(v)
                        }
                    }
                    .help("Farbraum, den die Kamera liefert, z. B. V-Log oder ARRI LogC3. Wird direkt an der Kamera umgestellt.")
                    Picker("Ausgabeprofil", selection: $model.outputProfile) {
                        ForEach(AppModel.OutputProfile.allCases) { Text($0.label).tag($0) }
                    }
                    .help("Rec.709: Liefert die Kamera V-Log oder ARRI LogC3, wandelt die App das Bild automatisch in ein normales Rec.709-Bild um. Eine geladene LUT wirkt danach zusätzlich als Look.")
                    if let profile = model.activeConversion {
                        Label("Wandle \(profile.name) → Rec.709 um", systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if model.cameraSendsLog && model.activeConversion == nil && (model.adjustments.lut == nil || !model.adjustments.enabled) {
                        Label("Die Kamera liefert ein Log-Bild – „Rec.709“ wählen oder eine LUT laden.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("Die Kamera liefert ein Log-Bild (\(LumixSetting.photoStyle.format(style.current))). Für ein normales Bild „Ausgabeprofil: Rec.709“ wählen oder eine passende LUT laden.")
                    }
                }
            }

            Section {
                Toggle("Bildanpassung aktiv", isOn: $model.adjustments.enabled)
                    .help("Wirkt auf Vorschau und virtuelle Kamera, auch während eines Freeze.")
                Group {
                    AdjustmentSlider(title: "Kontrast", value: $model.adjustments.contrast, range: 0.5 ... 1.5, neutral: 1,
                                     format: { String(format: "%+.0f %%", ($0 - 1) * 100) })
                    AdjustmentSlider(title: "Helligkeit", value: $model.adjustments.brightness, range: -0.3 ... 0.3, neutral: 0,
                                     format: { String(format: "%+.0f %%", $0 / 0.3 * 100) })
                    AdjustmentSlider(title: "Sättigung", value: $model.adjustments.saturation, range: 0 ... 2, neutral: 1,
                                     format: { String(format: "%+.0f %%", ($0 - 1) * 100) })
                    LabeledContent("LUT") {
                        HStack {
                            Text(model.lutName ?? "Keine")
                                .foregroundStyle(model.lutName == nil ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Durchsuchen …") { showLUTBrowser = true }
                                .help("LUTs im Format .cube (3D), z. B. eine V-Log→Rec.709-LUT, wenn die Kamera in Log aufnimmt.")
                            if model.lutName != nil {
                                Button { model.removeLUT() } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.borderless)
                                    .help("LUT entfernen")
                            }
                        }
                    }
                    if model.lutName != nil {
                        AdjustmentSlider(title: "LUT-Stärke", value: $model.adjustments.lutIntensity, range: 0 ... 1, neutral: 1,
                                         format: { String(format: "%.0f %%", $0 * 100) })
                    }
                }
                .disabled(!model.adjustments.enabled)
            } header: {
                HStack {
                    Text("Bildanpassung")
                    Spacer()
                    Button("Zurücksetzen") { model.resetAdjustments() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .help("Kontrast, Helligkeit und Sättigung auf neutral; die LUT bleibt geladen")
                }
            } footer: {
                if !model.adjustments.enabled {
                    Text("Regler und LUT wirken erst mit „Bildanpassung aktiv“.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showLUTBrowser) {
            LUTBrowser(library: model.lutLibrary).environmentObject(model)
        }
    }
}
