import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sheet listing the LUT library. Clicking a LUT applies it right away (visible in the
/// preview); the intensity slider blends it with the unmodified image.
struct LUTBrowser: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var library: LUTLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var message: String?

    private var filtered: [LUTLibrary.Entry] {
        guard !search.isEmpty else { return library.entries }
        return library.entries.filter {
            $0.name.localizedCaseInsensitiveContains(search) || $0.group.localizedCaseInsensitiveContains(search)
        }
    }

    private var groups: [(String, [LUTLibrary.Entry])] {
        Dictionary(grouping: filtered, by: \.group).sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("LUTs").font(.headline)
                Spacer()
                TextField("Suchen", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding()

            Divider()

            if library.entries.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine LUTs", systemImage: "camera.filters")
                } description: {
                    Text("„Importieren …“ nimmt .cube-Dateien, ganze Ordner und ZIP-Pakete, z. B. die LUTs von ARRI oder Panasonic.")
                } actions: {
                    Button("Importieren …") { importLUTs() }
                }
                .frame(maxHeight: .infinity)
            } else {
                List {
                    Button {
                        model.removeLUT()
                    } label: {
                        row(name: "Keine LUT", group: nil, selected: model.lutPath == nil)
                    }
                    .buttonStyle(.plain)
                    ForEach(groups, id: \.0) { group, entries in
                        Section(group.isEmpty ? "Ohne Ordner" : group) {
                            ForEach(entries) { entry in
                                Button {
                                    model.loadLUT(from: entry.url)
                                } label: {
                                    row(name: entry.name, group: entry.group, selected: model.lutPath == entry.url.path)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                                    Button("In den Papierkorb", role: .destructive) {
                                        if model.lutPath == entry.url.path { model.removeLUT() }
                                        library.delete(entry)
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                AdjustmentSlider(title: "Stärke", value: $model.adjustments.lutIntensity, range: 0 ... 1, neutral: 1,
                                 format: { String(format: "%.0f %%", $0 * 100) })
                    .disabled(model.lutName == nil)
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Importieren …") { importLUTs() }
                    Button("Ordner im Finder") { library.revealInFinder() }
                    Spacer()
                    Button("Fertig") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
        .frame(width: 520, height: 560)
    }

    private func row(name: String, group: String?, selected: Bool) -> some View {
        HStack {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? Color.accentColor : .secondary)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    private func importLUTs() {
        let panel = NSOpenPanel()
        panel.title = "LUTs importieren"
        panel.message = ".cube-Dateien, Ordner oder ZIP-Pakete auswählen"
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data, .zip, .folder]
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let result = library.importItems(panel.urls)
        var text = "\(result.imported) LUT\(result.imported == 1 ? "" : "s") importiert."
        if !result.rejected.isEmpty {
            text += " Übersprungen (keine gültige 3D-LUT): \(result.rejected.prefix(5).joined(separator: ", "))"
            if result.rejected.count > 5 { text += " …" }
        }
        message = text
    }
}
