import AppKit

/// The Link-Fu Dojo: the whole configuration, in one place, to read and to
/// edit.
///
/// The settings panel has two one-line boxes for this — one that replaces
/// everything and one that merges — and neither can show you what you have.
/// For a while the merge box tried: it was filled with every setting no
/// control owned, which put a screenful of names into a field a few words
/// wide. This is that job done properly. Link Fu next door says what each
/// name means; this is where the practice happens.
///
/// One setting per line rather than one long query string. It is the same
/// thing — the lines are joined with "&" on the way in and split on the way
/// out — but a hundred settings on a hundred lines can be read, scrolled and
/// edited, and a query string cannot.
final class LinkDojoWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {

    let window: NSWindow
    private static var current: LinkDojoWindow?
    private let settings = Settings.shared

    private static let phosphor = NSColor(srgbRed: 0.30, green: 1.0, blue: 0.42, alpha: 1)
    private static let dim = NSColor(srgbRed: 0.55, green: 0.85, blue: 0.62, alpha: 1)
    private static let warning = NSColor(srgbRed: 1.0, green: 0.72, blue: 0.35, alpha: 1)

    private var textView: NSTextView!
    private var status: NSTextField!
    private var applyButton: NSButton!

    /// True once the text has been typed in and no longer matches the saved
    /// settings. Settings changed from another window are not allowed to
    /// overwrite work in progress — see `settingsChanged`.
    private var edited = false

    @discardableResult
    static func show() -> LinkDojoWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let dojo = LinkDojoWindow()
        current = dojo
        dojo.window.makeKeyAndOrderFront(nil)
        return dojo
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = "The Link-Fu Dojo"
        window.minSize = NSSize(width: 460, height: 320)
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()

        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func windowWillClose(_ notification: Notification) {
        if LinkDojoWindow.current === self { LinkDojoWindow.current = nil }
    }

    // MARK: - Building

    private static let barHeight: CGFloat = 84

    private func build() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 560))
        window.contentView = content

        let scroll = NSScrollView(frame: NSRect(x: 0, y: LinkDojoWindow.barHeight,
                                                width: 620,
                                                height: 560 - LinkDojoWindow.barHeight))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .black
        scroll.borderType = .noBorder

        textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 620, height: 10))
        textView.identifier = .init("dojoText")
        textView.isEditable = true
        textView.isRichText = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = LinkDojoWindow.phosphor
        textView.insertionPointColor = LinkDojoWindow.phosphor
        textView.drawsBackground = true
        textView.backgroundColor = .black
        textView.textContainerInset = NSSize(width: 16, height: 14)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        // Off, all four: this is a query string, and a machine reads it. A
        // capitalised name is a name that does not exist, and a curly quote in
        // a message is a character the atlas has never heard of.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        // Its own typing has its own history: ⌘Z in here means the line you
        // just wrote, and only means the settings when nothing is being typed.
        textView.allowsUndo = true
        textView.delegate = self

        scroll.documentView = textView
        content.addSubview(scroll)

        status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 16, y: 52, width: 588, height: 20)
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.autoresizingMask = [.width, .minYMargin]
        status.identifier = .init("dojoStatus")
        status.lineBreakMode = .byTruncatingTail
        content.addSubview(status)

        func button(_ title: String, _ identifier: String, _ selector: Selector,
                    x: CGFloat, width: CGFloat, tip: String) -> NSButton {
            let b = NSButton(title: title, target: self, action: selector)
            b.frame = NSRect(x: x, y: 14, width: width, height: 30)
            b.bezelStyle = .rounded
            b.identifier = .init(identifier)
            b.toolTip = tip
            b.autoresizingMask = [.minYMargin]
            content.addSubview(b)
            return b
        }

        applyButton = button("Apply", "dojoApply", #selector(apply(_:)), x: 16, width: 90,
                             tip: "Make these the settings. Anything not written here is "
                                + "cleared, exactly as pasting a link does.")
        applyButton.keyEquivalent = "\r"
        _ = button("Revert", "dojoRevert", #selector(revert(_:)), x: 112, width: 90,
                   tip: "Throw away what is typed here and show the settings as they are")
        _ = button("Copy", "dojoCopy", #selector(copyAll(_:)), x: 208, width: 90,
                   tip: "Copy the whole configuration as one line, ready to paste "
                      + "into another copy of this build")
        _ = button("Teachings", "dojoTeachings", #selector(teachings(_:)), x: 304, width: 110,
                   tip: "Link Fu: every setting, what it does, and what it takes")
    }

    // MARK: - Reading and writing

    /// The settings as lines, sorted by name — the same order the query string
    /// is saved in, so the file and this window read alike.
    private func linesFromSettings() -> String {
        settings.parameters
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(Settings.escaped($0.value))" }
            .joined(separator: "\n")
    }

    /// Lines back into a query string.
    ///
    /// Newlines become "&", which means a query string pasted in whole works
    /// exactly as well as a line at a time. A line with nothing on it, or one
    /// starting with "#", is skipped — the second so a note can be kept beside
    /// a setting while it is being practised on.
    private func parametersFromText() -> [String: String] {
        let joined = textView.string
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .joined(separator: "&")
        return ConfigParams.parameters(from: joined)
    }

    func reload() {
        textView.string = linesFromSettings()
        edited = false
        report()
    }

    @objc private func settingsChanged() {
        // Something else moved a slider. Follow it, unless there is unapplied
        // work here — losing what someone has typed to show them a setting
        // they changed in another window is the worse of the two surprises.
        guard !edited else {
            status.stringValue = "The settings changed elsewhere. Revert to see them."
            status.textColor = LinkDojoWindow.warning
            return
        }
        reload()
    }

    func textDidChange(_ notification: Notification) {
        edited = true
        report()
    }

    /// What the text says, said back — counted, and with anything the parser
    /// would not take named out loud before Apply is pressed rather than after.
    private func report() {
        let params = parametersFromText()
        let result = ConfigParams.build(params)
        var parts = ["\(params.count) setting" + (params.count == 1 ? "" : "s")]
        if !result.unknown.isEmpty {
            parts.append("not a name: " + result.unknown.sorted().joined(separator: ", "))
        }
        if !result.unparsed.isEmpty {
            parts.append("not a value: " + result.unparsed.sorted().joined(separator: ", "))
        }
        if edited { parts.append("not applied yet") }
        status.stringValue = parts.joined(separator: "  ·  ")
        status.textColor = result.unknown.isEmpty && result.unparsed.isEmpty
            ? .secondaryLabelColor : LinkDojoWindow.warning
    }

    // MARK: - Actions

    @objc private func apply(_ sender: Any) {
        settings.parameters = parametersFromText()
        edited = false
        // Back through the settings rather than leaving the text as typed:
        // upgraded names, dropped retirements and the sorted order are all
        // things the practitioner should see happen.
        reload()
    }

    @objc private func revert(_ sender: Any) {
        reload()
    }

    @objc private func copyAll(_ sender: Any) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Settings.encode(parametersFromText()), forType: .string)
    }

    @objc private func teachings(_ sender: Any) {
        LinkFuWindow.show()
    }
}
