import AppKit

/// Phrases woven into the rain, in a window of its own.
///
/// See `ClockWindow` for why the two are no longer one window: they keep their
/// own typeface, legibility, fade and colour, because the clock and the phrases
/// are usually doing different jobs at the same time.
final class MessagesWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {

    let window: NSWindow
    private static var current: MessagesWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var messagesView: NSTextView!
    private var showCheck: NSButton!
    private var introCheck: NSButton!
    private var stylePopup: NSPopUpButton!
    private var corridorNote: NSTextField!
    private var orientationPopup: NSPopUpButton!
    private var orderPopup: NSPopUpButton!
    private var placementPopup: NSPopUpButton!
    private var revealPopup: NSPopUpButton!
    private var sizeSlider: ValueSlider!
    private var everyField: NSTextField!
    private var holdField: NSTextField!
    private var corruptSlider: ValueSlider!
    private var writeDelaySlider: ValueSlider!
    private var exitPopup: NSPopUpButton!

    private var legibilitySlider: ValueSlider!
    private var fadeSlider: ValueSlider!
    private var letterSizeSlider: ValueSlider!
    private var fontPopup: NSPopUpButton!
    private var boldCheck: NSButton!
    private var colorPopup: NSPopUpButton!
    private var warningLabel: NSTextField!

    static let styles = ["shape", "glyphs"]
    static let placements = ["random", "centre"]
    static let orientations = ["horizontal", "vertical"]
    static let orders = ["sequential", "random"]
    static let reveals = ["cursor", "fade"]
    static let exits = ["either", "fade", "wiped"]
    static let colours = ["palette", "cursor"]

