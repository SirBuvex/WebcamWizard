import AppKit
import LumixPTP
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var installer: ExtensionInstaller

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                PreviewView()
                Divider()
                LogView()
                    .frame(height: 110)
            }
            .frame(minWidth: 520)

            SettingsPanel()
                .frame(minWidth: 400, idealWidth: 460, maxWidth: 560)
        }
        .frame(minWidth: 960, minHeight: 640)
    }
}

struct PreviewView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var preview: PreviewState
    @EnvironmentObject var webcam: WebcamController

    var body: some View {
        ZStack {
            Color.black
            if let output = preview.output {
                // With AF OFF there is no active AF area, so no frame. A click turns AF back on
                // and puts the AF area there.
                OutputFramePreview(frame: output,
                                   afArea: model.source == .lumix && model.showAFArea && !model.afOff && !model.demoPlaying && !model.freezeActive ? model.afArea : nil,
                                   onTap: model.freezeActive ? nil : { x, y in model.previewTapped(x: x, y: y) },
                                   mirror: model.mirror)
                    .padding(12)
            } else {
                VStack(spacing: 8) {
                    if model.source == .lumix && model.liveViewStarting {
                        ProgressView().controlSize(.large)
                    } else {
                        Image(systemName: "camera").font(.system(size: 40))
                    }
                    Text(placeholderText)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .padding()
            }
        }
        .overlay {
            if model.freezeActive {
                // Unmistakable: the stream shows a freeze, not the live picture.
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.cyan, lineWidth: 5)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            if model.freezeActive {
                Label(model.activeFreezeIsLoop ? "FREEZE – Schleife wird gesendet" : "FREEZE – Standbild wird gesendet", systemImage: "snowflake")
                    .font(.headline)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.cyan, in: Capsule())
                    .foregroundStyle(.black)
                    .padding(.top, 14)
            }
        }
        .overlay(alignment: .topTrailing) {
            // While frozen: the real live picture, small, so you see what happens meanwhile.
            if model.freezeActive, let live = preview.image {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live (nicht gesendet)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    Image(decorative: live, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(x: model.mirror ? -1 : 1, y: 1)
                        .frame(width: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(6)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                .padding(18)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            FreezeButton().padding(14)
        }
        .overlay(alignment: .topLeading) {
            if model.demoPlaying {
                Label("Vorschau: Übergang „\(model.passepartoutTransition.label)“ – der Stream bleibt unverändert", systemImage: "play.fill")
                    .font(.caption)
                    .padding(6)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.white)
                    .padding(8)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if (model.source == .lumix ? model.liveViewOn : webcam.isRunning), let image = preview.image {
                Text(String(format: "%@ %d×%d  ·  %.0f fps  ·  Ausgabe %@", model.source == .lumix ? "Lumix" : "Webcam",
                            image.width, image.height, preview.fps, outputLabel))
                    .font(.caption.monospacedDigit())
                    .padding(6)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.white)
                    .padding(8)
            }
        }
    }

    private var outputLabel: String {
        let f = model.outputFormat
        let fill = model.outputFill ? "zugeschnitten" : "ganzes Bild"
        if model.passepartoutSetting != nil {
            return "\(model.outputRatioLabel) (\(f.width)×\(f.height)) mit Passe-partout \(model.passepartoutLabel), \(fill)"
        }
        return "\(model.outputRatioLabel) (\(f.width)×\(f.height)), \(fill)"
    }

    private var placeholderText: String {
        if model.source.webcamID != nil {
            return webcam.status.isEmpty ? "Webcam startet …" : webcam.status
        }
        if model.cameraName == nil { return "Kamera per USB anschließen und USB-Modus „PC(Tether)“ wählen" }
        if model.liveViewStarting { return "Live View startet …" }
        if let problem = model.connectionProblem { return problem }
        return "Live View ist aus"
    }
}

/// "[ ] AF / OFF" badge like in LUMIX Tether; highlighted while AF OFF is active.
struct AFOffButton: View {
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "viewfinder")
                VStack(spacing: 1) {
                    Text("AF").font(.caption.weight(.semibold))
                    Text("OFF")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .background(active ? Color.accentColor : Color.secondary.opacity(0.25), in: Capsule())
                        .foregroundStyle(active ? Color.white : Color.primary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(active ? "AF OFF aktiv – Autofokus pausiert. Klicken zum Aufheben." : "AF OFF: Autofokus pausieren (wie die AF-OFF-Taste der Kamera)")
        .accessibilityLabel("AF OFF")
        .accessibilityValue(active ? "an" : "aus")
    }
}

/// Corner brackets like the camera's AF frame.
struct AFFrame: Shape {
    func path(in r: CGRect) -> Path {
        let l = min(r.width, r.height) * 0.22
        var p = Path()
        for (corner, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                                 (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: corner.x + dx * l, y: corner.y))
            p.addLine(to: corner)
            p.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * l))
        }
        return p
    }
}

