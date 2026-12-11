import CryptoKit
import Foundation

enum MarkdownNoteFiles {
    private struct Index: Codable {
        let version: Int
        let activeTabID: UUID
        let savedAt: Date
        let notes: [Entry]
    }

    private struct Entry: Codable {
        let id: UUID
        let filename: String
        let createdAt: Date
        let selectionLocation: Int?
        let selectionLength: Int?
        let customTitle: String?
        let applicationBundleIdentifier: String?
        let bodyHash: String

        init(tab: NoteTab, filename: String) {
            id = tab.id
            self.filename = filename
            createdAt = tab.createdAt
            selectionLocation = tab.selectionLocation
            selectionLength = tab.selectionLength
            customTitle = tab.customTitle
            applicationBundleIdentifier = tab.applicationBundleIdentifier
            bodyHash = MarkdownNoteFiles.hash(Data(tab.text.utf8))
        }

        func tab(with text: String) -> NoteTab {
            let (location, length) = NoteStorage.clampedSelection(
                location: selectionLocation, length: selectionLength, for: text
            )
            return NoteTab(
                id: id, text: text, createdAt: createdAt, selectionLocation: location,
                selectionLength: length, customTitle: customTitle,
                applicationBundleIdentifier: applicationBundleIdentifier
            )
        }
    }

    static func indexURL(in directory: URL) -> URL {
        directory.appendingPathComponent("Metadata/index.json")
    }

