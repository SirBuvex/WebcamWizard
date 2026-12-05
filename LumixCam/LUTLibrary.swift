import AppKit
import Foundation
import LumixPTP

/// LUTs the user imported, kept in ~/Library/Application Support/LumixCam/LUTs.
/// Import takes .cube files, folders (searched recursively) and .zip archives such as the
/// packages ARRI provides; subfolders are kept and shown as groups in the browser.
@MainActor
final class LUTLibrary: ObservableObject {
    struct Entry: Identifiable, Hashable {
        let url: URL
        let name: String
        /// Subfolder inside the library ("" for top level), used as group in the browser.
        let group: String
        var id: URL { url }
    }

    @Published private(set) var entries: [Entry] = []

    let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LumixCam/LUTs", isDirectory: true)
    }()

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let root = folder.standardizedFileURL.path
        let found = Self.cubeFiles(in: folder).map { url -> Entry in
            let dir = url.deletingLastPathComponent().standardizedFileURL.path
            let group = dir.hasPrefix(root) ? String(dir.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : ""
            return Entry(url: url, name: url.deletingPathExtension().lastPathComponent, group: group)
        }
        entries = found.sorted { ($0.group, $0.name.localizedLowercase) < ($1.group, $1.name.localizedLowercase) }
    }

    /// Copies valid .cube files from the given files, folders or zip archives into the library.
    /// Returns how many were imported and the names of files that were not valid 3D LUTs.
    func importItems(_ urls: [URL]) -> (imported: Int, rejected: [String]) {
        var imported = 0
        var rejected: [String] = []
        let fm = FileManager.default
        for url in urls {
            var sources: [(file: URL, base: URL)] = []
            var tempDir: URL?
            if url.pathExtension.lowercased() == "zip" {
                let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                if Self.unzip(url, to: dir) {
                    tempDir = dir
                    sources = Self.cubeFiles(in: dir).map { ($0, dir) }
                } else {
                    rejected.append(url.lastPathComponent)
                }
            } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                sources = Self.cubeFiles(in: url).map { ($0, url.deletingLastPathComponent()) }
            } else {
                sources = [(url, url.deletingLastPathComponent())]
            }

            let groupName = url.deletingPathExtension().lastPathComponent
            for (file, base) in sources {
                guard let text = try? String(contentsOf: file, encoding: .utf8), (try? CubeLUT(parsing: text)) != nil else {
                    rejected.append(file.lastPathComponent)
                    continue
                }
                // Keep the archive's / folder's structure below a group named after it.
                var relative = file.deletingLastPathComponent().path.replacingOccurrences(of: base.path, with: "")
                relative = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if tempDir != nil { relative = relative.isEmpty ? groupName : "\(groupName)/\(relative)" }
                let targetDir = relative.isEmpty ? folder : folder.appendingPathComponent(relative, isDirectory: true)
                try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                let target = targetDir.appendingPathComponent(file.lastPathComponent)
                try? fm.removeItem(at: target)
                if (try? fm.copyItem(at: file, to: target)) != nil { imported += 1 }
            }
            if let tempDir { try? fm.removeItem(at: tempDir) }
        }
        reload()
        return (imported, rejected)
    }

    func delete(_ entry: Entry) {
        try? FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        reload()
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    private static func cubeFiles(in dir: URL) -> [URL] {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        return e.compactMap { $0 as? URL }
            .filter { $0.pathExtension.lowercased() == "cube" && !$0.path.contains("__MACOSX") }
    }

    private static func unzip(_ zip: URL, to dir: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, dir.path]
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
