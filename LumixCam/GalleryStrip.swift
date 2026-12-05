import AppKit
import SwiftUI

/// Horizontal, scrolling strip of the saved freezes. `.full` behaves like the gallery of
/// `FreezeSection`: click sends (with the gallery transition) – unless a selection exists, then
/// a click only clears it; ⌘-click / ⇧-click select, ⌘A, Esc, Delete/⌫, context menu, rename,
/// delete (one straight to the Trash, from two on a confirmation). `.compact` (HUD, menu bar):
/// click sends, nothing else.
struct GalleryStrip: View {
    enum Mode {
        case full
        case compact
    }

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: FreezeLibrary

    var mode: Mode = .full
    /// Height of a thumbnail (the width follows the freeze's aspect ratio); nil: 66 (full) / 40 (compact).
    var thumbHeight: CGFloat? = nil
    /// Small "Im Finder zeigen" button at the trailing edge (full mode).
    var showsFinderButton = true
    /// Numbers 1 … 9 on the first nine thumbnails (for ⌃⌘1 … ⌃⌘9).
    var showsNumbers = true

    @State private var renaming: FreezeItem?
    @State private var newName = ""
    /// Freezes waiting for the delete confirmation (only asked from two items on).
    @State private var deleting: [FreezeItem] = []
    @State private var selection: Set<UUID> = []
    /// Start of a ⇧-click range.
    @State private var anchor: UUID?
    @FocusState private var focused: Bool

    var body: some View {
        switch mode {
        case .full: full
        case .compact: compact
        }
    }

    // MARK: Full

    private var full: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                if library.items.isEmpty {
                    emptyHint
                    Spacer(minLength: 0)
                } else {
                    strip
                        .focusable()
                        .focusEffectDisabled()
                        .focused($focused)
                        .onDeleteCommand { deleteRequested(selectedItems) }
                        .onKeyPress(characters: ["a"], phases: .down) { press in
                            guard press.modifiers.contains(.command) else { return .ignored }
                            selectAll()
                            return .handled
                        }
                        // ⌘A arrives as the Edit menu's "Select All" when the strip has focus.
                        .onCommand(#selector(NSText.selectAll(_:))) { selectAll() }
                        .onExitCommand { clearSelection() }
                }
                if showsFinderButton {
                    Button {
                        library.revealInFinder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                    .help("Ordner der Freezes im Finder zeigen")
                    .accessibilityLabel("Im Finder zeigen")
                }
            }
            if !selection.isEmpty { selectionBar }
        }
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

