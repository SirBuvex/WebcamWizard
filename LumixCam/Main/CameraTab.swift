import LumixPTP
import SwiftUI

/// Sidebar tab "Kamera": Lumix (exposure on top, live view, focus) or the webcam's controls.
struct CameraTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            if model.source == .lumix {
                LumixCameraSections()
            } else {
                Section("Webcam") { WebcamControlsView() }
            }
        }
        .formStyle(.grouped)
    }
}

/// The Lumix sections of the camera tab.
private struct LumixCameraSections: View {
    @EnvironmentObject var model: AppModel

    private var connected: Bool { model.cameraName != nil }

    var body: some View {
        Section {
            ExposureControls()
        } header: {
            HStack {
                Text("Belichtung")
                Spacer()
                ExposureRefreshButton()
            }
        }

        Section("Live View") {
            Toggle("Live View", isOn: Binding(
                get: { model.liveViewOn },
                set: { on in Task { await model.setLiveView(on) } }
            ))
            .disabled(!connected || model.changingSize)
            .help(connected ? "Live-Bild der Kamera an oder aus" : "Keine Kamera verbunden")
            if !connected {
                Text("Keine Kamera verbunden").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = model.connectionProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .help(problem)
            }
        }

        Section("Fokus & Anzeige") { LumixFocusDisplayControls() }

        if connected, model.setting(.afMode) != nil || model.setting(.afArea) != nil {
            Section("Fokusmodus") { FocusModeControls() }
        }

        Section("Diagnose") { CameraReportControls() }
    }
}

/// "Kamera-Bericht exportieren…": read-only diagnostic data for owners of other Lumix models.
private struct CameraReportControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let connected = model.cameraName != nil
        HStack {
            Button("Kamera-Bericht exportieren…") { Task { await model.exportCameraReport() } }
                .disabled(!connected || model.reportRunning)
                .help(connected
                      ? "Liest Modell, Firmware und unterstützte Befehle aus und sichert sie als Textdatei. Die Kamera wird dabei nicht verstellt."
                      : "Keine Kamera verbunden")
            if model.reportRunning {
                ProgressView().controlSize(.small)
            }
        }
        Text("Für andere Lumix-Modelle: Der Bericht hilft uns, deine Kamera zu unterstützen. Er enthält keine Bilder und keine Seriennummer.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// "Neu lesen": reads all values from the camera again.
struct ExposureRefreshButton: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Button { Task { await model.refreshSettings() } } label: {
            Image(systemName: "arrow.clockwise").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(model.cameraName == nil)
        .help(model.cameraName == nil ? "Keine Kamera verbunden" : "Werte neu von der Kamera lesen")
        .accessibilityLabel("Neu lesen")
    }
}

