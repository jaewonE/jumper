import AppKit
import SwiftUI

/// Field editor for the query field.
///
/// Keys are read here, after the input method has had them, rather than in
/// an event monitor in front of it. When Enter or Tab ends a Hangul
/// syllable, the syllable is committed first and the key arrives as one
/// command, so "로파이" runs as "로파이", once. If an input method commits
/// and swallows the key instead, the key is replayed once afterwards.
final class QueryFieldEditor: NSTextView {
    /// Set while a key that arrived mid-composition is waiting to be seen.
    private var pendingCommand: Selector?
    private var commandSeen = false

    /// Debug log of key handling for the IME self-test.
    static var trace: ((String) -> Void)?

    /// True while a run, `make`, or routine result is shown: text cannot be edited,
    /// while Esc and ⌘ shortcuts still work.
    var isLocked: () -> Bool = { false }

    /// True whenever the insertion caret should be hidden (read-only field, or
    /// keyboard selection is on the alert/action strip/app grid below).
    var isCursorHidden: () -> Bool = { false }

    /// Called with the whole text, marked part included, whenever an input
    /// method changes or ends its composition, so the placeholder hides
    /// as soon as anything is being typed.
    var onCompositionChange: ((String) -> Void)?

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onCompositionChange?(self.string)
    }

    override func unmarkText() {
        super.unmarkText()
        onCompositionChange?(string)
    }

    /// Keeps the insertion caret hidden whenever the field is read-only or
    /// keyboard focus is outside the text input, restoring the system accent caret otherwise.
    func syncReadOnlyAppearance() {
        let hide = isLocked() || isCursorHidden()
        let target: NSColor = hide ? .clear : .textInsertionPointColor
        if insertionPointColor != target {
            insertionPointColor = target
        }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        syncReadOnlyAppearance()
        return ok
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        if isLocked() || isCursorHidden() { return }
        super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if isLocked() { return false }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    /// Shows pasted line breaks as symbols of the same length, so the
    /// single-line field never wraps (see QueryText).
    func showLineBreaksAsSymbols() {
        guard QueryText.hasLineBreak(string), let storage = textStorage else { return }
        let ns = string as NSString
        let selection = selectedRanges
        storage.beginEditing()
        for i in 0..<ns.length {
            let c = ns.character(at: i)
            if c == 0x0A { storage.replaceCharacters(in: NSRange(location: i, length: 1), with: String(QueryText.newlineSymbol)) }
            else if c == 0x0D { storage.replaceCharacters(in: NSRange(location: i, length: 1), with: String(QueryText.carriageReturnSymbol)) }
        }
        storage.endEditing()
        selectedRanges = selection
    }

    override func keyDown(with event: NSEvent) {
        let composing = hasMarkedText()
        let keyCode = Int(event.keyCode)
        let replayable: Selector? = switch keyCode {
        case 36, 76: #selector(NSResponder.insertNewline(_:))
        case 48: #selector(NSResponder.insertTab(_:))
        default: nil
        }
        guard composing, let replayable else {
            super.keyDown(with: event)
            return
        }
        Self.trace?("keyDown \(keyCode) while composing “\(string)”")
        pendingCommand = replayable
        commandSeen = false
        super.keyDown(with: event)
        if commandSeen {
            pendingCommand = nil
            return
        }
        // Give an asynchronous input method one turn to deliver the key.
        DispatchQueue.main.async { [weak self] in
            guard let self, let selector = self.pendingCommand else { return }
            self.pendingCommand = nil
            if !self.commandSeen && !self.hasMarkedText() {
                Self.trace?("replaying \(NSStringFromSelector(selector))")
                self.doCommand(by: selector)
            }
        }
    }

    override func doCommand(by selector: Selector) {
        if selector == pendingCommand { commandSeen = true }
        Self.trace?("command \(NSStringFromSelector(selector)) text “\(string)” marked \(hasMarkedText())")
        super.doCommand(by: selector)
    }
}

/// The text field itself. Plain AppKit, because SwiftUI's TextField hides
/// the field editor and marked text.
final class QueryTextField: NSTextField {
    override var acceptsFirstResponder: Bool { true }
}

struct QueryField: NSViewRepresentable {
    @ObservedObject var controller: LauncherController
    let placeholder: String

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }


    func makeNSView(context: Context) -> QueryTextField {
        let field = QueryTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 18)
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        // The visible placeholder is drawn by MainView behind the field: a
        // field that is being edited keeps the placeholder it started with
        // in its field editor, so changing it here would not show until
        // editing restarted. This one is for VoiceOver only.
        field.setAccessibilityPlaceholderValue(placeholder)
        field.stringValue = QueryText.display(controller.state.query)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        controller.queryField = field
        return field
    }

    func updateNSView(_ field: QueryTextField, context: Context) {
        if field.accessibilityPlaceholderValue() != placeholder {
            field.setAccessibilityPlaceholderValue(placeholder)
        }
        if let queryEditor = field.currentEditor() as? QueryFieldEditor {
            queryEditor.syncReadOnlyAppearance()
        }
        // Don't touch the text while an input method is composing in it.
        if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
        let shown = QueryText.display(controller.state.query)
        if field.stringValue != shown {
            field.stringValue = shown
            if let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let controller: LauncherController
        init(controller: LauncherController) { self.controller = controller }

        func controlTextDidChange(_ obj: Notification) {
            // The editor's string includes marked (still composing) text, so
            // results follow every jamo.
            guard let editor = obj.userInfo?["NSFieldEditor"] as? NSTextView else { return }
            if let queryEditor = editor as? QueryFieldEditor, !editor.hasMarkedText() {
                queryEditor.showLineBreaksAsSymbols()
            }
            controller.textChanged(QueryText.value(editor.string))
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            controller.command(selector, text: QueryText.value(textView.string), composing: textView.hasMarkedText())
        }
    }
}
