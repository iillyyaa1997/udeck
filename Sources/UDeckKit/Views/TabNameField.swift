import AppKit
import SwiftUI

/// A tab's name as it is typed. An AppKit field, as a message's is
/// (`MessageEditor`): it takes the keyboard once it is in the window, its text
/// selected. SwiftUI's, asked for the focus as it appeared, did not get it
/// (12-03, the lab on macOS 27): the name typed for a new tab went nowhere.
struct TabNameField: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont
    var color: NSColor
    /// Return, or the keyboard gone elsewhere: a half-typed name is kept. Escape is the panel's.
    var onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.stringValue = text
        field.setAccessibilityIdentifier("panel.tab.name")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.font = font
        field.textColor = color
    }

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Not within the pass that puts it there.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
                currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TabNameField

        init(_ parent: TabNameField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) { parent.onDone() }
    }
}