    @discardableResult
    static func show() -> MessagesWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = MessagesWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 832),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Messages"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()

        // Follows a change it did not make: another window, a pasted link, or
        // ⌘Z. `reload` only ever reads the settings, so being called again is
        // never more than a redraw.
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func settingsChanged() { reload() }

    func windowWillClose(_ notification: Notification) {
        if MessagesWindow.current === self { MessagesWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 560, height: 832, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        form.heading("Messages in the rain")
        showCheck = form.check("Show messages", "showMessagesCheck")
        showCheck.toolTip = "Leaves the list alone. Clearing the list used to be the only "
            + "way to switch messages off, which threw the messages away."
        introCheck = form.check("The intro writes the first one",
                                "introWritesMessageCheck", width: 260)
        introCheck.toolTip = "Everything written into the rain waits for the opening "
            + "sweep to finish passing — a message fading up through a wall of falling "
            + "code is the one moment that should be about the rain arriving. This is "
            + "the exception. The intro sends a few drops down ahead of the rest, and "
            + "with this on the first of them writes the first message onto an "
            + "otherwise empty screen. It is written downward in that drop's own "
            + "column, whatever the direction and placement below say: a phrase across "
            + "needs a drop in every column it covers, and during the sweep those "
            + "columns are not falling yet. Only the first message; the clock waits "
            + "regardless. Nothing to do with anything when the intro is switched off "
            + "on the main page."

        form.label("Messages")
        let scroll = NSScrollView(frame: NSRect(x: form.controlX, y: form.y - 66,
                                                width: form.controlWidth, height: 86))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        messagesView = NSTextView(frame: NSRect(x: 0, y: 0, width: form.controlWidth, height: 86))
        messagesView.isRichText = false
        messagesView.font = .systemFont(ofSize: 12)
        messagesView.delegate = self
        messagesView.isAutomaticQuoteSubstitutionEnabled = false
        scroll.documentView = messagesView
        form.content.addSubview(scroll)
        form.gap(104)
        form.note("One per line.")

        stylePopup = form.popup("Style", MessagesWindow.styles, "messageStylePopup")
        corridorNote = form.note("")
        corridorNote.toolTip = "In 3D the style and direction are fixed: a phrase is written down one column, because a column's distance is fixed by which column it is. Anything spanning columns \u{2014} a horizontal line, or a shape \u{2014} lands at a different distance per letter."
        orientationPopup = form.popup("Direction", MessagesWindow.orientations,
                                      "messageOrientationPopup")
        orientationPopup.toolTip = "Vertical phrases are one drop's work: the phrase waits "
            + "for a drop to reach its first cell and is written in order as that drop "
            + "falls through it. Horizontal ones are as many drops as they have "
            + "characters, each waiting for its own column, so they fill in raggedly."
        orderPopup = form.popup("Order", MessagesWindow.orders, "messageOrderPopup")
        orderPopup.toolTip = "sequential takes the next line of the list each time. "
            + "random picks one."
        placementPopup = form.popup("Placement", MessagesWindow.placements, "messagePlacementPopup")
        revealPopup = form.popup("Arrives by", MessagesWindow.reveals, "messageRevealPopup")
        revealPopup.toolTip = "cursor waits for one of the rain's own drops and lets it "
            + "write the phrase as it falls past — so a phrase appears when the rain gets "
            + "to it, not on a schedule. fade brings the whole message up at once, which is "
            + "easier to read and exactly timed. Glyphs style only."
        sizeSlider = form.slider("Phrase size", "messageSize", min: 0.05, max: 0.8)
        sizeSlider.toolTip = "Cap height as a share of the grid's height. Shape style "
            + "only — in glyphs style a phrase is one character per cell and takes its "
            + "size from the column count."
        everyField = form.numberField("One every (s)", "messageEveryField")
        everyField.toolTip = "The gap: counted from the end of the last phrase's stay, not "
            + "from it leaving. With cursor reveal the next phrase then waits for the "
            + "rain, so this is a floor rather than an interval."
        holdField = form.numberField("Stay for (s)", "messageHoldField")
        holdField.toolTip = "How long a phrase stays before it starts coming apart. "
            + "Vertical phrases start counting when the writing starts; horizontal ones "
            + "when the last character lands, since they fill in a column at a time."

        writeDelaySlider = form.slider("Written behind by", "messageWriteDelay",
                                       min: 0, max: 8, decimals: 0)
        writeDelaySlider.toolTip = "How far past a letter the drop has to be before that "
            + "letter appears, counted in cells. 0 lights it the instant the drop moves "
            + "on, which reads as the drop carrying the message down with it. Further "
            + "back and the cell goes on cycling as ordinary code for a moment first, so "
            + "the message is left behind by the rain instead."

        corruptSlider = form.slider("Corrupt over (s)", "messageCorrupt", min: 0, max: 8)
        corruptSlider.toolTip = "After the stay, each character stops being a character "
            + "and goes back to cycling matrix glyphs, at its own moment inside this "
            + "window. The phrase keeps its brightness while it turns back into code."
        exitPopup = form.popup("Then leaves by", MessagesWindow.exits, "messageExitPopup")
        exitPopup.toolTip = "fade empties the phrase from the top. wiped waits for a drop "
            + "to fall through it. either is whichever happens first. The fade takes the "
            + "rain's own trail time, so there is nothing to set."

        form.gap()
        form.heading("How they look")
        form.note("Phrases keep their own typeface, legibility and colour, "
                  + "separate from the clock's.")

        legibilitySlider = form.slider("Legibility", "messageLegibility", min: 0, max: 1)
        legibilitySlider.toolTip = "At the left, phrases only show where rain happens to "
            + "be falling through them. At the right they are lit whether or not anything "
            + "is there."
        fadeSlider = form.slider("Fade (s)", "messageFade", min: 0.05, max: 8)
        fadeSlider.toolTip = "Shape style only. In glyphs style a phrase lights the "
            + "instant the drop leaves the cell and fades over the rain's own trail, "
            + "neither of which has a setting."
        fontPopup = form.popup("Typeface",
                               [ClockWindow.defaultFontItem] + FontOutlines.installedFamilies(),
                               "messageFontPopup")
        letterSizeSlider = form.slider("Glyph size", "messageLetterSize",
                                       min: 0.4, max: 1.6)
        letterSizeSlider.toolTip = "How large the letters are drawn, against the film's own code. 1 puts capitals at the height of a code glyph, which is what makes written text sit in the rain rather than beside it. Latin letters carry more detail per glyph than the code does, so matching it exactly can read as shouting. Glyphs style only, and a change rebuilds the alphabet."
        boldCheck = form.check("Bold", "messageBoldCheck")
        boldCheck.toolTip = "Uses the family's own bold face. Very heavy faces can close "
            + "up the holes in a, e and g at the atlas's cell size."
        colorPopup = form.popup("Colour", MessagesWindow.colours, "messageColorPopup")

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = NSColor.systemOrange
        warningLabel.frame = NSRect(x: form.labelX, y: 20, width: 520, height: 32)
        warningLabel.maximumNumberOfLines = 2
        form.content.addSubview(warningLabel)
    }

    func reload() {
        let config = settings.effectiveConfig
        showCheck.state = config.showMessages ? .on : .off
        if messagesView.string != config.messages { messagesView.string = config.messages }
        stylePopup.selectItem(withTitle:
            MessagesWindow.styles.contains(config.messageStyle) ? config.messageStyle : "glyphs")
        orientationPopup.selectItem(withTitle:
            MessagesWindow.orientations.contains(config.messageOrientation)
                ? config.messageOrientation : "horizontal")
        orderPopup.selectItem(withTitle:
            MessagesWindow.orders.contains(config.messageOrder) ? config.messageOrder : "sequential")
        placementPopup.selectItem(withTitle:
            MessagesWindow.placements.contains(config.messagePlacement)
                ? config.messagePlacement : "random")
        revealPopup.selectItem(withTitle:
            MessagesWindow.reveals.contains(config.messageReveal) ? config.messageReveal : "cursor")
        sizeSlider.value = config.messageSize
        everyField.stringValue = ClockWindow.format(config.messageEvery)
        holdField.stringValue = ClockWindow.format(config.messageHold)
        writeDelaySlider.value = config.messageWriteDelay
        corruptSlider.value = config.messageCorrupt
        exitPopup.selectItem(withTitle:
            MessagesWindow.exits.contains(config.messageExit) ? config.messageExit : "either")

        legibilitySlider.value = config.messageLegibility
        fadeSlider.value = config.messageFade
        fontPopup.selectItem(withTitle: config.messageFont.isEmpty
                             ? ClockWindow.defaultFontItem : config.messageFont)
        if fontPopup.indexOfSelectedItem < 0 { fontPopup.selectItem(at: 0) }
        letterSizeSlider.value = config.messageLetterSize
        boldCheck.state = config.messageBold ? .on : .off
        colorPopup.selectItem(withTitle:
            MessagesWindow.colours.contains(config.messageColorSource)
                ? config.messageColorSource : "palette")

        let on = config.showMessages
        introCheck.state = config.introWritesMessage ? .on : .off
        // Nothing to write over when there is no intro to write over.
        form.inUse(introCheck, on && !config.skipIntro)
        let rainWritten = config.messageStyle == "glyphs" && config.messageReveal == "cursor"
        form.inUse([stylePopup, orderPopup, placementPopup,
                    everyField, holdField, fontPopup, colorPopup], on)
        // A shape is drawn as a shape: there is no writing to run downward, so
        // there is no direction to choose.
        // Volumetric folds both to one answer; these read the effective config,
        // so they already show what will happen rather than what was asked for.
        let inCorridor = config.volumetric
        corridorNote.stringValue = inCorridor && on
            ? "3D: written down one column, in glyphs — see the tooltip." : ""
        form.inUse(stylePopup, on && !inCorridor)
        form.inUse(orientationPopup, on && config.messageStyle == "glyphs" && !inCorridor)
        form.inUse(boldCheck, on)
        form.inUse(revealPopup, on && config.messageStyle == "glyphs")
        sizeSlider.isInUse = on && config.messageStyle == "shape"
        // The fade only exists in shape style; glyph-space phrases take the
        // rain's own trail.
        fadeSlider.isInUse = on && config.messageStyle == "shape"
        // Glyphs style only: a shape is picked out of the grid and has a
        // size of its own already.
        letterSizeSlider.isInUse = on && config.messageStyle == "glyphs"
        legibilitySlider.isInUse = on
        corruptSlider.isInUse = on && rainWritten
        form.inUse(exitPopup, on && rainWritten)

        if on, !GridTextDirector.messageList(config.messages).isEmpty,
           config.messageStyle == "shape",
           config.numColumns < ClockWindow.columnsNeededForShape {
            warningLabel.stringValue = "Only \(config.numColumns) columns: shape style needs "
                + "about \(ClockWindow.columnsNeededForShape) to make a readable letter. "
                + "Raise Columns in the settings panel, or use glyphs style."
        } else {
            warningLabel.stringValue = ""
        }
    }

    func textDidChange(_ notification: Notification) {
        settings.set("messages", messagesView.string.isEmpty ? nil : messagesView.string)
        reload()
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case showCheck:
            settings.set("showMessages", showCheck.state == .on ? nil : "false")
        case introCheck:
            settings.set("introWritesMessage",
                         introCheck.state == .on ? "true" : nil)
        case stylePopup:
            settings.set("messageStyle", pick(stylePopup, default: "glyphs"))
        case orientationPopup:
            settings.set("messageOrientation", pick(orientationPopup, default: "horizontal"))
        case orderPopup:
            settings.set("messageOrder", pick(orderPopup, default: "sequential"))
        case placementPopup:
            settings.set("messagePlacement", pick(placementPopup, default: "random"))
        case revealPopup:
            settings.set("messageReveal", pick(revealPopup, default: "cursor"))
        case everyField:
            settings.set("messageEvery", number(everyField, default: 12))
        case holdField:
            settings.set("messageHold", number(holdField, default: 5))
        case exitPopup:
            settings.set("messageExit", pick(exitPopup, default: "either"))
        case fontPopup:
            let title = fontPopup.titleOfSelectedItem ?? ""
            settings.set("messageFont", fontPopup.indexOfSelectedItem == 0 ? nil : title)
        case boldCheck:
            settings.set("messageBold", boldCheck.state == .on ? "true" : nil)
        case colorPopup:
            settings.set("messageColor", pick(colorPopup, default: "palette"))
        default:
            break
        }
        reload()
    }

    private func pick(_ popup: NSPopUpButton, default fallback: String) -> String? {
        let title = popup.titleOfSelectedItem ?? fallback
        return title == fallback ? nil : title
    }

    private func number(_ field: NSTextField, default fallback: Double) -> String? {
        guard let parsed = ConfigParams.jsParseFloat(field.stringValue) else { return nil }
        return parsed == fallback ? nil : ClockWindow.format(parsed)
    }
}
