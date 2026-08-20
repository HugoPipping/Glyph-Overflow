import AppKit

/// The link-fu reference: every setting, what it does, and what it takes.
///
/// Local, not a web link — the whole point of this build is that it works
/// offline, and it can describe what *this* version does rather than what the
/// web original does.
final class LinkFuWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: LinkFuWindow?

    private static let phosphor = NSColor(srgbRed: 0.30, green: 1.0, blue: 0.42, alpha: 1)
    private static let dim = NSColor(srgbRed: 0.55, green: 0.85, blue: 0.62, alpha: 1)

    /// Shows the reference, reusing the existing window if it is already up.
    @discardableResult
    static func show() -> LinkFuWindow {
        if let existing = current {
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let reference = LinkFuWindow()
        current = reference
        reference.window.makeKeyAndOrderFront(nil)
        return reference
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 720),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = "Link Fu"
        window.minSize = NSSize(width: 480, height: 400)
        super.init()
        window.delegate = self
        build()
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if LinkFuWindow.current === self { LinkFuWindow.current = nil }
    }

    // MARK: - Content

    private func build() {
        let scroll = NSScrollView(frame: window.contentLayoutRect)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .black

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 10))
        textView.isEditable = false
        textView.isSelectable = true          // so a parameter can be copied out
        textView.drawsBackground = true
        textView.backgroundColor = .black
        textView.textContainerInset = NSSize(width: 22, height: 20)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(buildText())

        scroll.documentView = textView
        window.contentView = scroll
    }

    private func buildText() -> NSAttributedString {
        let out = NSMutableAttributedString()

        let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        let monoSmall = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        let body = NSFont.systemFont(ofSize: 12)
        let heading = NSFont.systemFont(ofSize: 15, weight: .semibold)

        /// A real link, which the text view will open: it is selectable, and
        /// that is all a link attribute needs to become clickable.
        func appendSourceLink() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = 12
            out.append(NSAttributedString(string: ParameterReference.sourceURL + "\n",
                                          attributes: [
                .font: mono,
                .foregroundColor: LinkFuWindow.phosphor,
                .link: URL(string: ParameterReference.sourceURL) as Any,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .paragraphStyle: paragraph,
            ]))
        }

        func append(_ text: String, _ font: NSFont, _ colour: NSColor,
                    spacingAfter: CGFloat = 0, indent: CGFloat = 0) {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = spacingAfter
            paragraph.firstLineHeadIndent = indent
            paragraph.headIndent = indent
            paragraph.lineSpacing = 1.5
            out.append(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: colour, .paragraphStyle: paragraph,
            ]))
        }

        func rule() {
            append("\n" + String(repeating: "─", count: 46) + "\n\n", monoSmall,
                   LinkFuWindow.dim.withAlphaComponent(0.5), spacingAfter: 8)
        }

        append("Link Fu\n", NSFont.systemFont(ofSize: 22, weight: .bold),
               LinkFuWindow.phosphor, spacingAfter: 4)
        append(ParameterReference.intro + "\n\n", body, LinkFuWindow.dim, spacingAfter: 10)

        // A rule, and then whose work this is — before the teaching rather
        // than after it. It used to sit at the very bottom, where a reader who
        // came for one parameter would never reach it.
        rule()
        append(ParameterReference.credit + "\n", body, .white, spacingAfter: 10)
        appendSourceLink()
        rule()

        append(ParameterReference.howItWorks + "\n\n", body, LinkFuWindow.dim,
               spacingAfter: 10)

        for section in ParameterReference.sections {
            append("\n" + section.title.uppercased() + "\n", heading,
                   LinkFuWindow.phosphor, spacingAfter: 2)
            append(section.blurb + "\n\n", body,
                   NSColor.secondaryLabelColor.blended(withFraction: 0.5, of: .white) ?? .gray,
                   spacingAfter: 8)

            for entry in section.entries {
                append(entry.name, mono, LinkFuWindow.phosphor)
                if !entry.aliases.isEmpty {
                    append("   also: " + entry.aliases.joined(separator: ", "),
                           monoSmall, LinkFuWindow.dim.withAlphaComponent(0.7))
                }
                append("\n", body, .white)

                append(entry.summary + "\n", body, .white, indent: 18)
                append("takes: " + entry.values + "\n", monoSmall,
                       LinkFuWindow.dim, indent: 18)
                if !entry.defaultValue.isEmpty {
                    append("default: " + entry.defaultValue + "\n", monoSmall,
                           LinkFuWindow.dim.withAlphaComponent(0.75), indent: 18)
                }
                if !entry.note.isEmpty {
                    append("differs here: " + entry.note + "\n", monoSmall,
                           NSColor(srgbRed: 1.0, green: 0.82, blue: 0.35, alpha: 1), indent: 18)
                }
                if !entry.example.isEmpty {
                    // In the phosphor colour and in the same face the names are
                    // set in, because it is a thing to copy rather than a thing
                    // to read. The text view is selectable for exactly this.
                    append("try: ", monoSmall, LinkFuWindow.dim, indent: 18)
                    append(entry.example + "\n", mono, LinkFuWindow.phosphor)
                }
                append("\n", body, .white, spacingAfter: 6)
            }
        }

        // The foot of the document, which is where the credit says the
        // condition will be, so it had better be there.
        rule()
        append(ParameterReference.licenceNotice + "\n", monoSmall,
               LinkFuWindow.dim.withAlphaComponent(0.75), spacingAfter: 8)

        return out
    }
}
