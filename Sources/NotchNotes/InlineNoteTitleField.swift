import AppKit
import SwiftUI

struct InlineNoteTitleField: NSViewRepresentable {
    let title: String
    let label: String
    let help: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.stringValue = title
        field.font = .systemFont(ofSize: 11.5, weight: .medium)
        field.textColor = .labelColor
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.toolTip = help
        field.setAccessibilityLabel(label)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        field.delegate = nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    @MainActor
    private final class Field: NSTextField {
        private var selectedInitialTitle = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, !self.selectedInitialTitle else { return }
                self.selectedInitialTitle = true
                if let panel = window as? NotchPanel {
                    panel.allowsKeyActivation = true
                    panel.makeKeyAndOrderFront(nil)
                }
                self.selectText(nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onCommit: (String) -> Void
        var onCancel: () -> Void
        private var didFinish = false

        init(onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            commit(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                commit(textView.string)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if !didFinish {
                    didFinish = true
                    onCancel()
                }
                return true
            }
            return false
        }

        private func commit(_ title: String) {
            guard !didFinish else { return }
            didFinish = true
            onCommit(title)
        }
    }
}
