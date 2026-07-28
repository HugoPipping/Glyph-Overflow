import AppKit

/// A window that handles the standard editing shortcuts itself.
///
/// ⌘V and friends are not built into text fields — AppKit routes them through
/// the application's **Edit menu**. A screensaver's configure sheet is hosted
/// by System Settings and never gets one, so pasting into a text field there
/// silently does nothing. That is exactly what happened with the "paste a
/// matrix link" box, where pasting is the entire point.
///
/// Overriding `performKeyEquivalent` sends the standard editing selectors down
/// the responder chain, which lands them on whichever field editor is active.
final class EditableSheetWindow: NSWindow {

    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Plain ⌘ only; leave ⌥⌘, ⌃⌘ and so on to the usual handling.
        guard modifiers == .command,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }

        let action: Selector?
        switch key {
        case "x": action = #selector(NSText.cut(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        case "z": action = Selector(("undo:"))
        default: action = nil
        }

        guard let action else { return super.performKeyEquivalent(with: event) }

        // Route from *this window's* first responder rather than via
        // NSApp.sendAction, which targets the key window. A sheet is not
        // always the key window, and inside the screensaver host it may never
        // be — so going through the application would drop the shortcut.
        if let responder = firstResponder, responder.tryToPerform(action, with: self) {
            return true
        }
        // The field editor is a child of the text field; try it directly.
        if let field = firstResponder as? NSText,
           let delegate = field.delegate as? NSResponder,
           delegate.tryToPerform(action, with: self) {
            return true
        }
        if NSApp.sendAction(action, to: nil, from: self) { return true }

        return super.performKeyEquivalent(with: event)
    }
}
