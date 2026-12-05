import AVFoundation
import LumixPTP
import SwiftUI

/// What the chosen webcam offers through AVFoundation on macOS.
struct WebcamControlsView: View {
    @EnvironmentObject var webcam: WebcamController

    var body: some View {
        let c = webcam.controls
        if !webcam.isRunning {
            Text("Webcam nicht aktiv").foregroundStyle(.secondary)
        } else {
            if c.focusModes.count > 1 {
                Picker("Fokus", selection: Binding(get: { c.focusMode }, set: { webcam.setFocusMode($0) })) {
                    ForEach(c.focusModes, id: \.self) { Text(WebcamControls.label($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if c.exposureModes.count > 1 {
                Picker("Belichtung", selection: Binding(get: { c.exposureMode }, set: { webcam.setExposureMode($0) })) {
                    ForEach(c.exposureModes, id: \.self) { Text(WebcamControls.label($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Fixiert: Die Webcam behält die aktuelle Belichtung.")
            }
            if c.whiteBalanceModes.count > 1 {
                Picker("Weißabgleich", selection: Binding(get: { c.whiteBalanceMode }, set: { webcam.setWhiteBalanceMode($0) })) {
                    ForEach(c.whiteBalanceModes, id: \.self) { Text(WebcamControls.label($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Fixiert: Die Webcam behält den aktuellen Weißabgleich.")
            }
            if c.torchAvailable {
                Toggle("Licht", isOn: Binding(get: { c.torchOn }, set: { webcam.setTorch($0) }))
            }
            if c.centerStageSupported {
                Toggle("Folgemodus (Center Stage)", isOn: Binding(get: { c.centerStageOn }, set: { webcam.setCenterStage($0) }))
                    .help("Systemweite Einstellung: gilt für alle Apps, die diese Kamera nutzen.")
            }
            if webcam.supportsPointOfInterest {
                Text("Klick in die Vorschau setzt den Mess-/Fokuspunkt der Webcam.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if c.isEmpty {
                Label("Diese Webcam bietet unter macOS keine Einstellungen an.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Sie wird nur als Quelle genutzt. Belichtung, Farbe und Kontrast lassen sich im Tab „Bild“ (Regler und LUT) anpassen.")
            }
            Button("Videoeffekte des Systems …") { webcam.showVideoEffects() }
                .help("Öffnet das Videoeffekte-Menü von macOS (Porträt, Studiolicht, Folgemodus, Reaktionen – je nach Kamera). Diese Effekte kann nur der Nutzer dort schalten.")
            Button("Neu einlesen") { webcam.readControls() }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

/// Turning points of a loop freeze: ping-pong or forward only, hold and braking.
struct LoopTurnControls: View {
    @Binding var playback: LoopPlayback

    var body: some View {
        Picker("Wendepunkte", selection: $playback.mode) {
            ForEach(LoopPlayback.Mode.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .help("Hin und zurück: vorwärts, dann rückwärts – nie ein Sprung. Nur vorwärts: am Ende kurz halten, dann von vorn; der Sprung zum Anfang wird in 0,3 s weich überblendet, damit er nicht wie ein Schnitt wirkt.")
        LabeledContent {
            HStack {
                Slider(value: $playback.hold, in: LoopPlayback.holdRange, step: 0.1)
                Text(playback.hold.formatted(.number.precision(.fractionLength(1))) + " s")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text("Halten")
        }
        .help("So lange steht das Bild an jedem Wendepunkt still.")
        LabeledContent {
            HStack {
                Slider(value: $playback.braking, in: 0 ... 1)
                Text(playback.braking == 0 ? "aus" : "\(Int((playback.braking * 100).rounded())) %")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text("Abbremsen")
        }
        .help("0 = wie bisher ohne Abbremsen. Höher: Die Schleife wird zu den Enden hin weich langsamer und läuft danach weich wieder an (bis 0,9 s, höchstens knapp die halbe Schleife). Zwischenbilder werden dabei überblendet.")
    }
}
