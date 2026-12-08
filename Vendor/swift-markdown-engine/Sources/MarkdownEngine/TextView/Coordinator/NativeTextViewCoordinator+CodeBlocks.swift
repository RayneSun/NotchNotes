//
//  NativeTextViewCoordinator+CodeBlocks.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Tracks code-block selections in the document so the host can render the
//  small "copy code" button overlay on top of every fenced code block.
//

import AppKit

extension NativeTextViewCoordinator {
    func updateCodeBlockSelection(textView: NSTextView) {
        guard let onCodeBlockSelectionChange else { return }
        let tokens = parsedDocument(for: textView.string).fencedCodeTokens
        guard let textContainer = textView.textContainer, !tokens.isEmpty else {
            onCodeBlockSelectionChange([])
            return
        }

        let nsText = textView.string as NSString
        let scrollOffset = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let caretLocation = textView.selectedRange().location

        // One-shot full-document layout per document; fixes stale Y from TextKit 2's lazy layout without per-update cost.
        if !didEnsureLayoutForCurrentDocument, let tlm = textView.textLayoutManager {
            tlm.ensureLayout(for: tlm.documentRange)
            didEnsureLayoutForCurrentDocument = true
        }

        let selections: [CodeBlockSelection] = tokens.compactMap { originalIndex, token in
            if activeTokenIndices.contains(originalIndex),
               !configuration.codeBlock.showsFencesOnlyAtCaret ||
                token.markerRanges.contains(where: { NSLocationInRange(caretLocation, $0) }) {
                return nil
            }
            guard var boundingRect = textView.viewRect(forCharacterRange: token.range, using: layoutBridge) else { return nil }

            boundingRect.origin.x = textView.textContainerOrigin.x - scrollOffset.x
            boundingRect.size.width = textContainer.containerSize.width

            return CodeBlockSelection(
                id: originalIndex,
                rect: boundingRect,
                language: MarkdownTokenizer.extractLanguage(from: token, in: textView.string),
                code: nsText.substring(with: token.contentRange)
            )
        }

        onCodeBlockSelectionChange(selections)
    }
}
