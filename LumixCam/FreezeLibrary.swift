import AppKit
import Foundation

/// One saved freeze in the gallery.
struct FreezeItem: Identifiable, Equatable {
    let id: UUID
    var name: String
    let created: Date
    let frameCount: Int
    let fps: Double
    let width: Int
    let height: Int
    var thumbnail: NSImage?
    var isLoop: Bool { frameCount > 1 }
    var duration: Double { isLoop ? Double(frameCount) / fps : 0 }

    static func == (a: FreezeItem, b: FreezeItem) -> Bool {
        a.id == b.id && a.name == b.name && a.frameCount == b.frameCount && (a.thumbnail == nil) == (b.thumbnail == nil)
    }
}

/// Saved freezes, kept permanently in Application Support (per bundle ID, so renaming the app
/// keeps them): one folder per freeze with `info.json`, `thumb.jpg` and the frames as JPEG
/// (`0000.jpg` …). JPEG sequences instead of HEVC/MOV: a loop plays forward and backward, which
/// needs random access to every frame; the Lumix JPEGs are stored as they came (no re-encode).
@MainActor
final class FreezeLibrary: ObservableObject {
    @Published private(set) var items: [FreezeItem] = []
    var onLog: ((String) -> Void)?

    private struct Info: Codable {
        var name: String
        var created: Date
        var frameCount: Int
        var fps: Double
        var width: Int
        var height: Int
    }

