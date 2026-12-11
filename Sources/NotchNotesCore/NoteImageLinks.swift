import Foundation

/// Local image links shared by the Markdown files and the in-app editor.
public enum NoteImageLinks {
    private static let legacySyntax = try! NSRegularExpression(
        pattern: #"(`+)[^`\r\n]*?\1|(?<!\\)!\[\[([^\]\r\n]+)\]\]"#
    )
    private static let attachmentSyntax = try! NSRegularExpression(
        pattern: #"(`+)[^`\r\n]*?\1|(?<!\\)!\[(?:\\.|[^\]\\\r\n])*\]\((?:\./)?Images/([^/\\\s()<>]+)(?:[ \t]+"[^"\r\n]*")?\)"#
    )

    public static func markdown(label: String, filename: String, width: Double? = nil) -> String {
        let alt = label.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        let title = width.map { " \"width=\($0)\"" } ?? ""
        return "![\(alt)](Images/\(encodedFilename(filename))\(title))"
    }

    static func copyAttachments(in text: String, from source: URL, to destination: URL) throws -> String {
        let files = FileManager.default
        let sourceImages = source.appendingPathComponent("Images", isDirectory: true)
        let targetImages = destination.appendingPathComponent("Images", isDirectory: true)
        let original = text as NSString
        var mapped: [String: String] = [:]
        var replacements: [(NSRange, String)] = []
        try forEachProseLine(in: original) { line in
            for match in attachmentSyntax.matches(in: text, range: line) {
                let range = match.range(at: 2)
                guard range.location != NSNotFound,
                      let filename = original.substring(with: range).removingPercentEncoding,
                      !filename.isEmpty, !filename.hasPrefix("."),
                      !filename.contains("/"), !filename.contains("\\"),
                      filename.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                let input = sourceImages.appendingPathComponent(filename)
                guard files.fileExists(atPath: input.path) else { continue }
                if mapped[filename] == nil {
                    let values = try input.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                    try files.createDirectory(at: targetImages, withIntermediateDirectories: true)
                    let candidate = targetImages.appendingPathComponent(filename)
                    if files.fileExists(atPath: candidate.path) {
                        if files.contentsEqual(atPath: input.path, andPath: candidate.path) {
                            mapped[filename] = filename
                        } else {
                            let suffix = input.pathExtension
                            let unique = UUID().uuidString + (suffix.isEmpty ? "" : "." + suffix)
                            try files.copyItem(at: input, to: targetImages.appendingPathComponent(unique))
                            mapped[filename] = unique
                        }
                    } else {
                        try files.copyItem(at: input, to: candidate)
                        mapped[filename] = filename
                    }
                }
                if let saved = mapped[filename], saved != filename {
                    replacements.append((range, encodedFilename(saved)))
                }
            }
        }
        guard !replacements.isEmpty else { return text }
        let body = NSMutableString(string: text)
        for (range, replacement) in replacements.reversed() { body.replaceCharacters(in: range, with: replacement) }
        return body as String
    }

    static func migrate(_ snapshot: PersistedNotes, in directory: URL) -> PersistedNotes {
        var migrated = snapshot
        migrated.tabs = snapshot.tabs.map { original in
            var tab = original
            let source = tab.text as NSString
            var changes: [(range: NSRange, markdown: String)] = []
            forEachProseLine(in: source) { line in
                for match in legacySyntax.matches(in: tab.text, range: line) {
                    let content = match.range(at: 2)
                    if content.location != NSNotFound,
                       let replacement = migrateReference(source.substring(with: content), in: directory) {
                        changes.append((match.range, replacement))
                    }
                }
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

    private static func forEachProseLine(in source: NSString, _ body: (NSRange) throws -> Void) rethrows {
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
                try body(line)
            }
            offset = next
        }
    }

    private static func encodedFilename(_ filename: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return filename.addingPercentEncoding(withAllowedCharacters: allowed) ?? filename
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