/// Shows exactly what the virtual camera gets: the frame drawn by the app's preview renderer
/// (same drawing as the stream, incl. bars and transitions, reduced size), with a white edge.
/// The AF frame and clicks map to the camera image inside it.
struct OutputFramePreview: View {
    let frame: PreviewFrame
    var afArea: AFArea? = nil
    /// Click on the image: point in camera coordinates (0…1000), mirroring already undone.
    var onTap: ((Int, Int) -> Void)? = nil
    let mirror: Bool

    var body: some View {
        GeometryReader { geo in
            let out = fitted(aspect: Double(frame.image.width) / Double(frame.image.height), in: geo.size)
            let fit = CGRect(x: out.minX + frame.imageRect.minX * out.width, y: out.minY + frame.imageRect.minY * out.height,
                             width: frame.imageRect.width * out.width, height: frame.imageRect.height * out.height)
            let window = CGRect(x: out.minX + frame.windowRect.minX * out.width, y: out.minY + frame.windowRect.minY * out.height,
                                width: frame.windowRect.width * out.width, height: frame.windowRect.height * out.height)
            ZStack(alignment: .topLeading) {
                Image(decorative: frame.image, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: out.width, height: out.height)
                    .offset(x: out.minX, y: out.minY)
                edge(out)
                afFrame(fit, clip: window.intersection(out))
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in tap(point, fit: fit, area: fit.intersection(window).intersection(out)) }
        }
        .help("Klicken: Fokusfeld der Kamera dorthin setzen")
    }

    private func edge(_ r: CGRect) -> some View {
        Rectangle()
            .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
            .shadow(color: .black.opacity(0.8), radius: 2)
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
    }

    /// AF area reported by the camera (0…1000 of the image), mirrored like the image; only
    /// inside the visible window.
    @ViewBuilder
    private func afFrame(_ fit: CGRect, clip: CGRect) -> some View {
        if let af = afArea, !clip.isNull {
            let cx = mirror ? 1000 - af.x : af.x
            let w = fit.width * CGFloat(af.width) / 1000, h = fit.height * CGFloat(af.height) / 1000
            AFFrame()
                .stroke(Color.yellow, lineWidth: 2)
                .shadow(color: .black.opacity(0.7), radius: 1.5)
                .frame(width: w, height: h)
                .offset(x: fit.minX + fit.width * CGFloat(cx) / 1000 - w / 2,
                        y: fit.minY + fit.height * CGFloat(af.y) / 1000 - h / 2)
                .animation(.snappy(duration: 0.2), value: af)
                .mask(alignment: .topLeading) {
                    Rectangle().frame(width: clip.width, height: clip.height).offset(x: clip.minX, y: clip.minY)
                }
        }
    }

    private func tap(_ point: CGPoint, fit: CGRect, area: CGRect) {
        guard let onTap, !area.isNull, area.contains(point), fit.width > 0, fit.height > 0 else { return }
        var x = (point.x - fit.minX) / fit.width * 1000
        let y = (point.y - fit.minY) / fit.height * 1000
        if mirror { x = 1000 - x }
        onTap(Int(x.rounded()), Int(y.rounded()))
    }

