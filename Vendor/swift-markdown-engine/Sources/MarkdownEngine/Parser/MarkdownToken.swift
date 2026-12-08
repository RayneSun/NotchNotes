//
//  MarkdownToken.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 18.02.26.
//

// Defines the basic Markdown building blocks the editor works with (bold,
// links, code, LaTeX, etc.), plus shared text attributes.
import AppKit
import Foundation

extension NSAttributedString.Key {
    public static let wikiLinkID = NSAttributedString.Key("NodeLinkID")
    public static let taskCheckbox = NSAttributedString.Key("TaskCheckbox")
}

enum MarkdownTokenKind {
    case italic
    case boldItalic
    case bold
    case strikethrough
    case link
    case wikiLink
    case heading
    case codeBlock
    case inlineCode
    case blockLatex
    case inlineLatex
    case imageEmbed
}

struct MarkdownToken {
    let kind: MarkdownTokenKind
    let range: NSRange
    let contentRange: NSRange
    let markerRanges: [NSRange]
}

extension MarkdownToken {
    func standaloneParagraphRange(in text: NSString) -> NSRange? {
        let paragraphRange = text.paragraphRange(for: range)
        let paragraphText = text.substring(with: paragraphRange) as NSString
        let tokenRelativeRange = NSRange(
            location: range.location - paragraphRange.location,
            length: range.length
        )
        let mutableParagraph = paragraphText.mutableCopy() as! NSMutableString
        mutableParagraph.replaceCharacters(in: tokenRelativeRange, with: "")
        return mutableParagraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? paragraphRange : nil
    }

    func containsSelectionOrStandaloneParagraph(_ selectionLocation: Int, in text: NSString) -> Bool {
        if NSLocationInRange(selectionLocation, range) {
            return true
        }

        guard (0...text.length).contains(selectionLocation),
              let paragraphRange = standaloneParagraphRange(in: text) else {
            return false
        }
        let selectionParagraph = text.paragraphRange(for: NSRange(location: selectionLocation, length: 0))
        return selectionParagraph.location == paragraphRange.location
    }
}
