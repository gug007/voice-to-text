import AppKit
import SwiftUI

/// The search field at the top of the settings sidebar.
///
/// An `NSSearchField`, the control History's toolbar search is, so the two
/// look and clear alike. AppKit rather than a SwiftUI `TextField` because the
/// field has to answer ↑ ↓ Return and Esc itself while it has focus: they
/// arrive here as the field editor's commands (`moveUp:`, `insertNewline:`,
/// `cancelOperation:`), which a SwiftUI field doesn't hand on.
struct SidebarSearchField: NSViewRepresentable {
    @Binding var text: String
    /// Changed to move keyboard focus into the field (⌘F), selecting what's
    /// in it.
    var focusRequest: Int
    /// ↑ (−1) or ↓ (+1). True when the press was used.
    var onMove: (Int) -> Bool
    /// Return. True when it was used.
    var onSubmit: () -> Bool
    /// Esc in an empty field: hand focus back to the list.
    var onExit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search"
        field.setAccessibilityLabel("Search settings")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        field.sendsSearchStringImmediately = true
        field.maximumRecents = 0
        field.lineBreakMode = .byTruncatingTail
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.focusRequest = focusRequest
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            // After this update, so the window is settled when focus moves.
            DispatchQueue.main.async {
                guard let window = field.window, window.makeFirstResponder(field) else { return }
                field.currentEditor()?.selectAll(nil)
            }
        }
    }

    /// The column's width, the control's own height.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSearchField, context: Context) -> CGSize? {
        CGSize(
            width: proposal.width ?? nsView.intrinsicContentSize.width,
            height: nsView.intrinsicContentSize.height
        )
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SidebarSearchField
        var focusRequest = 0

        init(_ parent: SidebarSearchField) {
            self.parent = parent
        }

        /// Every keystroke, and the field's own clear button.
        @objc func searchChanged(_ sender: NSSearchField) {
            sync(sender.stringValue)
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            sync(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                return parent.onMove(-1)
            case #selector(NSResponder.moveDown(_:)):
                return parent.onMove(1)
            case #selector(NSResponder.insertNewline(_:)):
                return parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)):
                // Esc clears; Esc again, in the empty field, leaves it.
                if textView.string.isEmpty {
                    parent.onExit()
                } else {
                    textView.string = ""
                    (control as? NSSearchField)?.stringValue = ""
                    sync("")
                }
                return true
            default:
                return false
            }
        }

        private func sync(_ value: String) {
            guard parent.text != value else { return }
            parent.text = value
        }
    }
}
