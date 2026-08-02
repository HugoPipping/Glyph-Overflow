import AppKit

/// Phrases woven into the rain, in a window of its own.
///
/// See `ClockWindow` for why the two are no longer one window: they keep their
/// own typeface, legibility, fade and colour, because the clock and the phrases
/// are usually doing different jobs at the same time.
final class WordsWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {

    let window: NSWindow
    private static var current: WordsWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var wordsView: NSTextView!
    private var showCheck: NSButton!
    private var stylePopup: NSPopUpButton!
    private var orientationPopup: NSPopUpButton!
    private var orderPopup: NSPopUpButton!
    private var placementPopup: NSPopUpButton!
    private var revealPopup: NSPopUpButton!
    private var sizeSlider: ValueSlider!
    private var everyField: NSTextField!
    private var holdField: NSTextField!
    private var corruptSlider: ValueSlider!
    private var exitPopup: NSPopUpButton!

    private var legibilitySlider: ValueSlider!
    private var fadeSlider: ValueSlider!
    private var fontPopup: NSPopUpButton!
    private var boldCheck: NSButton!
    private var colorPopup: NSPopUpButton!
    private var warningLabel: NSTextField!

    static let styles = ["shape", "letters"]
    static let placements = ["random", "centre"]
    static let orientations = ["horizontal", "vertical"]
    static let orders = ["sequential", "random"]
    static let reveals = ["cursor", "fade"]
    static let exits = ["either", "fade", "wiped"]
    static let colours = ["palette", "cursor"]

