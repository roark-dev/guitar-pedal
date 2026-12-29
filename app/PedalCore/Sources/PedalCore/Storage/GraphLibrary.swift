import Foundation
import Observation

/// The custom-effect library: one JSON file per graph in a folder, index derived from the
/// folder listing (EFFECT_GRAPH.md "Storage on the phone"). No database, so a file can be
/// dropped in by hand, synced by iCloud Drive, or mailed as `.pedalfx.json`.
@MainActor
@Observable
public final class GraphLibrary {

    public static let fileExtension = "json"
    public static let exportSuffix = ".pedalfx.json"
    public static let folderName = "CustomEffects"

    public private(set) var graphs: [EffectGraph] = []
    public private(set) var folder: URL
    /// Files that could not be read, for the Library screen to show.
    public private(set) var unreadableFiles: [String] = []
    public private(set) var lastError: String?

    public init(folder: URL) {
        self.folder = folder
        reload()
    }

    // MARK: Locations

    /// `~/Library/Application Support/BTPedal/CustomEffects` (per-app container on iOS).
    public static func localFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("BTPedal", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// The iCloud Drive container's `Documents/CustomEffects`, or nil when iCloud is
    /// unavailable (not signed in, no entitlement — the free-Apple-ID build has none).
    /// Must be called off the main thread; it can block.
    nonisolated public static func iCloudFolder() -> URL? {
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
        return container.appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// Switch folders (local ↔ iCloud). Existing local files are copied over if the
    /// destination does not already hold them, so toggling iCloud on never loses work.
    public func move(to newFolder: URL, copyingExisting: Bool = true) {
        let old = folder
        folder = newFolder
        ensureFolder()
        if copyingExisting, old != newFolder {
            let fm = FileManager.default
            for g in graphs {
                let dst = fileURL(for: g.id)
                if !fm.fileExists(atPath: dst.path) {
                    try? fm.copyItem(at: old.appendingPathComponent(fileName(for: g.id)), to: dst)
                }
            }
        }
        reload()
    }

    // MARK: Index

    public func reload() {
        ensureFolder()
        var loaded: [EffectGraph] = []
        var bad: [String] = []
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in urls where url.pathExtension == Self.fileExtension {
            do {
                let g = try EffectGraph.decode(Data(contentsOf: url))
                loaded.append(g)
            } catch {
                bad.append(url.lastPathComponent)
            }
        }
        graphs = loaded.sorted { a, b in
            a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
        }
        unreadableFiles = bad.sorted()
    }

    public func graph(id: UUID) -> EffectGraph? {
        graphs.first(where: { $0.id == id })
    }

    // MARK: Writing

    /// Writes (or overwrites) the graph's file and refreshes the index.
    public func save(_ graph: EffectGraph) throws {
        ensureFolder()
        var g = graph
        if g.created == nil { g.created = EffectGraph.nowString() }
        let data = try g.fileData()
        try data.write(to: fileURL(for: g.id), options: .atomic)
        reload()
    }

    public func delete(id: UUID) throws {
        let url = fileURL(for: id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        reload()
    }

    /// Copy the current library's examples in when the library is empty (simulator mode
    /// convenience; also what a first launch looks like).
    public func seedExamplesIfEmpty() {
        guard graphs.isEmpty, unreadableFiles.isEmpty else { return }
        for g in GraphExamples.all {
            try? save(g)
        }
    }

    // MARK: Import / export

    /// Import a `.pedalfx.json` (or any graph JSON). If a *different* graph with the same
    /// id already exists, the import gets a fresh id so nothing is silently overwritten.
    @discardableResult
    public func importGraph(from url: URL) throws -> EffectGraph {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        var g = try EffectGraph.decode(Data(contentsOf: url))
        if let existing = graph(id: g.id), existing != g {
            g.id = UUID()
        }
        try save(g)
        return g
    }

    /// A temporary file named `<name>.pedalfx.json` for the share sheet.
    public func exportURL(for graph: EffectGraph) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BTPedalExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(graph.name + Self.exportSuffix)
        try graph.fileData().write(to: url, options: .atomic)
        return url
    }

    // MARK: Private

    private func fileName(for id: UUID) -> String {
        id.uuidString.lowercased() + "." + Self.fileExtension
    }

    private func fileURL(for id: UUID) -> URL {
        folder.appendingPathComponent(fileName(for: id))
    }

    private func ensureFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            lastError = nil
        } catch {
            lastError = "Cannot create \(folder.path): \(error.localizedDescription)"
        }
    }
}