    nonisolated static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.webcamwizard.WebcamWizard")
            .appendingPathComponent("Freezes", isDirectory: true)
    }()

    /// False for the preview library: fixed items in memory, never any disk access.
    private let onDisk: Bool

    init() {
        onDisk = true
        Task.detached(priority: .utility) {
            let loaded = Self.loadAll()
            await MainActor.run { self.items = loaded }
        }
    }

    /// Preview/render: the given items only, kept in memory (nothing is read or written).
    init(previewItems: [FreezeItem]) {
        onDisk = false
        items = previewItems
    }

    nonisolated private static func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }

    nonisolated private static func frameName(_ i: Int) -> String { String(format: "%04d.jpg", i) }

    nonisolated private static func loadAll() -> [FreezeItem] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        return dirs.compactMap { dir -> FreezeItem? in
            guard let id = UUID(uuidString: dir.lastPathComponent),
                  let data = try? Data(contentsOf: dir.appendingPathComponent("info.json")),
                  let info = try? decoder.decode(Info.self, from: data) else { return nil }
            let thumb = NSImage(contentsOf: dir.appendingPathComponent("thumb.jpg"))
            return FreezeItem(id: id, name: info.name, created: info.created, frameCount: info.frameCount, fps: info.fps,
                              width: info.width, height: info.height, thumbnail: thumb)
        }
        .sorted { $0.created > $1.created }
    }

    /// Default name: "Standbild 5.12. 14:03" / "Schleife 3 s 5.12. 14:03".
    static func defaultName(for clip: FreezeClip, date: Date = Date()) -> String {
        let when = date.formatted(.dateTime.day().month(.defaultDigits).hour().minute())
        if clip.isLoop {
            return "Schleife \(clip.duration.formatted(.number.precision(.fractionLength(0 ... 1)))) s · \(when)"
        }
        return "Standbild · \(when)"
    }

    /// Writes the clip in the background and adds it to the gallery when done.
    func save(_ clip: FreezeClip, name: String) {
        let created = Date()
        guard onDisk else {
            let thumb = clip.frame(clip.frames.count / 2).map { NSImage(cgImage: $0, size: .zero) }
            items.insert(FreezeItem(id: clip.id, name: name, created: created, frameCount: max(clip.frames.count, 1), fps: clip.fps,
                                    width: clip.width, height: clip.height, thumbnail: thumb), at: 0)
            return
        }
        Task.detached(priority: .utility) {
            let result = Self.write(clip, name: name, created: created)
            await MainActor.run {
                switch result {
                case .success(let item): self.items.insert(item, at: 0)
                case .failure(let error): self.onLog?("Freeze nicht gespeichert: \(error.localizedDescription)")
                }
            }
        }
    }

    nonisolated private static func write(_ clip: FreezeClip, name: String, created: Date) -> Result<FreezeItem, Error> {
        let dir = folder(clip.id)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let frames = clip.isLoop ? clip.frames : [clip.stillJPEG()].compactMap { $0 }
            guard !frames.isEmpty else { throw CocoaError(.fileWriteUnknown) }
            for (i, jpeg) in frames.enumerated() {
                try jpeg.write(to: dir.appendingPathComponent(frameName(i)), options: .atomic)
            }
            let info = Info(name: name, created: created, frameCount: frames.count, fps: clip.fps, width: clip.width, height: clip.height)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            try encoder.encode(info).write(to: dir.appendingPathComponent("info.json"), options: .atomic)
            // Thumbnail: middle frame, 320 px wide.
            var thumb: NSImage?
            if let image = FrameRenderer.decode(frames[frames.count / 2]),
               let small = JPEG.encode(image, quality: 0.7, maxSide: 320) {
                try? small.write(to: dir.appendingPathComponent("thumb.jpg"), options: .atomic)
                thumb = NSImage(data: small)
            }
            return .success(FreezeItem(id: clip.id, name: name, created: created, frameCount: frames.count, fps: clip.fps,
                                       width: clip.width, height: clip.height, thumbnail: thumb))
        } catch {
            try? FileManager.default.removeItem(at: dir)
            return .failure(error)
        }
    }

    /// Reads all frames of a saved freeze (off the main thread).
    func loadClip(_ item: FreezeItem) async -> FreezeClip? {
        guard onDisk else {
            // Preview: the thumbnail as a still.
            guard let image = item.thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return FreezeClip(id: item.id, still: image, jpeg: nil)
        }
        let id = item.id, count = item.frameCount, fps = item.fps, w = item.width, h = item.height
        return await Task.detached(priority: .userInitiated) { () -> FreezeClip? in
            let dir = Self.folder(id)
            var frames: [Data] = []
            for i in 0 ..< count {
                guard let data = try? Data(contentsOf: dir.appendingPathComponent(Self.frameName(i))) else { return nil }
                frames.append(data)
            }
            return FreezeClip(id: id, frames: frames, fps: fps, width: w, height: h)
        }.value
    }

    func rename(_ item: FreezeItem, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].name = trimmed
        guard onDisk else { return }
        let i = items[index]
        let info = Info(name: trimmed, created: i.created, frameCount: i.frameCount, fps: i.fps, width: i.width, height: i.height)
        let url = Self.folder(item.id).appendingPathComponent("info.json")
        do {
            try JSONEncoder().encode(info).write(to: url, options: .atomic)
        } catch {
            onLog?("Umbenennen fehlgeschlagen: \(error.localizedDescription)")
        }
    }

    /// Moves the freeze to the Trash (recoverable from there).
    func delete(_ item: FreezeItem) {
        delete([item])
    }

    /// Moves the freezes to the Trash (each on its own: one failure does not stop the others).
    func delete(_ items: [FreezeItem]) {
        guard onDisk else {
            let ids = Set(items.map(\.id))
            self.items.removeAll { ids.contains($0.id) }
            return
        }
        var gone: Set<UUID> = []
        for item in items {
            do {
                try FileManager.default.trashItem(at: Self.folder(item.id), resultingItemURL: nil)
                gone.insert(item.id)
            } catch {
                onLog?("Löschen von „\(item.name)“ fehlgeschlagen: \(error.localizedDescription)")
            }
        }
        self.items.removeAll { gone.contains($0.id) }
    }

    func revealInFinder() {
        guard onDisk else { return }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([Self.directory])
    }
}
