import Foundation

/// Local image links shared by the Markdown files and the in-app editor.
public enum NoteImageLinks {
    private static let legacySyntax = try! NSRegularExpression(
        pattern: #"(`+)[^`\r\n]*?\1|(?<!\\)!\[\[([^\]\r\n]+)\]\]"#
    )

    public static func markdown(label: String, filename: String, width: Double? = nil) -> String {
        let alt = label.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let path = filename.addingPercentEncoding(withAllowedCharacters: allowed) ?? filename
        let title = width.map { " \"width=\($0)\"" } ?? ""
        return "![\(alt)](Images/\(path)\(title))"
    }

    static func migrate(_ snapshot: PersistedNotes, in directory: URL) -> PersistedNotes {
        var migrated = snapshot
        migrated.tabs = snapshot.tabs.map { original in
            var tab = original
            let source = tab.text as NSString
            var changes: [(range: NSRange, markdown: String)] = []
            var offset = 0
            var fence: (character: Character, length: Int)?
            while offset < source.length {
                var next = 0
                var end = 0
                source.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: offset, length: 0))
                let line = NSRange(location: offset, length: end - offset)
                let trimmed = source.substring(with: line).drop(while: { $0 == " " || $0 == "\t" })
                if let openFence = fence {
                    if NoteTitleExtractor.isClosingFence(trimmed, matching: openFence) { fence = nil }
                } else if let opened = NoteTitleExtractor.parseOpeningFence(trimmed) {
                    fence = opened
                } else {
                    for match in legacySyntax.matches(in: tab.text, range: line) {
                        let content = match.range(at: 2)
                        if content.location != NSNotFound,
                           let replacement = migrateReference(source.substring(with: content), in: directory) {
                            changes.append((match.range, replacement))
                        }
                    }
                }
                offset = next
            }
            guard !changes.isEmpty else { return tab }

            let result = NSMutableString(string: tab.text)
            for change in changes.reversed() { result.replaceCharacters(in: change.range, with: change.markdown) }
            let (start, length) = NoteStorage.clampedSelection(
                location: tab.selectionLocation, length: tab.selectionLength, for: tab.text
            )
            func migratedOffset(_ oldOffset: Int) -> Int {
                var delta = 0
                for (range, markdown) in changes {
                    if oldOffset <= range.location { break }
                    if oldOffset < NSMaxRange(range) {
                        return range.location + delta + min(oldOffset - range.location, markdown.utf16.count)
                    }
                    delta += markdown.utf16.count - range.length
                }
                return oldOffset + delta
            }
            tab.text = result as String
            tab.selectionLocation = migratedOffset(start)
            tab.selectionLength = migratedOffset(start + length) - migratedOffset(start)
            return tab
        }
        return migrated
    }

    private static func migrateReference(_ content: String, in directory: URL) -> String? {
        let fields = content.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let label = fields.first, !label.isEmpty else { return nil }
        let id = fields.dropFirst().compactMap(UUID.init(uuidString:)).first?.uuidString
        let width = fields.dropFirst().compactMap(Double.init).first { $0.isFinite && $0 > 0 }
        let candidates = [id, label].compactMap { $0 }.filter { !$0.contains("/") && !$0.contains("\\") && !$0.hasPrefix(".") }
        let files = FileManager.default
        let images = directory.appendingPathComponent("Images", isDirectory: true)
        let fallback = NoteStorage.builtInDefaultDataDirectoryURL()?.appendingPathComponent("Images", isDirectory: true)
        for candidate in candidates {
            let filename = candidate.lowercased().hasSuffix(".png") ? candidate : "\(candidate).png"
            let destination = images.appendingPathComponent(filename)
            if files.fileExists(atPath: destination.path) {
                return markdown(label: label, filename: filename, width: width)
            }
            if let source = fallback?.appendingPathComponent(filename), files.fileExists(atPath: source.path) {
                do {
                    try files.createDirectory(at: images, withIntermediateDirectories: true)
                    try files.copyItem(at: source, to: destination)
                    return markdown(label: label, filename: filename, width: width)
                } catch {
                    // Leave the old reference usable through the application's fallback provider.
                    return nil
                }
            }
        }
        return nil
    }
}