/// Lumix exposure: wheels, last error, exposure compensation, white balance wheel and mode, and
/// the remaining settings without a wheel. Used in the camera tab and the toolbar popover.
struct ExposureControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.cameraName == nil {
            Text("Keine Kamera verbunden").foregroundStyle(.secondary)
        } else {
            ExposureWheelsPanel(shutter: model.wheelData(.shutter),
                                aperture: model.wheelData(.aperture),
                                iso: model.wheelData(.iso),
                                shutterAngle: model.wheelData(.shutterAngle),
                                cameraFPS: model.cameraFPS,
                                recordingFPS: model.recordingFPS,
                                revision: model.settingsRevision) { setting, value in
                Task { await model.set(setting, to: value) }
            }
            .listRowInsets(EdgeInsets())

            if let error = model.lastCommandError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if let ev = model.setting(.exposureCompensation) {
                ExposureCompensationPanel(current: ev.current, allowed: ev.allowed,
                                          revision: model.settingsRevision) { value in
                    Task { await model.set(.exposureCompensation, to: value) }
                }
                .listRowInsets(EdgeInsets())
                .padding(.top, 12)
            }

            WhiteBalanceWheelPanel(current: model.whiteBalanceChoice,
                                   kelvinRange: model.kelvinRange,
                                   revision: model.settingsRevision) { choice in
                Task { await model.setWhiteBalance(choice) }
            }
            .listRowInsets(EdgeInsets())
            .padding(.top, 12)

            if !model.whiteBalancePresets.isEmpty {
                Picker("Weißabgleich-Modus", selection: Binding(
                    get: { model.whiteBalanceMode.map { AppModel.kelvinModes.contains($0) ? UInt32(0) : $0 } ?? 0 },
                    set: { v in if v != 0 { Task { await model.setWhiteBalanceMode(v) } } }
                )) {
                    if model.whiteBalanceMode.map(AppModel.kelvinModes.contains) ?? true {
                        Text("Farbtemperatur (Rad)").tag(UInt32(0))
                    }
                    ForEach(model.whiteBalancePresets, id: \.self) { v in
                        Text(LumixSetting.whiteBalance.format(v)).tag(v)
                    }
                }
            }

            // Remaining settings without a wheel.
            ForEach(model.settings.filter { !AppModel.wheelSettings.contains($0.setting) }) { state in
                if state.allowed.isEmpty {
                    LabeledContent(state.setting.label, value: state.setting.format(state.current))
                } else {
                    Picker(state.setting.label, selection: Binding(
                        get: { state.current },
                        set: { v in Task { await model.set(state.setting, to: v) } }
                    )) {
                        if !state.allowed.contains(state.current) {
                            Text(state.setting.format(state.current)).tag(state.current)
                        }
                        ForEach(state.allowed, id: \.self) { v in
                            Text(state.setting.format(v)).tag(v)
                        }
                    }
                }
            }
        }
    }
}

/// Autofocus, AF OFF, zebras, peaking, AF area in the preview and "zur Mitte".
private struct LumixFocusDisplayControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let connected = model.cameraName != nil
        HStack {
            Button("Autofokus auslösen") { Task { await model.autofocus() } }
                .help(connected ? "Autofokus einmal auslösen" : "Keine Kamera verbunden")
            Spacer()
            AFOffButton(active: model.afOff) { Task { await model.toggleAFOff() } }
        }
        .disabled(!connected)
        if let zebra = model.setting(.zebra) {
            Picker("Zebras", selection: Binding(
                get: { zebra.current },
                set: { v in Task { await model.set(.zebra, to: v) } }
            )) {
                ForEach(zebra.allowed.isEmpty ? [zebra.current] : zebra.allowed.sorted(), id: \.self) { v in
                    Text(LumixSetting.zebra.format(v)).tag(v)
                }
            }
            .help("Zebras der Kamera. Sie erscheinen im Live-Bild – also auch in der virtuellen Kamera.")
        }
        if let peaking = model.setting(.focusPeaking) {
            Toggle("Focus Peaking", isOn: Binding(
                get: { peaking.current != 0 },
                set: { on in Task { await model.set(.focusPeaking, to: on ? 1 : 0) } }
            ))
            .help("Focus Peaking der Kamera. Es erscheint im Live-Bild – also auch in der virtuellen Kamera.")
        }
        if model.setting(.zebra).map({ $0.current != 0 }) == true || model.setting(.focusPeaking).map({ $0.current != 0 }) == true {
            Label("Zebras/Peaking sind auch im Call zu sehen.", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("Zebras und Peaking sind Teil des Live-Bilds und damit auch in Zoom, Teams usw. zu sehen.")
        }
        Toggle("Fokusfeld in der Vorschau zeigen", isOn: $model.showAFArea)
            .help(model.afOff ? "AF OFF aktiv. Klick in die Vorschau schaltet AF wieder ein." : "Klick in die Vorschau setzt das Fokusfeld.")
        Button("Fokusfeld zur Mitte") { Task { await model.resetAFArea() } }
            .disabled(!connected || model.afOff)
            .help(!connected ? "Keine Kamera verbunden" : (model.afOff ? "Nicht bei AF OFF" : "Fokusfeld in die Bildmitte setzen"))
    }
}