    private func fitted(aspect: Double, in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        var w = size.width, h = size.width / aspect
        if h > size.height { h = size.height; w = h * aspect }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

struct LogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.log) { line in
                        Text(line.display).font(.caption.monospaced()).textSelection(.enabled).id(line.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .onChange(of: model.log.last) { _, last in
                if let last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }
}

/// Slider with label, value readout and double-click-to-reset on the label.
struct AdjustmentSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let neutral: Double
    let format: (Double) -> String

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: $value, in: range)
                Text(format(value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
            }
        } label: {
            Text(title)
                .onTapGesture(count: 2) { value = neutral }
                .help("Doppelklick: zurück auf neutral")
        }
    }
}

struct SettingsPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var installer: ExtensionInstaller

    @State private var showLUTBrowser = false

    var body: some View {
        Form {
            Section("Quelle") { SourceSection() }

            Section("Ausgabe – Seitenverhältnis") { OutputFormatControls() }

            Section("Passe-partout") { PassepartoutControls() }

            Section {
                FreezeSection()
            } header: {
                Text("Freeze & Galerie")
            }

            if model.source == .lumix {
                lumixSections
            } else {
                Section("Webcam-Einstellungen") { WebcamControlsView() }
            }
            Section {
                if model.source == .lumix, let style = model.photoStyle, !style.allowed.isEmpty {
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
                        Label("Die Kamera liefert ein Log-Bild (\(LumixSetting.photoStyle.format(style.current))). Für ein normales Bild „Ausgabeprofil: Rec.709“ wählen oder eine passende LUT laden.",
                              systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Bildanpassung aktiv", isOn: $model.adjustments.enabled)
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
                    Text("Bild")
                    Spacer()
                    Button("Zurücksetzen") { model.resetAdjustments() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .help("Kontrast, Helligkeit und Sättigung auf neutral; die LUT bleibt geladen")
                }
            } footer: {
                Text("Wirkt auf Vorschau und virtuelle Kamera. LUTs im Format .cube (3D), z. B. eine V-Log→Rec.709-LUT, wenn die Kamera in Log aufnimmt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Virtuelle Kamera") {
                LabeledContent("Verbindung") {
                    Text(model.sinkConnected ? "Aktiv – „\(LumixCamShared.deviceName)“" : "Nicht installiert oder nicht aktiv")
                        .foregroundStyle(model.sinkConnected ? Color.green : Color.secondary)
                }
                if !model.sinkConnected {
                    Text("Ohne virtuelle Kamera sehen Zoom, Teams und FaceTime „\(LumixCamShared.deviceName)“ nicht. Zum Installieren braucht die App eine Signierung mit einem bezahlten Apple-Developer-Account (siehe README).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !installer.status.isEmpty {
                    Text(installer.status).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Installieren") { installer.activate() }
                    Button("Entfernen") { installer.deactivate() }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showLUTBrowser) {
            LUTBrowser(library: model.lutLibrary).environmentObject(model)
        }
    }

    @ViewBuilder private var lumixSections: some View {
            Section("Lumix – Fokus & Anzeige") {
                HStack {
                    Button("Autofokus auslösen") { Task { await model.autofocus() } }
                    Spacer()
                    AFOffButton(active: model.afOff) { Task { await model.toggleAFOff() } }
                }
                .disabled(model.cameraName == nil)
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
                    Label("Zebras und Peaking sind im Live-Bild und damit auch in Zoom, Teams usw. zu sehen.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Fokusfeld in der Vorschau zeigen", isOn: $model.showAFArea)
                HStack {
                    Text(model.afOff ? "AF OFF aktiv. Klick in die Vorschau schaltet AF wieder ein." : "Klick in die Vorschau setzt das Fokusfeld.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Fokusfeld zur Mitte") { Task { await model.resetAFArea() } }
                        .disabled(model.cameraName == nil || model.afOff)
                }
            }

            if model.cameraName != nil, model.setting(.afMode) != nil || model.setting(.afArea) != nil {
                Section("Fokus") { FocusModeControls() }
            }

            Section {
                if model.cameraName == nil {
                    Text("Keine Kamera").foregroundStyle(.secondary)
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

                    if let ev = model.settings.first(where: { $0.setting == .exposureCompensation }) {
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

                    // Remaining settings without a wheel (e.g. exposure compensation).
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
            } header: {
                HStack {
                    Text("Belichtung")
                    Spacer()
                    Button { Task { await model.refreshSettings() } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                        .buttonStyle(.borderless)
                        .disabled(model.cameraName == nil)
                        .help("Werte neu von der Kamera lesen")
                }
            }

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
                .help("Worauf innerhalb des Motivs scharfgestellt wird, z. B. Auge/Gesicht/Körper oder nur Auge/Gesicht.")
            }
        }
        if model.manualFocus {
            Label("MF: Die Kamera stellt nicht selbst scharf. AF-Modus und Motiverkennung wirken erst wieder mit AFS/AFC.",
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let focusError {
            Label(focusError, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

/// Transition of the passe-partout bars: preset, duration (per preset), bar color (global) and
/// "▶︎ Vorschau", which plays it in the app preview only.
struct TransitionControls: View {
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
        Text(transition.summary)
            .font(.caption)
            .foregroundStyle(.secondary)
        LabeledContent {
            HStack {
                Slider(value: $model.transitionDuration, in: transition.durationRange)
                Text(model.transitionDuration.formatted(.number.precision(.fractionLength(1))) + " s")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text("Dauer")
                .onTapGesture(count: 2) { model.transitionDuration = transition.defaultDuration }
                .help("Wird je Übergang gespeichert. Doppelklick: Standard (\(transition.defaultDuration.formatted(.number.precision(.fractionLength(1)))) s)")
        }
        HStack {
            ColorPicker("Balkenfarbe", selection: barColorBinding, supportsOpacity: false)
                .help("Farbe aller Balken (Passe-partout und Ränder bei „Ganzes Bild“), auch außerhalb des Übergangs. Gilt für alle Übergänge.")
            if model.barColor != .black {
                Button("Schwarz") { model.barColor = .black }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
        HStack {
            Button(model.demoPlaying ? "■ Stopp" : "▶︎ Vorschau") {
                if model.demoPlaying { model.stopTransitionDemo() } else { model.playTransitionDemo() }
            }
            .help(model.passepartoutSetting == nil
                  ? "Spielt den Übergang nur in der Vorschau ab: aus → ein → aus. Der Stream ändert sich nicht. Ohne Live View mit einem Testbild."
                  : "Spielt den Übergang nur in der Vorschau ab: aktuelles Format → Vergleichsformat → aktuelles. Der Stream ändert sich nicht. Ohne Live View mit einem Testbild.")
            Spacer()
        }
        if transition == .vignette, model.barColor.luminance > 0.35 {
            Label("Die Vignette wirkt nur mit dunklen Balkenfarben – bei heller Farbe sieht sie wie ein Schleier aus.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
        if transition == .glitch {
            Label("Flackert kurz und stark – für lichtempfindliche Zuschauer (Fotosensibilität) ungeeignet.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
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

/// Aspect ratio of the virtual camera (presets or the custom cameras A and B) and fill/bars.
struct OutputFormatControls: View {
    @EnvironmentObject var model: AppModel
    /// Fields of Preset A/B folded away by default; the state is remembered.
    @AppStorage("customRatioExpanded") private var customExpanded = false

    private static let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2)).grouping(.never)

    var body: some View {
        Picker("Seitenverhältnis der virtuellen Kamera", selection: $model.outputAspect) {
            ForEach(LumixCamShared.presets) { p in
                Text("\(p.label)  (\(p.format.width)×\(p.format.height))").tag(p.label)
            }
            Section(LumixCamShared.CustomSlot.groupTitle) {
                ForEach(LumixCamShared.CustomSlot.allCases) { slot in
                    Text(slot.displayName + (model.slotConfig(slot).map { "  (\($0.label))" } ?? "")).tag(slot.key)
                }
            }
        }
        .help("Für jedes Seitenverhältnis gibt es eine eigene virtuelle Kamera „\(LumixCamShared.deviceName) …“ mit genau diesem Format. „Preset A“ und „Preset B“ (\(LumixCamShared.CustomSlot.groupTitle)) sind immer vorhanden – so lässt sich in der Videocall-App zwischen zwei eigenen Verhältnissen umschalten.")
        // Unfold by itself only when A/B gets chosen while its input is invalid.
        .onChange(of: model.outputAspect) { _, _ in
            if let slot = model.chosenSlot, model.slotConfig(slot) == nil { customExpanded = true }
        }
        DisclosureGroup(LumixCamShared.CustomSlot.groupTitle, isExpanded: $customExpanded) {
            slotFields(.a, width: $model.customRatioWidth, height: $model.customRatioHeight)
            slotFields(.b, width: $model.customBRatioWidth, height: $model.customBRatioHeight)
        }
        // Folded: still show the short info for the chosen custom camera.
        if !customExpanded, let slot = model.chosenSlot {
            slotStatus(slot)
        }
        Picker("Bild im Format", selection: $model.outputFill) {
            Text("Füllen (zuschneiden)").tag(true)
            Text("Ganzes Bild (Ränder)").tag(false)
        }
        .pickerStyle(.segmented)
        .help("Füllen: Das Format wird ganz ausgefüllt, was übersteht, wird abgeschnitten. Ganzes Bild: Das ganze Kamerabild ist zu sehen, mit schwarzen Rändern. Mit Passe-partout gilt das für das Fenster innerhalb der Balken.")
        Label(model.passepartout
              ? "In der Videocall-App die Kamera „\(model.outputCameraName)“ wählen: \(model.outputRatioLabel)\(model.passepartoutSetting != nil ? " mit Balken für \(model.passepartoutLabel)" : " (Passe-partout gleich dem Kameraformat: keine Balken)"). Balken und Passe-partout-Format ändern sich darin live; ein anderes Kameraformat gilt erst für neu geöffnete Kameras."
              : "In der Videocall-App die Kamera „\(model.outputCameraName)“ wählen. Ein Wechsel gilt nur für neu geöffnete Kameras: Eine Kamera, die gerade genutzt wird, bleibt unverändert, bis die App sie schließt.",
              systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
        if !model.lockedCameras.isEmpty {
            Label("Außerdem in Benutzung (mit der Einstellung beim Öffnen): " + model.lockedCameras.map { t in
                "„\(model.cameraName(for: t.format))“ (\(t.fill ? "zugeschnitten" : "ganzes Bild")\(model.passepartoutSetting != nil && t.format == model.outputFormat ? ", Passe-partout \(model.passepartoutLabel)" : ""))"
            }.joined(separator: ", "), systemImage: "video.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Width : height of custom camera A or B ("Preset A/B"), with the resulting size and camera name.
    @ViewBuilder
    private func slotFields(_ slot: LumixCamShared.CustomSlot, width: Binding<Double>, height: Binding<Double>) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("Breite", value: width, format: Self.numberFormat)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                Text(":")
                TextField("Höhe", value: height, format: Self.numberFormat)
                    .frame(width: 64)
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
        } label: {
            Text(slot.displayName)
            Text("Breite : Höhe")
        }
        .help("Verhältnis wie 5:4 oder 2.35:1, oder Pixelmaße wie 1280:1024 (480–2560 Pixel, hochkant höchstens 1920 hoch). Mit ⏎ übernehmen. Die Pixelmaße weichen ggf. um 2–4 Pixel ab, damit A, B und die Voreinstellungen unterscheidbar bleiben. Eine Kamera, die gerade genutzt wird, bekommt den neuen Namen erst nach dem Schließen; manche Apps (z. B. Discord) zeigen ihn erst nach einem Neustart.")
        slotStatus(slot)
    }

    /// Resulting size and camera name of Preset A/B, or the invalid-input note.
    private func slotStatus(_ slot: LumixCamShared.CustomSlot) -> some View {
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
                Text("Ungültige Eingabe – Kamera „\(slot.displayName)“ bleibt beim alten Verhältnis\(model.chosenSlot == slot ? ", ausgegeben wird 16:9" : "").")
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Passe-partout on/off, its format and the transition of its bars.
struct PassepartoutControls: View {
    @EnvironmentObject var model: AppModel
    /// Text in the fields of the own ratio. Typing changes nothing; ⏎ takes it over, leaving a
    /// field or Esc puts back the last value taken over.
    @State private var widthText = ""
    @State private var heightText = ""
    @FocusState private var focusedField: CustomField?
    private enum CustomField { case width, height }

    private static let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2)).grouping(.never)

    /// Number typed in a field; accepts both decimal comma and point ("2,35" or "2.35").
    private static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return Double(t)
    }

    /// Puts the last values taken over back into the fields.
    private func resetCustomFields() {
        widthText = model.passepartoutCustomWidth.formatted(Self.numberFormat)
        heightText = model.passepartoutCustomHeight.formatted(Self.numberFormat)
    }

    /// ⏎: takes over both fields if valid (with the chosen transition), else resets them.
    private func commitCustomFields() {
        if let w = Self.parse(widthText), let h = Self.parse(heightText) {
            model.commitPassepartoutCustom(width: w, height: h)
        }
        // Shows the numbers as stored – or the old ones if the input was invalid.
        resetCustomFields()
    }

    var body: some View {
        Toggle("Passe-partout", isOn: $model.passepartout)
            .help("Schwarze Balken blenden im Kamerabild ein Fenster im Passe-partout-Format ein (z. B. 16:9 in einer 4:3-Kamera). Format und Name der Kamera bleiben dabei gleich. Ein- und Ausschalten wirkt sofort und animiert, auch während die Kamera genutzt wird.")
        Picker("Passe-partout-Format", selection: $model.passepartoutFormat) {
            ForEach(LumixCamShared.presets) { p in
                Text(p.label).tag(p.label)
            }
            Section(LumixCamShared.CustomSlot.groupTitle) {
                ForEach(LumixCamShared.CustomSlot.allCases) { slot in
                    Text(slot.displayName + (model.slotConfig(slot).map { "  (\($0.label))" } ?? "")).tag(slot.key)
                }
            }
            Divider()
            Text("Eigenes …").tag(AppModel.passepartoutCustomKey)
        }
        .help("Seitenverhältnis des sichtbaren Fensters. „Eigenes …“: beliebiges Verhältnis, auch extrem (z. B. 10:1, 1:8). Lässt sich auch bei ausgeschaltetem Passe-partout vorbereiten; das Häkchen blendet die Balken dann animiert ein. Gleich wie das Kameraformat: keine Balken.")
        if model.passepartoutFormat == AppModel.passepartoutCustomKey {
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
                .onSubmit(commitCustomFields)
                .onExitCommand(perform: resetCustomFields)
                // Leaving a field without ⏎ discards what was typed.
                .onChange(of: focusedField) { _, _ in resetCustomFields() }
                .onAppear(perform: resetCustomFields)
                .onChange(of: model.passepartoutCustomWidth) { _, _ in resetCustomFields() }
                .onChange(of: model.passepartoutCustomHeight) { _, _ in resetCustomFields() }
            } label: {
                Text("Eigenes Passe-partout")
                Text("Breite : Höhe")
            }
            .help("Beliebiges positives Verhältnis, z. B. 10:1, 1:8, 32:9 oder 2.76:1. Keine Grenzen wie beim Kameraformat – das Passe-partout ist nur ein Fenster im Bild (mindestens 2 Pixel). Erst ⏎ übernimmt den Wert (mit dem gewählten Übergang); Esc oder Verlassen des Feldes verwirft die Eingabe.")
            if !model.passepartoutCustomValid {
                Text("Ungültige Eingabe (Breite und Höhe müssen größer als 0 sein) – es bleibt \(model.passepartoutLabel).")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        TransitionControls()
    }
}
