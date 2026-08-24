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

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask,
                  backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style,
                   backing: backingStoreType, defer: flag)

        // A window built in code — rather than loaded from a nib — releases
        // itself when it closes. Swift already holds a strong reference to it,
        // so that default is one release too many: closing the window frees it
        // while AppKit is still animating it away, and the process segfaults a
        // moment later inside the animation's teardown, nowhere near the code
        // that caused it. Closing the Link Fu window crashed exactly this way.
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Plain ⌘, or ⇧⌘ for the one shortcut that has a shifted half.
        // ⌥⌘, ⌃⌘ and the rest are left to the usual handling.
        let redo = modifiers == [.command, .shift]
        guard modifiers == .command || redo,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        guard !redo || key == "z" else { return super.performKeyEquivalent(with: event) }

        // ⌘Z means two different things depending on what you are doing, and
        // the standard rule is the one people already have in their hands:
        // while text is being edited it undoes the typing, and otherwise it
        // undoes the last thing you did to the settings. Asked of the field
        // editor only when the field editor actually has something to undo —
        // a text view answers `undo:` whether or not it does, which would
        // swallow the shortcut for as long as a box happened to hold focus.
        if key == "z" {
            if let editor = firstResponder as? NSText, let manager = editor.undoManager,
               redo ? manager.canRedo : manager.canUndo {
                redo ? manager.redo() : manager.undo()
                return true
            }
            _ = redo ? Settings.shared.redo() : Settings.shared.undo()
            return true
        }

        let action: Selector?
        switch key {
        case "x": action = #selector(NSText.cut(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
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
