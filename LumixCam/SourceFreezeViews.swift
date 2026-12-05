import AVFoundation
import LumixPTP
import SwiftUI

/// Source picker plus the status of the chosen source (Lumix connection/live view or webcam).
struct SourceSection: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var webcam: WebcamController

    private var statusColor: Color {
        if model.cameraName == nil { return .secondary }
        return model.connectionProblem == nil ? .green : .orange
    }

    var body: some View {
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
        .help("Woher das Bild kommt. Format, Passe-partout, Übergänge, Freeze, LUT und Bildregler gelten für jede Quelle; Belichtungsräder und Fokus nur für die Lumix. Die eigenen virtuellen Kameras „\(LumixCamShared.deviceName) …“ sind keine Quelle.")
        switch model.source {
        case .lumix: lumixStatus
        case .webcam: webcamStatus
        }
        Toggle("Spiegeln (auch für Zoom/Teams)", isOn: $model.mirror)
            .help("Spiegelt Vorschau und das Bild, das andere in Videocalls sehen. Zoom und FaceTime spiegeln deine eigene Ansicht ohnehin.")
    }

    @ViewBuilder private var lumixStatus: some View {
        LabeledContent("Status") {
            VStack(alignment: .trailing, spacing: 2) {
                Label(model.cameraName ?? "Nicht verbunden",
                      systemImage: model.cameraName == nil ? "circle" : "circle.fill")
                    .foregroundStyle(statusColor)
                if let problem = model.connectionProblem {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        Button {
            model.reconnect()
        } label: {
            Label("Neu verbinden", systemImage: "arrow.triangle.2.circlepath")
        }
        .help("Sitzung mit der Kamera schließen und neu öffnen")
        Toggle("Live View", isOn: Binding(
            get: { model.liveViewOn },
            set: { on in Task { await model.setLiveView(on) } }
        ))
        .disabled(model.cameraName == nil || model.changingSize)
        if !model.liveViewSizes.isEmpty {
            Picker("Live-View-Größe", selection: Binding<LiveViewSize?>(
                get: { model.currentLiveViewSize.flatMap { cur in model.liveViewSizes.first { $0 == cur } } },
                set: { if let s = $0 { Task { await model.selectLiveViewSize(s) } } }
            )) {
                if model.currentLiveViewSize.flatMap({ cur in model.liveViewSizes.first { $0 == cur } }) == nil {
                    Text("–").tag(LiveViewSize?.none)
                }
                ForEach(model.liveViewSizes, id: \.self) { s in
                    Text("\(s.width)×\(s.height) @ \(s.frequency) fps").tag(LiveViewSize?.some(s))
                }
            }
            .disabled(model.changingSize)
            .help("Ein Freeze speichert das Bild in dieser Größe – für die beste Qualität die größte Live-View-Größe wählen.")
        }
    }

    @ViewBuilder private var webcamStatus: some View {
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
                Label("Diese Webcam bietet unter macOS keine Einstellungen an – sie wird nur als Quelle genutzt. Belichtung, Farbe und Kontrast lassen sich unter „Bild“ (Regler und LUT) anpassen.",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Videoeffekte des Systems …") { webcam.showVideoEffects() }
                .help("Öffnet das Videoeffekte-Menü von macOS (Porträt, Studiolicht, Folgemodus, Reaktionen – je nach Kamera). Diese Effekte kann nur der Nutzer dort schalten.")
            Button("Neu einlesen") { webcam.readControls() }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

/// Freeze: button, kind (still / loop with length), transition, gallery.
struct FreezeSection: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: FreezeLibrary

    @State private var renaming: FreezeItem?
    @State private var newName = ""
    /// Freezes waiting for the delete confirmation (only asked from two items on).
    @State private var deleting: [FreezeItem] = []
    /// Multiple selection in the gallery (⌘-click, ⇧-click, ⌘A); `anchor` for ⇧-click ranges.
    @State private var selection: Set<UUID> = []
    @State private var anchor: UUID?
    @FocusState private var galleryFocused: Bool

    var body: some View {
        HStack {
            FreezeButton(shortcut: false)
            Spacer()
            if model.freezeActive {
                Text(model.activeFreezeIsLoop ? "Schleife läuft" : "Standbild aktiv")
                    .font(.caption).foregroundStyle(.cyan)
            }
        }
        Picker("Art", selection: $model.freezeMode) {
            ForEach(AppModel.FreezeMode.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .help("Standbild: das letzte Bild. Kurze Schleife: die letzten Sekunden laufen in einer Schleife (hin und zurück oder nur vorwärts, siehe unten). Für die Schleife puffert die App laufend die letzten Sekunden. Die Wendepunkt-Einstellungen gelten auch für Schleifen aus der Galerie.")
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
            LoopTurnControls(playback: $model.loopPlayback)
        }
        FreezeTransitionPicker(title: "Übergang zurück zu Live", transition: $model.freezeTransition)
            .help("Beim Zurück zu Live. Ein gerade aufgenommener Freeze wechselt immer sofort; für das Senden aus der Galerie gilt der Galerie-Übergang weiter unten.")
        Button {
            model.testFreezeTransition()
        } label: {
            Label("Übergang testen", systemImage: "play.circle")
        }
        .disabled(model.freezeActive || model.freezeTesting)
        .help("Friert kurz das aktuelle Bild ein (ohne es in der Galerie zu speichern) und kehrt mit dem gewählten Übergang zu Live zurück – auch im Stream der virtuellen Kamera zu sehen.")
        Text("Format, Passe-partout mit Übergängen, LUT, Bildregler und Effekte gelten auch für einen Freeze und lassen sich währenddessen ändern.")
            .font(.caption).foregroundStyle(.secondary)

        Text("Ausrichthilfe (nur Vorschau)").font(.subheadline.weight(.semibold)).padding(.top, 4)
        AlignmentAidControls()

        FreezeTransitionPicker(title: "Übergang in Galerie-Freeze", transition: $model.galleryTransition)
            .help("Gilt für die ganze Galerie: mit diesem Übergang wechselt der Stream zu einem Freeze, den du unten anklickst. Zum Ausprobieren einfach ein Bild der Galerie anklicken.")
        gallery
            .alert("Freeze umbenennen", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Umbenennen") { if let item = renaming { library.rename(item, to: newName) }; renaming = nil }
                Button("Abbrechen", role: .cancel) { renaming = nil }
            }
            .confirmationDialog("\(deleting.count) Freezes löschen?", isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } })) {
                Button("In den Papierkorb", role: .destructive) { remove(deleting) }
                Button("Abbrechen", role: .cancel) { deleting = [] }
            } message: {
                Text("Die Freezes werden in den Papierkorb gelegt.")
            }
            .onChange(of: library.items.map(\.id)) { _, ids in selection.formIntersection(ids) }
    }

    @ViewBuilder private var gallery: some View {
        if library.items.isEmpty {
            Text("Noch keine Freezes. Jeder Freeze wird hier automatisch gespeichert.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 10)], spacing: 10) {
                ForEach(library.items) { item in
                    FreezeThumbnail(item: item, active: model.freezeActive && model.activeFreezeID == item.id,
                                    selected: selection.contains(item.id))
                        .onTapGesture { click(item) }
                        .contextMenu { menu(for: item) }
                        .help("Klick: senden (mit dem Galerie-Übergang). ⌘-Klick / ⇧-Klick: auswählen, ohne zu senden. Rechtsklick: umbenennen, löschen.")
                }
            }
            .padding(.vertical, 4)
            .focusable()
            .focusEffectDisabled()
            .focused($galleryFocused)
            .onDeleteCommand { deleteRequested(selectedItems) }
            .onKeyPress(characters: ["a"], phases: .down) { press in
                guard press.modifiers.contains(.command) else { return .ignored }
                selectAll()
                return .handled
            }
            // ⌘A arrives as the Edit menu's "Select All" when the gallery has focus.
            .onCommand(#selector(NSText.selectAll(_:))) { selectAll() }
            .onExitCommand { clearSelection() }
        }
        if !selection.isEmpty {
            HStack {
                Text("\(selection.count) ausgewählt").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Alle") { selectAll() }.buttonStyle(.borderless).font(.caption)
                Button("Auswahl aufheben") { clearSelection() }.buttonStyle(.borderless).font(.caption)
                Button(role: .destructive) { deleteRequested(selectedItems) } label: {
                    Label(selection.count == 1 ? "Löschen" : "\(selection.count) löschen", systemImage: "trash")
                }
                .help("Ausgewählte Freezes in den Papierkorb legen (Entf/⌫). Ab zwei Freezes wird kurz nachgefragt.")
            }
        }
        HStack {
            if model.freezeActive {
                Button("Zurück zu Live") { model.goLive() }
            }
            Spacer()
            Button("Im Finder zeigen") { library.revealInFinder() }
                .buttonStyle(.borderless).font(.caption)
        }
    }

    private var selectedItems: [FreezeItem] { library.items.filter { selection.contains($0.id) } }

    /// Plain click sends – unless a selection exists: then it only clears the selection, so a
    /// click meant for selecting can never send a freeze by accident. ⌘/⇧ only select.
    private func click(_ item: FreezeItem) {
        galleryFocused = true
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift), let anchor, let from = library.items.firstIndex(where: { $0.id == anchor }),
           let to = library.items.firstIndex(where: { $0.id == item.id }) {
            selection.formUnion(library.items[min(from, to) ... max(from, to)].map(\.id))
        } else if flags.contains(.command) || flags.contains(.shift) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
            anchor = item.id
        } else if !selection.isEmpty {
            clearSelection()
        } else {
            model.sendFreeze(item)
        }
    }

    @ViewBuilder private func menu(for item: FreezeItem) -> some View {
        let group = selection.contains(item.id) && selection.count > 1 ? selectedItems : [item]
        if group.count == 1 {
            Button("Senden") { model.sendFreeze(item) }
            Button("Umbenennen …") { newName = item.name; renaming = item }
            Button("Auswählen") { selection.insert(item.id); anchor = item.id; galleryFocused = true }
            Divider()
            Button("Löschen", role: .destructive) { deleteRequested([item]) }
        } else {
            Button("Auswahl aufheben") { clearSelection() }
            Divider()
            Button("\(group.count) Freezes löschen …", role: .destructive) { deleteRequested(group) }
        }
    }

    private func selectAll() {
        selection = Set(library.items.map(\.id))
        galleryFocused = true
    }

    private func clearSelection() {
        selection = []
        anchor = nil
    }

    /// One freeze goes straight to the Trash; from two on a short confirmation.
    private func deleteRequested(_ items: [FreezeItem]) {
        guard !items.isEmpty else { return }
        if items.count >= 2 { deleting = items } else { remove(items) }
    }

    private func remove(_ items: [FreezeItem]) {
        model.deleteFreezes(items)
        selection.subtract(items.map(\.id))
        deleting = []
    }
}

/// Picker (grouped by category), description and duration of one freeze transition.
struct FreezeTransitionPicker: View {
    let title: String
    @Binding var transition: FreezeTransition
    /// One strength for the whole "Schlechte Verbindung" group (both pickers).
    @AppStorage(FreezeTransition.connectionStrengthKey) private var connectionStrength = 0.5

    var body: some View {
        Picker(title, selection: $transition.kind) {
            ForEach(FreezeTransitionKind.Category.allCases, id: \.self) { category in
                let items = FreezeTransitionKind.allCases.filter { $0.category == category }
                if category == .standard {
                    ForEach(items) { Text($0.label).tag($0) }
                } else {
                    Section(category.rawValue) {
                        ForEach(items) { Text($0.label).tag($0) }
                    }
                }
            }
        }
        Text(transition.kind.summary)
            .font(.caption).foregroundStyle(.secondary)
        if transition.kind != .cut {
            LabeledContent {
                HStack {
                    Slider(value: $transition.duration, in: FreezeTransition.durationRange)
                    Text(transition.duration.formatted(.number.precision(.fractionLength(1))) + " s")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } label: {
                Text("Dauer")
            }
        }
        if transition.kind.category == .connection {
            LabeledContent {
                HStack {
                    Text("subtil").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $connectionStrength, in: 0 ... 1)
                    Text("übertrieben").font(.caption).foregroundStyle(.secondary)
                }
            } label: {
                Text("Stärke")
            }
            .help("Gilt für alle Übergänge „Schlechte Verbindung“: links realistisch und kurz gestört, rechts mehr Aussetzer, längere Hänger, gröbere Artefakte.")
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

struct FreezeThumbnail: View {
    let item: FreezeItem
    let active: Bool
    var selected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let thumb = item.thumbnail {
                        Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.secondary.opacity(0.2)
                    }
                }
                .frame(height: 66)
                .frame(maxWidth: .infinity)
                .clipped()
                if item.isLoop {
                    Label(item.duration.formatted(.number.precision(.fractionLength(1))) + " s", systemImage: "repeat")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.cyan : Color.secondary.opacity(0.3), lineWidth: active ? 3 : 1))
            .overlay(alignment: .topLeading) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .shadow(radius: 2)
                        .padding(4)
                }
            }
            Text(item.name).font(.caption2).lineLimit(2).truncationMode(.middle)
        }
        .padding(selected ? 3 : 0)
        .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

/// Freeze / back to live (⇧⌘F).
struct FreezeButton: View {
    @EnvironmentObject var model: AppModel
    /// Only one of the two Freeze buttons (the one in the preview) carries ⇧⌘F.
    var shortcut = true

    var body: some View {
        Button {
            model.toggleFreeze()
        } label: {
            Label(model.freezeActive ? "Zurück zu Live" : "Freeze", systemImage: model.freezeActive ? "play.fill" : "snowflake")
                .frame(minWidth: 120)
        }
        .controlSize(.large)
        .tint(model.freezeActive ? .cyan : nil)
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(shortcut ? KeyboardShortcut("f", modifiers: [.command, .shift]) : nil)
        .help(model.freezeActive ? "Zurück zum Live-Bild (mit dem gewählten Übergang) – ⇧⌘F"
                                 : "Bild für die virtuelle Kamera sofort einfrieren (\(model.freezeMode.label)) und in der Galerie speichern – ⇧⌘F")
    }
}
