import AppKit
import LumixPTP
import SwiftUI
import UniformTypeIdentifiers

/// Main window: problem notice (only when needed), preview column (preview, gallery strip,
/// optional log) and the sidebar; the toolbar holds the live controls.
struct ContentView: View {
    var body: some View {
        MainWindowContent()
            .toolbar { MainToolbar() }
    }
}

/// The window's content without the toolbar. `showsToolbarRow` draws the toolbar's controls as a
/// row on top (offscreen render, where the window toolbar does not exist).
struct MainWindowContent: View {
    var showsToolbarRow = false
    /// Fixed sidebar tab (offscreen render).
    var sidebarTab: SidebarTab?
    /// Log shown regardless of the setting (offscreen render).
    var forcesLog = false

    @EnvironmentObject var model: AppModel
    @AppStorage(UIKeys.showLog) private var showLog = UIKeys.showLogDefault
    /// Short grace period after launch: the virtual camera connects within a few seconds.
    @State private var settled = false

    var body: some View {
        VStack(spacing: 0) {
            if showsToolbarRow {
                MainToolbarRow()
                Divider()
            }
            if !model.sinkConnected, settled || model.isPreview {
                VirtualCameraProblemBar()
                Divider()
            }
            HSplitView {
                VStack(spacing: 0) {
                    PreviewView()
                        .frame(minHeight: 260)
                        .layoutPriority(1)
                    Divider()
                    GalleryStrip(mode: .full)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    if showLog || forcesLog {
                        Divider()
                        LogPanel()
                            .frame(height: 110)
                    }
                }
                .frame(minWidth: 520)

                Sidebar(fixedTab: sidebarTab)
                    .frame(minWidth: 380, idealWidth: 420, maxWidth: 520)
            }
        }
        .frame(minWidth: 920, minHeight: 620)
        .task {
            try? await Task.sleep(for: .seconds(4))
            settled = true
        }
    }
}

/// One line on top of the window while the virtual camera is not active.
struct VirtualCameraProblemBar: View {
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTabKey.key) private var settingsTab = SettingsTabKey.output

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Virtuelle Kamera nicht aktiv – Videocall-Apps sehen WebcamWizard nicht.")
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Button("Einstellungen …") {
                settingsTab = SettingsTabKey.virtualCamera
                openSettings()
            }
            .help("Einstellungen › Virtuelle Kamera: Status, Installieren, Entfernen")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.15))
        .help("Ohne virtuelle Kamera sehen Zoom, Teams und FaceTime „\(LumixCamShared.deviceName)“ nicht.")
    }
}

struct PreviewView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var preview: PreviewState
    @EnvironmentObject var webcam: WebcamController
    @ObservedObject private var aid = AlignmentAidController.shared

    /// Alignment aid on screen: live with the freeze over it instead of what is sent.
    private var aligned: AlignmentFrame? { model.freezeActive && aid.active ? preview.alignment : nil }

    var body: some View {
        PreviewLayout(frozen: model.freezeActive, frameColor: aligned != nil ? .orange : .cyan, status: statusText) {
            if let aligned {
                // Same geometry as the output (format, crop, bars, mirroring) – only for the eye.
                OutputFramePreview(frame: aligned.frame, mirror: model.mirror)
                    .padding(12)
                    .overlay(alignment: .bottomLeading) {
                        AlignmentMatchBadge(match: aligned.match)
                            .padding(20)
                    }
            } else if let output = preview.output {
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
                // On the black picture area: light grey in both appearances.
                .foregroundStyle(Color.white.opacity(0.65))
                .padding()
            }
        } banner: {
            VStack(alignment: .leading, spacing: 6) {
                if aligned != nil { AlignmentBanner() } else { freezeOrDemoBanner }
                ActiveEffectsBanner()
            }
        } inset: {
            // While aligning it is the other way round: the freeze that is really sent, small.
            if aligned != nil, let sent = preview.output?.image {
                PreviewSentInset(image: sent)
            } else if model.freezeActive, aligned == nil, let live = preview.image {
                // While frozen: the real live picture, small, so you see what happens meanwhile.
                PreviewLiveInset(image: live, mirror: model.mirror)
            }
        } action: {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    AlignButton()
                    AlignmentOptionsButton()
                }
                FreezeLiveButton()
            }
        }
    }

    @ViewBuilder private var freezeOrDemoBanner: some View {
        if model.freezeActive {
            // Unmistakable: the stream shows a freeze, not the live picture.
            PreviewBanner(text: model.activeFreezeIsLoop ? "FREEZE – Schleife wird gesendet" : "FREEZE – Standbild wird gesendet",
                          short: "FREEZE", systemImage: "snowflake")
        } else if model.demoPlaying {
            PreviewBanner(text: "Vorschau: Übergang „\(model.passepartoutTransition.label)“ – der Stream bleibt unverändert",
                          short: "Vorschau: Übergang „\(model.passepartoutTransition.label)“",
                          systemImage: "play.fill", font: .caption,
                          background: .black.opacity(0.6), foreground: .white)
        }
    }

    private var statusText: String? {
        guard model.source == .lumix ? model.liveViewOn : webcam.isRunning, let image = preview.image else { return nil }
        return String(format: "%@ %d×%d  ·  %.0f fps  ·  Ausgabe %@", model.source == .lumix ? "Lumix" : "Webcam",
                      image.width, image.height, preview.fps, outputLabel)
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

/// Log under the preview with a small close button (Ansicht › Protokoll).
struct LogPanel: View {
    @AppStorage(UIKeys.showLog) private var showLog = UIKeys.showLogDefault

    var body: some View {
        LogView()
            .overlay(alignment: .topTrailing) {
                Button {
                    showLog = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .padding(6)
                .help("Protokoll ausblenden – \(AppShortcut.log.label)")
                .accessibilityLabel("Protokoll ausblenden")
            }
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
