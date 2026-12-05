import LumixPTP
import SwiftUI

/// Tabs of the settings window (⌘,). The raw value is stored under `storageKey`, so the main
/// window can pick a tab before it calls `openSettings`.
enum SettingsTab: String, CaseIterable, Identifiable {
    case source = "quelle"
    case output = "ausgabe"
    case virtualCamera = "virtuelleKamera"
    case appearance = "erscheinungsbild"

    /// `@AppStorage` key of the selected tab.
    static let storageKey = "settingsTab"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source: "Quelle"
        case .output: "Ausgabe"
        case .virtualCamera: "Virtuelle Kamera"
        case .appearance: "Erscheinungsbild"
        }
    }

    var symbol: String {
        switch self {
        case .source: "camera"
        case .output: "rectangle.ratio.16.to.9"
        case .virtualCamera: "video.badge.checkmark"
        case .appearance: "paintbrush"
        }
    }

    /// Selects this tab the next time the settings window shows (or right away if it is open).
    func select(_ defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

/// Root of the `Settings { }` scene. Needs the environment objects of the main window
/// (`appEnvironment(model)`): AppModel, ExtensionInstaller, WebcamController.
struct AppSettingsView: View {
    @AppStorage(SettingsTab.storageKey) private var tab = SettingsTab.source

    /// Width of the settings window.
    static let width: CGFloat = 520

    var body: some View {
        TabView(selection: $tab) {
            ForEach(SettingsTab.allCases) { t in
                content(t)
                    .tabItem { Label(t.title, systemImage: t.symbol) }
                    .tag(t)
            }
        }
        .frame(width: Self.width)
    }

    @ViewBuilder private func content(_ tab: SettingsTab) -> some View {
        switch tab {
        case .source: SettingsSourceTab()
        case .output: SettingsOutputTab()
        case .virtualCamera: SettingsVirtualCameraTab()
        case .appearance: SettingsAppearanceTab()
        }
    }
}

/// Form of one settings tab: grouped, as high as its content.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Quelle

/// Source, its status and the settings that belong to it.
struct SettingsSourceTab: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var webcam: WebcamController

    var body: some View {
        SettingsForm {
            Section {
                Picker("Quelle", selection: Binding(get: { model.source }, set: { model.selectSource($0) })) {
                    Text("Lumix (USB, PC-Tether)").tag(VideoSource.lumix)
                    if !webcam.devices.isEmpty || model.source.webcamID != nil {
                        Section("Webcams") {
                            ForEach(webcam.devices) { d in Text(d.name).tag(VideoSource.webcam(d.id)) }
                            if let id = model.source.webcamID, !webcam.devices.contains(where: { $0.id == id }) {
                                Text("Getrennte Webcam").tag(VideoSource.webcam(id))
                            }
                        }
                    }
                }
                .help("Woher das Bild kommt; umschalten geht auch in der Symbolleiste des Hauptfensters. Die eigenen virtuellen Kameras „\(LumixCamShared.deviceName) …“ sind keine Quelle.")
            }
            switch model.source {
            case .lumix: lumix
            case .webcam: webcamSection
            }
            Section {
                Toggle("Spiegeln", isOn: $model.mirror)
                    .help("Spiegelt Vorschau und das Bild, das andere in Videocalls sehen (auch in Zoom und Teams). Zoom und FaceTime spiegeln deine eigene Ansicht ohnehin.")
            }
        }
    }

    private var statusColor: Color {
        if model.cameraName == nil { return .secondary }
        return model.connectionProblem == nil ? .green : .orange
    }

    /// Live view size matching the one the camera reports, if it is in the list.
    private var currentSize: LiveViewSize? {
        model.currentLiveViewSize.flatMap { cur in model.liveViewSizes.first { $0 == cur } }
    }

    @ViewBuilder private var lumix: some View {
        Section("Lumix") {
            LabeledContent("Status") {
                VStack(alignment: .trailing, spacing: 2) {
                    Label(model.cameraName ?? "Nicht verbunden",
                          systemImage: model.cameraName == nil ? "circle" : "circle.fill")
                        .foregroundStyle(statusColor)
                    if let problem = model.connectionProblem {
                        Text(problem)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            if !model.liveViewSizes.isEmpty {
                Picker("Live-View-Größe", selection: Binding<LiveViewSize?>(
                    get: { currentSize },
                    set: { if let s = $0 { Task { await model.selectLiveViewSize(s) } } }
                )) {
                    if currentSize == nil {
                        Text("–").tag(LiveViewSize?.none)
                    }
                    ForEach(model.liveViewSizes, id: \.self) { s in
                        Text("\(s.width)×\(s.height) @ \(s.frequency) fps").tag(LiveViewSize?.some(s))
                    }
                }
                .disabled(model.changingSize)
                .help(model.changingSize
                      ? "Die Größe wird gerade gewechselt."
                      : "Ein Freeze speichert das Bild in dieser Größe – für die beste Qualität die größte Live-View-Größe wählen.")
                if model.changingSize {
                    Text("Größe wird gewechselt …")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                model.reconnect()
            } label: {
                Label("Neu verbinden", systemImage: "arrow.triangle.2.circlepath")
            }
            .help("Sitzung mit der Kamera schließen und neu öffnen.")
        }
    }

    @ViewBuilder private var webcamSection: some View {
        Section("Webcam") {
            LabeledContent("Status") {
                Text(webcam.status.isEmpty ? "–" : webcam.status)
                    .foregroundStyle(webcam.isRunning ? Color.green : Color.secondary)
                    .multilineTextAlignment(.trailing)
            }
            if !webcam.formats.isEmpty {
                Picker("Auflösung", selection: Binding<WebcamFormatOption?>(
                    get: { webcam.currentFormat },
                    set: { if let f = $0 { webcam.select(f) } }
                )) {
                    if webcam.currentFormat == nil { Text("–").tag(WebcamFormatOption?.none) }
                    ForEach(webcam.formats) { f in Text(f.label).tag(WebcamFormatOption?.some(f)) }
                }
                .help("Bildgröße der Webcam (höchstens 30 fps). Ein Freeze speichert das Bild in dieser Größe. Über 1920×1080 kostet jedes Bild deutlich mehr Rechenzeit.")
            }
        }
    }
}

// MARK: - Virtuelle Kamera

/// State of the camera extension, install and remove.
struct SettingsVirtualCameraTab: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var installer: ExtensionInstaller

    var body: some View {
        SettingsForm {
            Section {
                LabeledContent("Status") {
                    Label(model.sinkConnected ? "Aktiv – „\(LumixCamShared.deviceName)“" : "Nicht aktiv",
                          systemImage: model.sinkConnected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(model.sinkConnected ? Color.green : Color.secondary)
                }
                if !model.sinkConnected {
                    Text("Ohne virtuelle Kamera sehen Videocall-Apps „\(LumixCamShared.deviceName)“ nicht.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Gilt für Zoom, Teams, FaceTime, Discord und andere. Zum Installieren braucht die App eine Signierung mit einem bezahlten Apple-Developer-Account (siehe README).")
                }
                if !installer.status.isEmpty {
                    Text(installer.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Entfernen") { installer.deactivate() }
                        .help("Meldet die Kamera-Erweiterung beim System ab.")
                    Button("Installieren") { installer.activate() }
                        .help("Installiert oder aktualisiert die Kamera-Erweiterung; macOS fragt ggf. nach einer Freigabe in den Systemeinstellungen.")
                }
            }
        }
    }
}

// MARK: - Erscheinungsbild

/// Appearance, shutter display, the in-call controls and developer options.
struct SettingsAppearanceTab: View {
    @AppStorage(UIKeys.hudShowAtLaunch) private var hudShowAtLaunch = UIKeys.hudShowAtLaunchDefault
    @AppStorage(UIKeys.dockBadge) private var dockBadge = UIKeys.dockBadgeDefault
    @AppStorage(UIKeys.developerMode) private var developerMode = UIKeys.developerModeDefault

    var body: some View {
        SettingsForm {
            Section {
                AppearancePicker()
                    .pickerStyle(.radioGroup)
            }
            Section("Verschluss") {
                ShutterDisplaySettings()
            }
            Section("Steuerung im Call") {
                Toggle("Schwebende Steuerung (HUD) beim Start zeigen", isOn: $hudShowAtLaunch)
                    .help("Das HUD liegt über allen Fenstern, auch über Videocall-Apps im Vollbild; ein- und ausblenden mit \(AppShortcut.hud.label).")
                Toggle("Status im Dock-Symbol", isOn: $dockBadge)
                    .help("Zeigt am Dock-Symbol, wenn ein Freeze oder ein Effekt gesendet wird.")
            }
            Section("Entwickler") {
                Toggle("Glas-Tuning im Menü zeigen", isOn: $developerMode)
                    .help("Zeigt im Menü „Fenster“ das Glas-Tuning (\(AppShortcut.glassTuning.label)) zum Abstimmen der Liquid-Glass-Darstellung.")
            }
        }
    }
}