    @discardableResult
    static func show() -> WordsWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = WordsWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 760),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Words"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if WordsWindow.current === self { WordsWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 560, height: 760, target: self,
                          action: #selector(changed(_:))) { [weak self] key, value in
            self?.sliderChanged(key, value)
        }
        window.contentView = form.content

        form.heading("Words in the rain")
        showCheck = form.check("Show phrases", "showWordsCheck")
        showCheck.toolTip = "Leaves the list alone. Clearing the list used to be the only "
            + "way to switch phrases off, which threw the phrases away."

        form.label("Phrases")
        let scroll = NSScrollView(frame: NSRect(x: form.controlX, y: form.y - 66,
                                                width: form.controlWidth, height: 86))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        wordsView = NSTextView(frame: NSRect(x: 0, y: 0, width: form.controlWidth, height: 86))
        wordsView.isRichText = false
        wordsView.font = .systemFont(ofSize: 12)
        wordsView.delegate = self
        wordsView.isAutomaticQuoteSubstitutionEnabled = false
        scroll.documentView = wordsView
        form.content.addSubview(scroll)
        form.gap(104)
        form.note("One per line.")

        stylePopup = form.popup("Style", WordsWindow.styles, "wordStylePopup")
        orientationPopup = form.popup("Direction", WordsWindow.orientations,
                                      "wordOrientationPopup")
        orientationPopup.toolTip = "Vertical phrases are one drop's work: the phrase waits "
            + "for a drop to reach its first cell and is written in order as that drop "
            + "falls through it. Horizontal ones are as many drops as they have "
            + "characters, each waiting for its own column, so they fill in raggedly."
        orderPopup = form.popup("Order", WordsWindow.orders, "wordOrderPopup")
        orderPopup.toolTip = "sequential takes the next line of the list each time. "
            + "random picks one."
        placementPopup = form.popup("Placement", WordsWindow.placements, "wordPlacementPopup")
        revealPopup = form.popup("Arrives by", WordsWindow.reveals, "wordRevealPopup")
        revealPopup.toolTip = "cursor waits for one of the rain's own drops and lets it "
            + "write the phrase as it falls past — so a phrase appears when the rain gets "
            + "to it, not on a schedule. fade brings the whole word up at once, which is "
            + "easier to read and exactly timed. Letters style only."
        sizeSlider = form.slider("Size", "wordSize", min: 0.05, max: 0.8)
        everyField = form.numberField("One every (s)", "wordEveryField")
        everyField.toolTip = "The gap: counted from the end of the last phrase's stay, not "
            + "from it leaving. With cursor reveal the next phrase then waits for the "
            + "rain, so this is a floor rather than an interval."
        holdField = form.numberField("Stay for (s)", "wordHoldField")
        holdField.toolTip = "How long a phrase stays before it starts coming apart. "
            + "Vertical phrases start counting when the writing starts; horizontal ones "
            + "when the last character lands, since they fill in a column at a time."

        corruptSlider = form.slider("Corrupt over (s)", "wordCorrupt", min: 0, max: 8)
        corruptSlider.toolTip = "After the stay, each character stops being a character "
            + "and goes back to cycling matrix glyphs, at its own moment inside this "
            + "window. The phrase keeps its brightness while it turns back into code."
        exitPopup = form.popup("Then leaves by", WordsWindow.exits, "wordExitPopup")
        exitPopup.toolTip = "fade empties the phrase from the top. wiped waits for a drop "
            + "to fall through it. either is whichever happens first. The fade takes the "
            + "rain's own trail time, so there is nothing to set."

        form.gap()
        form.heading("How they look")
        form.note("Phrases keep their own typeface, legibility and colour, "
                  + "separate from the clock's.")

        legibilitySlider = form.slider("Legibility", "wordLegibility", min: 0, max: 1)
        legibilitySlider.toolTip = "At the left, phrases only show where rain happens to "
            + "be falling through them. At the right they are lit whether or not anything "
            + "is there."
        fadeSlider = form.slider("Fade (s)", "wordFade", min: 0.05, max: 8)
        fadeSlider.toolTip = "Shape style only. In letters style a phrase lights the "
            + "instant the drop leaves the cell and fades over the rain's own trail, "
            + "neither of which has a setting."
        fontPopup = form.popup("Typeface",
                               [ClockWindow.defaultFontItem] + FontOutlines.installedFamilies(),
                               "wordFontPopup")
        boldCheck = form.check("Bold", "wordBoldCheck")
        boldCheck.toolTip = "Uses the family's own bold face. Very heavy faces can close "
            + "up the holes in a, e and g at the atlas's cell size."
        colorPopup = form.popup("Colour", WordsWindow.colours, "wordColorPopup")

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = NSColor.systemOrange
        warningLabel.frame = NSRect(x: form.labelX, y: 20, width: 520, height: 32)
        warningLabel.maximumNumberOfLines = 2
        form.content.addSubview(warningLabel)
    }

    func reload() {
        let config = settings.effectiveConfig
        showCheck.state = config.showWords ? .on : .off
        if wordsView.string != config.words { wordsView.string = config.words }
        stylePopup.selectItem(withTitle:
            WordsWindow.styles.contains(config.wordStyle) ? config.wordStyle : "letters")
        orientationPopup.selectItem(withTitle:
            WordsWindow.orientations.contains(config.wordOrientation)
                ? config.wordOrientation : "horizontal")
        orderPopup.selectItem(withTitle:
            WordsWindow.orders.contains(config.wordOrder) ? config.wordOrder : "sequential")
        placementPopup.selectItem(withTitle:
            WordsWindow.placements.contains(config.wordPlacement)
                ? config.wordPlacement : "random")
        revealPopup.selectItem(withTitle:
            WordsWindow.reveals.contains(config.wordReveal) ? config.wordReveal : "cursor")
        sizeSlider.value = config.wordSize
        everyField.stringValue = ClockWindow.format(config.wordEvery)
        holdField.stringValue = ClockWindow.format(config.wordHold)
        corruptSlider.value = config.wordCorrupt
        exitPopup.selectItem(withTitle:
            WordsWindow.exits.contains(config.wordExit) ? config.wordExit : "either")

        legibilitySlider.value = config.wordLegibility
        fadeSlider.value = config.wordFade
        fontPopup.selectItem(withTitle: config.wordFont.isEmpty
                             ? ClockWindow.defaultFontItem : config.wordFont)
        if fontPopup.indexOfSelectedItem < 0 { fontPopup.selectItem(at: 0) }
        boldCheck.state = config.wordBold ? .on : .off
        colorPopup.selectItem(withTitle:
            WordsWindow.colours.contains(config.wordColorSource)
                ? config.wordColorSource : "palette")

        let on = config.showWords
        let rainWritten = config.wordStyle == "letters" && config.wordReveal == "cursor"
        for control in [stylePopup, orientationPopup, orderPopup, placementPopup,
                        everyField, holdField, fontPopup, colorPopup] as [NSControl] {
            control.isEnabled = on
        }
        boldCheck.isEnabled = on
        revealPopup.isEnabled = on && config.wordStyle == "letters"
        sizeSlider.isEnabled = on && config.wordStyle == "shape"
        // The fade only exists in shape style; glyph-space phrases take the
        // rain's own trail.
        fadeSlider.isEnabled = on && config.wordStyle == "shape"
        legibilitySlider.isEnabled = on
        corruptSlider.isEnabled = on && rainWritten
        exitPopup.isEnabled = on && rainWritten

        if on, !GridTextDirector.wordList(config.words).isEmpty,
           config.wordStyle == "shape",
           config.numColumns < ClockWindow.columnsNeededForShape {
            warningLabel.stringValue = "Only \(config.numColumns) columns: shape style needs "
                + "about \(ClockWindow.columnsNeededForShape) to make a readable letter. "
                + "Raise Columns in the settings panel, or use letters style."
        } else {
            warningLabel.stringValue = ""
        }
    }

    func textDidChange(_ notification: Notification) {
        settings.set("words", wordsView.string.isEmpty ? nil : wordsView.string)
        reload()
    }

    private func sliderChanged(_ key: String, _ value: Double) {
        settings.set(key, String(format: "%.2f", value))
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case showCheck:
            settings.set("showWords", showCheck.state == .on ? nil : "false")
        case stylePopup:
            settings.set("wordStyle", pick(stylePopup, default: "letters"))
        case orientationPopup:
            settings.set("wordOrientation", pick(orientationPopup, default: "horizontal"))
        case orderPopup:
            settings.set("wordOrder", pick(orderPopup, default: "sequential"))
        case placementPopup:
            settings.set("wordPlacement", pick(placementPopup, default: "random"))
        case revealPopup:
            settings.set("wordReveal", pick(revealPopup, default: "cursor"))
        case everyField:
            settings.set("wordEvery", number(everyField, default: 12))
        case holdField:
            settings.set("wordHold", number(holdField, default: 5))
        case exitPopup:
            settings.set("wordExit", pick(exitPopup, default: "either"))
        case fontPopup:
            let title = fontPopup.titleOfSelectedItem ?? ""
            settings.set("wordFont", fontPopup.indexOfSelectedItem == 0 ? nil : title)
        case boldCheck:
            settings.set("wordBold", boldCheck.state == .on ? "true" : nil)
        case colorPopup:
            settings.set("wordColor", pick(colorPopup, default: "palette"))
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