/// Focus mode, AF mode and subject detection of the camera (AF config group 0x02000070).
/// Lists come from the camera; values it does not offer are not shown.
struct FocusModeControls: View {
    @EnvironmentObject var model: AppModel

    private func binding(_ s: LumixSetting) -> Binding<UInt32> {
        Binding(get: { model.setting(s)?.current ?? 0 },
                set: { v in Task { await model.set(s, to: v) } })
    }

    private static func shortFocusModeName(_ raw: UInt32) -> String {
        switch raw {
        case 0: return "AF"
        case 1: return "Makro"
        case 2: return "Makro D"
        case 3: return "MF"
        case 4: return "AFS"
        case 5: return "AFC"
        case 6: return "AFF"
        default: return "\(raw)"
        }
    }

    private var focusError: String? {
        guard let error = model.lastCommandError else { return nil }
        let labels = [LumixSetting.afMode, .afArea, .afDetection, .afSubject, .afSubjectParts].map(\.label)
        return labels.contains { error.hasPrefix($0 + ":") || error.hasPrefix($0 + " ") } ? error : nil
    }

    var body: some View {
        if model.setting(.afMode) != nil {
            let modes = model.focusChoices(.afMode)
            Picker("Fokusmodus", selection: binding(.afMode)) {
                ForEach(modes, id: \.self) { v in
                    Text(modes.count <= 5 ? Self.shortFocusModeName(v) : LumixSetting.afMode.format(v)).tag(v)
                }
            }
            .pickerStyle(.segmented)
            .help("AFS: Fokus wird einmal gesetzt. AFC: Fokus wird laufend nachgeführt (für Video und Bewegung). AFF: Kamera entscheidet. MF: manuell am Objektiv.")
        }
        if model.setting(.afArea) != nil {
            Picker("AF-Modus", selection: binding(.afArea)) {
                ForEach(model.focusChoices(.afArea), id: \.self) { v in
                    Text(LumixSetting.afArea.format(v)).tag(v)
                }
            }
            .help("Wo die Kamera scharfstellt: Verfolgung, gesamtes Feld, Zone, 1-Feld oder Punkt. Das Fokusfeld lässt sich bei 1-Feld und Zone per Klick in die Vorschau setzen.")
        }
        if model.setting(.afDetection) != nil {
            Toggle("Motiverkennung", isOn: Binding(
                get: { model.subjectDetectionOn },
                set: { on in Task { await model.set(.afDetection, to: on ? 1 : 0) } }
            ))
            .help("Die Kamera erkennt Menschen, Tiere oder Fahrzeuge und stellt automatisch auf sie scharf.")
        }
        if model.setting(.afSubject) != nil {
            Picker("Erkennen", selection: binding(.afSubject)) {
                ForEach(model.focusChoices(.afSubject), id: \.self) { v in
                    Text(LumixSetting.afSubject.format(v)).tag(v)
                }
            }
            .disabled(!model.subjectDetectionOn)
            .help(model.subjectDetectionOn ? "Welche Motive erkannt werden" : "Nur mit Motiverkennung")
        }
        if model.setting(.afSubjectParts) != nil {
            let parts = model.focusChoices(.afSubjectParts)
            if parts.count > 1 {
                Picker("Erkennungsbereich", selection: binding(.afSubjectParts)) {
                    ForEach(parts, id: \.self) { v in
                        Text(LumixSetting.afSubjectParts.format(v)).tag(v)
                    }
                }
                .disabled(!model.subjectDetectionOn)
                .help("Worauf innerhalb des Motivs scharfgestellt wird, z. B. Auge/Gesicht/Körper oder nur Auge/Gesicht. Nur mit Motiverkennung.")
            }
        }
        if model.manualFocus {
            Label("MF: Die Kamera stellt nicht selbst scharf.", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("AF-Modus und Motiverkennung wirken erst wieder mit AFS/AFC.")
        }
        if let focusError {
            Label(focusError, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}
