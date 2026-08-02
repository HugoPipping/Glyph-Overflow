import AppKit

/// Everything about words and the clock, in a window of its own.
///
/// A separate window rather than more rows in the settings panel: there are
/// nearly twenty controls here, the panel is already full, and these belong
/// together — you come here to set up what the rain says, not to adjust how it
/// falls.
final class TextOptionsWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: TextOptionsWindow?

    private let settings = Settings.shared

    private var clockCheck: NSButton!
    private var clockStylePopup: NSPopUpButton!
    private var clock24Check: NSButton!
    private var clockSecondsCheck: NSButton!
    private var clockDateCheck: NSButton!
    private var clockPositionPopup: NSPopUpButton!
    private var clockSizeSlider: NSSlider!
    private var clockEveryField: NSTextField!
    private var clockHoldField: NSTextField!

    private var wordsView: NSTextView!
    private var showWordsCheck: NSButton!
    private var wordStylePopup: NSPopUpButton!
    private var wordOrientationPopup: NSPopUpButton!
    private var wordOrderPopup: NSPopUpButton!
    private var wordPlacementPopup: NSPopUpButton!
    private var wordSizeSlider: NSSlider!
    private var wordRevealPopup: NSPopUpButton!
    private var wordEveryField: NSTextField!
    private var wordHoldField: NSTextField!
    private var wordExitPopup: NSPopUpButton!
    private var wordCorruptSlider: NSSlider!
    private var wordExitFadeSlider: NSSlider!

    private var legibilitySlider: NSSlider!
    private var fadeField: NSTextField!
    private var fontPopup: NSPopUpButton!
    private var boldCheck: NSButton!
    private var colorPopup: NSPopUpButton!
    private var warningLabel: NSTextField!

    /// The menu entry standing in for "whatever the default is".
    static let defaultFontItem = "(default — \(MatrixConfig.defaultTextFont))"

    private static let styles = ["shape", "letters"]
    private static let positions = ["centre", "top", "bottom", "random"]
    private static let placements = ["random", "centre"]
    private static let orientations = ["horizontal", "vertical"]
    private static let orders = ["sequential", "random"]
    private static let reveals = ["cursor", "fade"]
    private static let exits = ["either", "fade", "wiped"]
    private static let colours = ["palette", "cursor"]

    /// Below this many columns there are not enough cells to make a letter out
    /// of, and shape style turns to mush. Measured by eye, then checked in the
    /// render tests.
    static let columnsNeededForShape = 40

    @discardableResult
    static func show() -> TextOptionsWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = TextOptionsWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        window = EditableSheetWindow(
            // Tall enough for every row with room to spare underneath — the
            // panel test measures that, because the first version ran forty
            // points off the bottom edge.
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 996),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        window.title = "Words & Clock"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if TextOptionsWindow.current === self { TextOptionsWindow.current = nil }
    }

    // MARK: - Layout

    private func build() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 996))
        window.contentView = content

        var y: CGFloat = 996 - 40
        let labelX: CGFloat = 20
        let labelWidth: CGFloat = 150
        let controlX: CGFloat = 180
        let controlWidth: CGFloat = 340

        func heading(_ text: String) {
            let label = NSTextField(labelWithString: text)
            label.font = .boldSystemFont(ofSize: 13)
            label.frame = NSRect(x: labelX, y: y, width: 400, height: 20)
            content.addSubview(label)
            y -= 28
        }

        func label(_ text: String) {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            field.frame = NSRect(x: labelX, y: y, width: labelWidth, height: 20)
            content.addSubview(field)
        }

        func popup(_ title: String, _ items: [String], _ identifier: String) -> NSPopUpButton {
            label(title)
            let p = NSPopUpButton(frame: NSRect(x: controlX, y: y - 3, width: 180, height: 26))
            p.addItems(withTitles: items)
            p.target = self
            p.action = #selector(changed(_:))
            p.identifier = .init(identifier)
            content.addSubview(p)
            y -= 32
            return p
        }

        func check(_ title: String, _ identifier: String, width: CGFloat = 180,
                   sameRow: Bool = false, offset: CGFloat = 0) -> NSButton {
            let button = NSButton(checkboxWithTitle: title, target: self,
                                  action: #selector(changed(_:)))
            button.identifier = .init(identifier)
            button.frame = NSRect(x: controlX + offset, y: y, width: width, height: 22)
            content.addSubview(button)
            if !sameRow { y -= 26 }
            return button
        }

        func slider(_ title: String, _ identifier: String,
                    min: Double, max: Double) -> NSSlider {
            label(title)
            let s = NSSlider(value: min, minValue: min, maxValue: max,
                             target: self, action: #selector(changed(_:)))
            s.frame = NSRect(x: controlX, y: y - 2, width: controlWidth - 60, height: 22)
            s.identifier = .init(identifier)
            content.addSubview(s)
            y -= 30
            return s
        }

        func numberField(_ title: String, _ identifier: String) -> NSTextField {
            label(title)
            let field = NSTextField(frame: NSRect(x: controlX, y: y - 3, width: 80, height: 24))
            field.identifier = .init(identifier)
            field.target = self
            field.action = #selector(changed(_:))
            content.addSubview(field)
            y -= 30
            return field
        }

        // MARK: Clock

        heading("A clock made of rain")

        clockCheck = check("Show the time", "clockCheck")
        clockStylePopup = popup("Style", TextOptionsWindow.styles, "clockStylePopup")
        clockStylePopup.toolTip = "shape draws the time large, picked out of the rain. "
            + "letters writes it at the rain's own scale, one character per cell."

        clock24Check = check("24-hour", "clock24Check", width: 100, sameRow: true)
        clockSecondsCheck = check("Seconds", "clockSecondsCheck", width: 100,
                                  sameRow: true, offset: 105)
        clockDateCheck = check("Date", "clockDateCheck", width: 100, offset: 210)

        clockPositionPopup = popup("Position", TextOptionsWindow.positions, "clockPositionPopup")
        clockSizeSlider = slider("Size", "clockSizeSlider", min: 0.05, max: 0.8)
        clockEveryField = numberField("Show every (s)", "clockEveryField")
        clockEveryField.toolTip = "0 keeps the clock on screen, which is usually what a "
            + "clock is for. Anything else makes it come and go."
        clockHoldField = numberField("Stay for (s)", "clockHoldField")

        y -= 8

        // MARK: Words

        heading("Words in the rain")

        showWordsCheck = check("Show the phrases", "showWordsCheck")

        label("Words")
        let scroll = NSScrollView(frame: NSRect(x: controlX, y: y - 66, width: controlWidth,
                                                height: 86))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        wordsView = NSTextView(frame: NSRect(x: 0, y: 0, width: controlWidth, height: 86))
        wordsView.isRichText = false
        wordsView.font = .systemFont(ofSize: 12)
        wordsView.delegate = self
        wordsView.isAutomaticQuoteSubstitutionEnabled = false
        scroll.documentView = wordsView
        content.addSubview(scroll)
        let wordsHint = NSTextField(labelWithString: "One per line. They take turns.")
        wordsHint.font = .systemFont(ofSize: 10)
        wordsHint.textColor = .tertiaryLabelColor
        wordsHint.frame = NSRect(x: controlX, y: y - 84, width: controlWidth, height: 14)
        content.addSubview(wordsHint)
        y -= 104

        wordStylePopup = popup("Style", TextOptionsWindow.styles, "wordStylePopup")
        wordOrientationPopup = popup("Direction", TextOptionsWindow.orientations,
                                     "wordOrientationPopup")
        wordOrderPopup = popup("Order", TextOptionsWindow.orders, "wordOrderPopup")
        wordOrderPopup.toolTip = "sequential takes the next line of the list each time. "
            + "random picks one."
        wordPlacementPopup = popup("Placement", TextOptionsWindow.placements,
                                   "wordPlacementPopup")
        wordRevealPopup = popup("Arrives by", TextOptionsWindow.reveals, "wordRevealPopup")
        wordRevealPopup.toolTip = "cursor waits for one of the rain's own drops and lets it "
            + "write the phrase as it falls past — so a phrase appears when the rain gets "
            + "to it, not on a schedule. fade brings the whole word up at once, which is "
            + "easier to read and exactly timed. Letters style only."
        wordSizeSlider = slider("Size", "wordSizeSlider", min: 0.05, max: 0.8)
        wordEveryField = numberField("One every (s)", "wordEveryField")
        wordEveryField.toolTip = "The gap: counted from the end of the last phrase's stay, "
            + "not from it leaving. With cursor reveal the next phrase then waits for the "
            + "rain, so this is a floor rather than an interval."
        wordHoldField = numberField("Stay for (s)", "wordHoldField")
        wordHoldField.toolTip = "How long a phrase stays before it starts coming apart. "
            + "Vertical phrases start counting when the writing starts; horizontal ones "
            + "when the last character lands, since they fill in a column at a time."

        wordCorruptSlider = slider("Corrupt over (s)", "wordCorruptSlider", min: 0, max: 8)
        wordCorruptSlider.toolTip = "After the hold, each character stops being a character "
            + "and goes back to cycling matrix glyphs, at its own moment inside this "
            + "window. The phrase keeps its brightness while it turns back into code."
        wordExitPopup = popup("Then leaves by", TextOptionsWindow.exits, "wordExitPopup")
        wordExitPopup.toolTip = "fade empties the phrase from the top. wiped waits for a "
            + "drop to fall through it. either is whichever happens first."
        wordExitFadeSlider = slider("Fade out (s)", "wordExitFadeSlider", min: 0.05, max: 8)

        y -= 8

        // MARK: Both

        heading("Both")

        legibilitySlider = slider("Legibility", "legibilitySlider", min: 0, max: 1)
        legibilitySlider.toolTip = "At the left, text only shows where rain happens to be "
            + "falling through it. At the right it is lit whether or not anything is there."
        fadeField = numberField("Fade (s)", "fadeField")
        fontPopup = popup("Typeface", [TextOptionsWindow.defaultFontItem]
                            + FontOutlines.installedFamilies(),
                          "textFontPopup")
        boldCheck = check("Bold", "textBoldCheck")
        boldCheck.toolTip = "Uses the family's own bold face. A family without one is left "
            + "as it is. Very heavy faces can close up the holes in a, e and g at the "
            + "atlas's cell size."
        colorPopup = popup("Colour", TextOptionsWindow.colours, "textColorPopup")
        colorPopup.toolTip = "palette takes the rain's own colours; cursor uses the cursor "
            + "colour, usually white, which makes the text stand out."

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = NSColor.systemOrange
        warningLabel.frame = NSRect(x: labelX, y: 20, width: 520, height: 32)
        warningLabel.maximumNumberOfLines = 2
        content.addSubview(warningLabel)
    }

    // MARK: - Sync

    func reload() {
        let config = settings.effectiveConfig

        clockCheck.state = config.clock ? .on : .off
        clockStylePopup.selectItem(withTitle:
            TextOptionsWindow.styles.contains(config.clockStyle) ? config.clockStyle : "shape")
        clock24Check.state = config.clock24 ? .on : .off
        clockSecondsCheck.state = config.clockSeconds ? .on : .off
        clockDateCheck.state = config.clockDate ? .on : .off
        clockPositionPopup.selectItem(withTitle:
            TextOptionsWindow.positions.contains(config.clockPosition)
                ? config.clockPosition : "centre")
        clockSizeSlider.doubleValue = config.clockSize
        clockEveryField.stringValue = format(config.clockEvery)
        clockHoldField.stringValue = format(config.clockHold)

        showWordsCheck.state = config.showWords ? .on : .off
        if wordsView.string != config.words { wordsView.string = config.words }
        wordStylePopup.selectItem(withTitle:
            TextOptionsWindow.styles.contains(config.wordStyle) ? config.wordStyle : "letters")
        wordOrientationPopup.selectItem(withTitle:
            TextOptionsWindow.orientations.contains(config.wordOrientation)
                ? config.wordOrientation : "horizontal")
        wordOrderPopup.selectItem(withTitle:
            TextOptionsWindow.orders.contains(config.wordOrder)
                ? config.wordOrder : "sequential")
        wordOrderPopup.isEnabled = config.showWords
        wordPlacementPopup.selectItem(withTitle:
            TextOptionsWindow.placements.contains(config.wordPlacement)
                ? config.wordPlacement : "random")
        wordRevealPopup.selectItem(withTitle:
        TextOptionsWindow.reveals.contains(config.wordReveal) ? config.wordReveal : "cursor")
        wordRevealPopup.isEnabled = config.showWords && config.wordStyle == "letters"
        let phraseControls: [NSControl] = [wordStylePopup, wordOrientationPopup,
                                           wordPlacementPopup, wordSizeSlider,
                                           wordEveryField, wordHoldField]
        for control in phraseControls { control.isEnabled = config.showWords }
    wordSizeSlider.doubleValue = config.wordSize
        wordEveryField.stringValue = format(config.wordEvery)
        wordHoldField.stringValue = format(config.wordHold)
        wordCorruptSlider.doubleValue = config.wordCorrupt
        wordExitPopup.selectItem(withTitle:
            TextOptionsWindow.exits.contains(config.wordExit) ? config.wordExit : "either")
        wordExitFadeSlider.doubleValue = config.wordExitFade
        // The exit only exists for rain-written phrases; a faded word just fades.
        let rainWritten = config.wordStyle == "letters" && config.wordReveal == "cursor"
        let exitControls: [NSControl] = [wordCorruptSlider, wordExitPopup, wordExitFadeSlider]
        for control in exitControls { control.isEnabled = config.showWords && rainWritten }
        wordExitFadeSlider.isEnabled = config.showWords && rainWritten
            && config.wordExit != "wiped"

        legibilitySlider.doubleValue = config.textLegibility
        fadeField.stringValue = format(config.textFade)
        fontPopup.selectItem(withTitle: config.textFont.isEmpty
                             ? TextOptionsWindow.defaultFontItem : config.textFont)
        if fontPopup.selectedItem == nil { fontPopup.selectItem(at: 0) }
        boldCheck.state = config.textBold ? .on : .off
        colorPopup.selectItem(withTitle:
            TextOptionsWindow.colours.contains(config.textColorSource)
                ? config.textColorSource : "palette")

        // The one setting that can quietly not work: shape style needs cells
        // to make a letter out of, and there is no way to tell from the
        // control itself that the grid is too coarse.
        let usingShape = (config.clock && config.clockStyle == "shape")
            || (config.showWords && !GridTextDirector.wordList(config.words).isEmpty
                && config.wordStyle == "shape")
        if usingShape && config.numColumns < TextOptionsWindow.columnsNeededForShape {
            warningLabel.stringValue = "Only \(config.numColumns) columns: shape style needs "
                + "about \(TextOptionsWindow.columnsNeededForShape) to make a readable letter. "
                + "Raise Columns in the settings panel, or use letters style."
        } else {
            warningLabel.stringValue = ""
        }
    }

    private func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    // MARK: - Actions

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case clockCheck:
            settings.set("clock", clockCheck.state == .on ? "true" : nil)
        case clockStylePopup:
            settings.set("clockStyle", value(clockStylePopup, default: "shape"))
        case clock24Check:
            settings.set("clock24", clock24Check.state == .on ? nil : "false")
        case clockSecondsCheck:
            settings.set("clockSeconds", clockSecondsCheck.state == .on ? "true" : nil)
        case clockDateCheck:
            settings.set("clockDate", clockDateCheck.state == .on ? "true" : nil)
        case clockPositionPopup:
            settings.set("clockPosition", value(clockPositionPopup, default: "centre"))
        case clockSizeSlider:
            settings.set("clockSize", String(format: "%.2f", clockSizeSlider.doubleValue))
        case clockEveryField:
            settings.set("clockEvery", number(clockEveryField, default: 0))
        case clockHoldField:
            settings.set("clockHold", number(clockHoldField, default: 10))

        case showWordsCheck:
            settings.set("showWords", showWordsCheck.state == .on ? nil : "false")
        case wordStylePopup:
            settings.set("wordStyle", value(wordStylePopup, default: "letters"))
        case wordOrientationPopup:
            settings.set("wordOrientation", value(wordOrientationPopup, default: "horizontal"))
        case wordRevealPopup:
            settings.set("wordReveal", value(wordRevealPopup, default: "cursor"))
        case wordOrderPopup:
            settings.set("wordOrder", value(wordOrderPopup, default: "sequential"))
        case wordPlacementPopup:
            settings.set("wordPlacement", value(wordPlacementPopup, default: "random"))
        case wordSizeSlider:
            settings.set("wordSize", String(format: "%.2f", wordSizeSlider.doubleValue))
        case wordEveryField:
            settings.set("wordEvery", number(wordEveryField, default: 12))
        case wordHoldField:
            settings.set("wordHold", number(wordHoldField, default: 5))
        case wordCorruptSlider:
            settings.set("wordCorrupt", String(format: "%.2f", wordCorruptSlider.doubleValue))
        case wordExitPopup:
            settings.set("wordExit", value(wordExitPopup, default: "either"))
        case wordExitFadeSlider:
            settings.set("wordExitFade",
                         String(format: "%.2f", wordExitFadeSlider.doubleValue))

        case legibilitySlider:
            settings.set("textLegibility",
                         String(format: "%.2f", legibilitySlider.doubleValue))
        case fadeField:
            settings.set("textFade", number(fadeField, default: 0.8))
        case fontPopup:
            let title = fontPopup.titleOfSelectedItem ?? ""
            settings.set("textFont", fontPopup.indexOfSelectedItem == 0 ? nil : title)
        case boldCheck:
            settings.set("textBold", boldCheck.state == .on ? "true" : nil)
        case colorPopup:
            settings.set("textColor", value(colorPopup, default: "palette"))
        default:
            break
        }
        reload()
    }

    private func value(_ popup: NSPopUpButton, default fallback: String) -> String? {
        let title = popup.titleOfSelectedItem ?? fallback
        return title == fallback ? nil : title
    }

    /// Blank or unreadable means "back to the default", which is friendlier
    /// than refusing to accept what was typed.
    private func number(_ field: NSTextField, default fallback: Double) -> String? {
        guard let parsed = ConfigParams.jsParseFloat(field.stringValue) else { return nil }
        return parsed == fallback ? nil : String(format: "%g", parsed)
    }
}

extension TextOptionsWindow: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView, view === wordsView else { return }
        let text = view.string
        settings.set("words", text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? nil : text)
    }
}