    static func exists(in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: indexURL(in: directory).path)
    }

    static func read(in directory: URL) throws -> PersistedNotes {
        try read(in: directory, index: readIndex(at: indexURL(in: directory)))
    }

    private static func read(in directory: URL, index: Index) throws -> PersistedNotes {
        let tabs = try index.notes.map { entry in
            let url = directory.appendingPathComponent(entry.filename)
            let text = try String(contentsOf: url, encoding: .utf8)
            return entry.tab(with: text)
        }
        return PersistedNotes(tabs: tabs, activeTabID: index.activeTabID, savedAt: index.savedAt)
    }

    static func open(_ file: URL, in directory: URL) throws -> PersistedNotes {
        let source = file.resolvingSymlinksInPath().standardizedFileURL
        let location = directory.resolvingSymlinksInPath().standardizedFileURL
        let filename = source.lastPathComponent
        guard ["md", "markdown"].contains(source.pathExtension.lowercased()),
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw NoteStorageError.fileNotFound(file.path)
        }

        let index = try readIndex(at: indexURL(in: directory))
        var snapshot = try read(in: directory, index: index)
        let inWorkspace = source.deletingLastPathComponent().path == location.path
        if inWorkspace, let existing = index.notes.first(where: { $0.filename == filename }) {
            snapshot.activeTabID = existing.id
            snapshot.savedAt = Date()
            try write(snapshot, in: directory)
            return snapshot
        }

        let text = try String(contentsOf: source, encoding: .utf8)
        let body = inWorkspace ? text : try NoteImageLinks.copyAttachments(
            in: text, from: source.deletingLastPathComponent(), to: directory
        )
        let tab = NoteTab(text: body)
        snapshot.tabs.append(tab)
        snapshot.activeTabID = tab.id
        snapshot.savedAt = Date()
        let adoptInPlace = inWorkspace && isNoteFilename(filename) && !index.notes.contains {
            filenameKey($0.filename) == filenameKey(filename)
        }
        try write(snapshot, in: directory, adopting: adoptInPlace ? (tab.id, filename) : nil)
        return snapshot
    }

    // The caller holds the same lock that protects legacy notes.json.
    static func write(
        _ snapshot: PersistedNotes,
        in directory: URL,
        copyingNamesFrom source: URL? = nil,
        adopting: (noteID: UUID, filename: String)? = nil
    ) throws {
        let files = FileManager.default
        let indexFile = indexURL(in: directory)
        let metadata = indexFile.deletingLastPathComponent()
        let pendingFile = metadata.appendingPathComponent("pending-index.json")
        try files.createDirectory(at: metadata, withIntermediateDirectories: true)

        let previous = try readIndexIfPresent(at: indexFile)
        let pending = try readIndexIfPresent(at: pendingFile)
        let sourceIndex = try source.flatMap { try readIndexIfPresent(at: indexURL(in: $0)) }
        let previousEntries = Dictionary(uniqueKeysWithValues: (previous?.notes ?? []).map { ($0.id, $0) })
        let pendingEntries = Dictionary(uniqueKeysWithValues: (pending?.notes ?? []).map { ($0.id, $0) })
        let sourceEntries = Dictionary(uniqueKeysWithValues: (sourceIndex?.notes ?? []).map { ($0.id, $0) })
        var occupied = Set(try files.contentsOfDirectory(atPath: directory.path).map(filenameKey))
        occupied.formUnion(pendingEntries.values.map { filenameKey($0.filename) })
        for entry in previousEntries.values {
            let url = directory.appendingPathComponent(entry.filename)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw StorageDirectoryError.corruptedArchive(url.path)
            }
        }

        let entries = snapshot.tabs.enumerated().map { position, tab in
            let filename: String
            if let existing = previousEntries[tab.id] ?? pendingEntries[tab.id] {
                filename = existing.filename
            } else if let adopting, adopting.noteID == tab.id {
                filename = adopting.filename
            } else if let original = sourceEntries[tab.id], occupied.insert(filenameKey(original.filename)).inserted {
                filename = original.filename
            } else {
                filename = newFilename(for: tab, position: position, occupied: &occupied)
            }
            return Entry(tab: tab, filename: filename)
        }
        let index = Index(version: 1, activeTabID: snapshot.activeTabID, savedAt: snapshot.savedAt, notes: entries)
        try validate(index, at: indexFile)
        // Reserve filenames so a retry after a partial migration uses the same files.
        try writeIndex(index, to: pendingFile)

        for (tab, entry) in zip(snapshot.tabs, entries) {
            let destination = directory.appendingPathComponent(entry.filename)
            let previousEntry = previousEntries[tab.id]
            if files.fileExists(atPath: destination.path) {
                let values = try destination.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw StorageDirectoryError.corruptedArchive(destination.path)
                }
                // An edit in another editor stays on disk when this note's body is unchanged.
                if previousEntry?.bodyHash == entry.bodyHash { continue }
                let existing = try Data(contentsOf: destination)
                let existingHash = hash(existing)
                if existingHash == entry.bodyHash { continue }
                if existingHash != (previousEntry ?? pendingEntries[tab.id])?.bodyHash {
                    try saveConflict(existing, filename: entry.filename, in: metadata)
                }
            } else if previousEntry != nil {
                throw StorageDirectoryError.corruptedArchive(destination.path)
            }
            try Data(tab.text.utf8).write(to: destination, options: .atomic)
        }

        try writeIndex(index, to: indexFile)
        let retained = Set(entries.map(\.id))
        for entry in previousEntries.values where !retained.contains(entry.id) {
            let url = directory.appendingPathComponent(entry.filename)
            if files.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                if hash(data) != entry.bodyHash {
                    try saveConflict(data, filename: entry.filename, in: metadata)
                }
                try files.removeItem(at: url)
            }
        }
        try files.removeItem(at: pendingFile)
    }

    private static func readIndexIfPresent(at url: URL) throws -> Index? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try readIndex(at: url)
    }

    private static func readIndex(at url: URL) throws -> Index {
        guard let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(Index.self, from: data) else {
            throw StorageDirectoryError.corruptedArchive(url.path)
        }
        try validate(index, at: url)
        return index
    }

    private static func validate(_ index: Index, at url: URL) throws {
        guard index.version == 1, !index.notes.isEmpty,
              Set(index.notes.map(\.id)).count == index.notes.count,
              Set(index.notes.map { filenameKey($0.filename) }).count == index.notes.count,
              index.notes.allSatisfy({ isNoteFilename($0.filename) }) else {
            throw StorageDirectoryError.corruptedArchive(url.path)
        }
    }

    private static func isNoteFilename(_ filename: String) -> Bool {
        !filename.hasPrefix(".") && filename.lowercased().hasSuffix(".md")
            && !filename.contains("/") && !filename.contains("\\")
    }

    private static func writeIndex(_ index: Index, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(index).write(to: url, options: .atomic)
    }

    private static func newFilename(for tab: NoteTab, position: Int, occupied: inout Set<String>) -> String {
        let title = tab.displayTitle(index: position)
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:*?\"<>|"))
        let clean = title.components(separatedBy: invalid).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        // Leave room for the suffix and keep multibyte filenames below the filesystem limit.
        var stem = ""
        for character in clean {
            guard stem.utf8.count + String(character).utf8.count <= 180 else { break }
            stem.append(character)
        }
        if stem.isEmpty { stem = "Untitled \(position + 1)" }
        let shortID = tab.id.uuidString.lowercased().prefix(8)
        let simple = "\(stem).md"
        if occupied.insert(filenameKey(simple)).inserted { return simple }
        let withID = "\(stem)-\(shortID).md"
        if occupied.insert(filenameKey(withID)).inserted { return withID }
        var number = 2
        while true {
            let candidate = "\(stem)-\(shortID)-\(number).md"
            if occupied.insert(filenameKey(candidate)).inserted { return candidate }
            number += 1
        }
    }

    private static func filenameKey(_ filename: String) -> String {
        filename.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func saveConflict(_ data: Data, filename: String, in metadata: URL) throws {
        let directory = metadata.appendingPathComponent("Conflicts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(UUID().uuidString)-\(filename)")
        try data.write(to: destination, options: .atomic)
    }
}
