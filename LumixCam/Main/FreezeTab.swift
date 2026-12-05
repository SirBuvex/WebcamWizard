import SwiftUI

/// Sidebar tab "Freeze": kind, loop, freeze transitions, alignment aid, gallery folder.
/// The passe-partout bars transition is in `PassepartoutTab`.
struct FreezeTab: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: FreezeLibrary
    @AppStorage("freezeLoopFineTuningExpanded") private var fineTuningExpanded = false

    var body: some View {
        Form {
            Section("Freeze") {
                Picker("Art", selection: $model.freezeMode) {
                    ForEach(AppModel.FreezeMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Standbild: das letzte Bild. Kurze Schleife: die letzten Sekunden laufen in einer Schleife; dafür puffert die App laufend die letzten Sekunden. Format, Passe-partout, LUT, Bildregler und Effekte gelten auch für einen Freeze und lassen sich währenddessen ändern.")
                if model.freezeMode == .loop {
                    LabeledContent {
                        HStack {
                            Slider(value: $model.loopSeconds, in: 1 ... LoopRecorder.maxSeconds, step: 0.5)
                            Text(model.loopSeconds.formatted(.number.precision(.fractionLength(1))) + " s")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    } label: {
                        Text("Länge der Schleife")
                    }
                    .help("So viele Sekunden vor dem Drücken von Freeze laufen in der Schleife.")
                }
                DisclosureGroup("Feintuning der Schleife", isExpanded: $fineTuningExpanded) {
                    LoopTurnControls(playback: $model.loopPlayback)
                }
                .help("Wendepunkte, Halten und Abbremsen – gelten auch für Schleifen aus der Galerie.")
            }

            TransitionsSection()

            Section("Ausrichthilfe (nur Vorschau)") {
                AlignmentAidControls()
            }

            Section {
                HStack {
                    Text(library.items.count == 1 ? "1 Freeze in der Galerie" : "\(library.items.count) Freezes in der Galerie")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Im Finder zeigen") { library.revealInFinder() }
                        .help("Ordner der gespeicherten Freezes im Finder zeigen")
                }
            }
        }
        .formStyle(.grouped)
    }
}