    private var emptyHint: some View {
        Text("Noch keine Freezes – jeder Freeze landet hier.")
            .font(.caption).foregroundStyle(.secondary)
            .lineLimit(1)
            .help("Jeder Freeze wird automatisch in der Galerie gespeichert. Ein Klick auf ein Bild sendet es mit dem Galerie-Übergang.")
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            LazyHStack(alignment: .top, spacing: 8) {
                ForEach(Array(library.items.enumerated()), id: \.element.id) { index, item in
                    thumb(item, index: index, showsName: true)
                        .onTapGesture { click(item) }
                        .contextMenu { menu(for: item) }
                        .help(fullHelp(item, index: index))
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 10) {
            Text("\(selection.count) ausgewählt").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("Alle") { selectAll() }.buttonStyle(.borderless).font(.caption)
            Button("Auswahl aufheben") { clearSelection() }.buttonStyle(.borderless).font(.caption)
            Button(role: .destructive) { deleteRequested(selectedItems) } label: {
                Label(selection.count == 1 ? "Löschen" : "\(selection.count) löschen", systemImage: "trash")
            }
            .buttonStyle(.borderless).font(.caption)
            .help("Ausgewählte Freezes in den Papierkorb legen (Entf/⌫). Ab zwei Freezes wird kurz nachgefragt.")
        }
    }

    private func fullHelp(_ item: FreezeItem, index: Int) -> String {
        var text = "\(item.name)\nKlick: senden (mit dem Galerie-Übergang)"
        if let shortcut = AppShortcut.galleryFreeze(index + 1) { text += " – \(shortcut.label)" }
        return text + ". ⌘-Klick / ⇧-Klick: auswählen. Rechtsklick: umbenennen, löschen."
    }

    // MARK: Compact

    @ViewBuilder private var compact: some View {
        if library.items.isEmpty {
            Text("Noch keine Freezes")
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
                .help("Jeder Freeze wird automatisch in der Galerie gespeichert.")
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(Array(library.items.enumerated()), id: \.element.id) { index, item in
                        thumb(item, index: index, showsName: false)
                            .onTapGesture { model.sendFreeze(item) }
                            .help(compactHelp(item, index: index))
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func compactHelp(_ item: FreezeItem, index: Int) -> String {
        var text = "\(item.name) – Klick sendet"
        if let shortcut = AppShortcut.galleryFreeze(index + 1) { text += " (\(shortcut.label))" }
        return text
    }

    // MARK: Thumbnail

    private func thumb(_ item: FreezeItem, index: Int, showsName: Bool) -> some View {
        GalleryThumb(item: item, height: thumbHeight ?? (mode == .full ? 66 : 40),
                     active: model.freezeActive && model.activeFreezeID == item.id,
                     selected: selection.contains(item.id),
                     number: showsNumbers && index < AppShortcut.galleryShortcutCount ? index + 1 : nil,
                     showsName: showsName)
    }

    // MARK: Selection and actions (as in FreezeSection)

    private var selectedItems: [FreezeItem] { library.items.filter { selection.contains($0.id) } }

    /// Plain click sends – unless a selection exists: then it only clears the selection, so a
    /// click meant for selecting can never send a freeze by accident. ⌘/⇧ only select.
    private func click(_ item: FreezeItem) {
        focused = true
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
            Button("Auswählen") { selection.insert(item.id); anchor = item.id; focused = true }
            Button("Im Finder zeigen") { library.revealInFinder() }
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
        focused = true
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

/// Thumbnail of the gallery strip (looks like `FreezeThumbnail`, fixed height, width from the
/// freeze's aspect ratio): orange frame while sent, loop badge, selection mark, shortcut number.
struct GalleryThumb: View {
    let item: FreezeItem
    var height: CGFloat = 66
    var active = false
    var selected = false
    /// 1 … 9 for ⌃⌘1 … ⌃⌘9 (nil: none).
    var number: Int?
    var showsName = true

    private var width: CGFloat {
        let aspect = item.height > 0 ? Double(item.width) / Double(item.height) : 16.0 / 9
        return height * CGFloat(min(max(aspect, 1), 2.4))
    }

    private var small: Bool { height < 50 }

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
                .frame(width: width, height: height)
                .clipped()
                if item.isLoop {
                    Label(item.duration.formatted(.number.precision(.fractionLength(1))) + " s", systemImage: "repeat")
                        .labelStyle(LoopBadgeLabelStyle(iconOnly: small))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(active ? LiveTint.freeze : Color.secondary.opacity(0.3), lineWidth: active ? 3 : 1))
            .overlay(alignment: .topLeading) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(small ? .body : .title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .shadow(radius: 2)
                        .padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let number {
                    Text("\(number)")
                        .font(.system(size: small ? 9 : 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(minWidth: small ? 12 : 14, minHeight: small ? 12 : 14)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                        .padding(3)
                        .accessibilityHidden(true)
                }
            }
            if showsName {
                Text(item.name).font(.caption2).lineLimit(1).truncationMode(.middle)
                    .frame(width: width, alignment: .leading)
            }
        }
        .padding(selected ? 3 : 0)
        .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name + (item.isLoop ? ", Schleife" : ", Standbild"))
        .accessibilityValue(active ? "wird gesendet" : (selected ? "ausgewählt" : ""))
    }
}

private struct LoopBadgeLabelStyle: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            if !iconOnly { configuration.title }
        }
    }
}
