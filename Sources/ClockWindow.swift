import AppKit

/// The clock, in a window of its own.
///
/// Split from the phrases rather than sharing one window with them. The two
/// were sharing their look as well as their window — one typeface, one
/// legibility, one colour between them — and that only works while they are
/// doing the same job. They usually are not: a clock drawn large as a shape
/// wants to be legible in a way that would make written phrases shout.
final class ClockWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: ClockWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var showCheck: NSButton!
    private var stylePopup: NSPopUpButton!
    private var corridorNote: NSTextField!
    private var check24: NSButton!
    private var secondsCheck: NSButton!
    private var dateCheck: NSButton!
    private var orientationPopup: NSPopUpButton!
    private var positionPopup: NSPopUpButton!
    private var sizeSlider: ValueSlider!
    private var dateSizeSlider: ValueSlider!
    private var dateGapSlider: ValueSlider!
    private var everyField: NSTextField!
    private var holdField: NSTextField!

    private var legibilitySlider: ValueSlider!
    private var fadeSlider: ValueSlider!
    private var letterSizeSlider: ValueSlider!
    private var fontPopup: NSPopUpButton!
    private var boldCheck: NSButton!
    private var colorPopup: NSPopUpButton!
    private var fpsCheck: NSButton!
    private var fpsCornerPopup: NSPopUpButton!
    private var fpsSizeSlider: ValueSlider!
    private var fpsInsetSlider: ValueSlider!
    private var warningLabel: NSTextField!

    /// The clock's default is not a typeface at all: it is the rain's own code,
    /// cut down to the twelve marks a clock needs.
    static let codeFontItem = "(the rain's own code)"
    static let defaultFontItem = "(default — \(MatrixConfig.defaultTextFont))"
    static let styles = ["shape", "glyphs"]
    static let positions = ["centre", "top", "bottom", "random"]
    static let orientations = ["horizontal", "vertical"]
    static let colours = ["palette", "cursor"]
    /// Written the way they read, and mapped to the parameter's own spelling
    /// on the way in and out.
    static let corners = ["upper right", "upper left", "lower right", "lower left"]
    static let cornerValues = ["upper right": "topRight", "upper left": "topLeft",
                               "lower right": "bottomRight", "lower left": "bottomLeft"]

    /// Below this many columns there are not enough cells to make a letter out
    /// of, and shape style turns to mush. Measured by eye, then checked in the
    /// render tests.
    static let columnsNeededForShape = 40

    @discardableResult
    static func show() -> ClockWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = ClockWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        window = EditableSheetWindow(
            // Tall enough for every row with room to spare underneath — the
            // panel test measures that, because the first version of the window
            // this was split from ran forty points off the bottom edge.
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 860),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Clock"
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
        if ClockWindow.current === self { ClockWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 560, height: 860, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        form.heading("A clock made of rain")
        showCheck = form.check("Show the time", "clockCheck")
        stylePopup = form.popup("Style", ClockWindow.styles, "clockStylePopup")
        corridorNote = form.note("")
        corridorNote.toolTip = "In 3D the style and direction are fixed: a phrase is written down one column, because a column's distance is fixed by which column it is. Anything spanning columns \u{2014} a horizontal line, or a shape \u{2014} lands at a different distance per letter."
        stylePopup.toolTip = "shape draws the time large, picked out of the rain. "
            + "glyphs writes it at the rain's own scale, one character per cell."

        check24 = form.check("24-hour", "clock24Check", width: 100, sameRow: true)
        secondsCheck = form.check("Seconds", "clockSecondsCheck", width: 100,
                                  sameRow: true, offset: 105)
        dateCheck = form.check("Date", "clockDateCheck", width: 100, offset: 210)

        orientationPopup = form.popup("Direction", ClockWindow.orientations,
                                      "clockOrientationPopup")
        orientationPopup.toolTip = "Vertical runs the time down a column, with the date "
            + "carrying on below it in the same column. In glyphs style it is written by "
            + "one of the rain's own drops, the way a message is."
        positionPopup = form.popup("Position", ClockWindow.positions, "clockPositionPopup")
        sizeSlider = form.slider("Clock size", "clockSize", min: 0.05, max: 0.8)
        sizeSlider.toolTip = "Cap height as a share of the grid's height. Shape style "
            + "only — in glyphs style the clock is one character per cell and takes its "
            + "size from the column count."
        dateSizeSlider = form.slider("Date size", "clockDateSize", min: 0.1, max: 1.5)
        dateSizeSlider.toolTip = "The date's size as a share of the time's. Shape style "
            + "only \u{2014} in glyphs style everything is one character per cell."
        dateGapSlider = form.slider("Date below by", "clockDateGap", min: 0, max: 2)
        dateGapSlider.toolTip = "How far the date sits under the time, as a share of the "
            + "time's size."
        everyField = form.numberField("Show every (s)", "clockEveryField")
        everyField.toolTip = "0 keeps the clock on screen, which is usually what a "
            + "clock is for. In glyphs style the clock is written once and then keeps "
            + "time where it stands \u{2014} except a vertical one placed at random, which "
            + "gives up its column after this many seconds and is written somewhere else."
        holdField = form.numberField("Stay for (s)", "clockHoldField")
        form.trailingNote("0 stays for ever", after: holdField)
        holdField.toolTip = "How long the clock stands before it starts coming apart. "
            + "0 means it never does: in glyphs style the clock the rain has written "
            + "simply stays, with the digits changing where they stand. A clock is the "
            + "one thing on screen you look at rather than notice, so \"stay for no "
            + "time at all\" is not a thing anyone wants from one. In shape style, "
            + "always-on is what \"Show every\" at 0 already means."

        form.gap()
        form.heading("How it looks")
        form.note("The clock keeps its own typeface, legibility and colour, "
                  + "separate from the phrases'.")

        legibilitySlider = form.slider("Legibility", "clockLegibility", min: 0, max: 1)
        legibilitySlider.toolTip = "At the left, the clock only shows where rain happens "
            + "to be falling through it. At the right it is lit whether or not anything "
            + "is there."
        fadeSlider = form.slider("Fade (s)", "clockFade", min: 0.05, max: 8)
        fadeSlider.toolTip = "Shape style only. In glyphs style the clock fades over the "
            + "rain's own trail, which has no setting."
        fontPopup = form.popup("Typeface",
                               [ClockWindow.codeFontItem] + FontOutlines.installedFamilies(),
                               "clockFontPopup")
        fontPopup.toolTip = "The rain's own code has exactly the twelve marks a clock "
            + "needs — ten digits, a colon and a full stop — taken from the film's font "
            + "and turned the right way round. Any other typeface is used as it is."
        letterSizeSlider = form.slider("Glyph size", "clockLetterSize", min: 0.4, max: 1.6)
        letterSizeSlider.toolTip = "How large the letters are drawn, against the film's own code. 1 puts capitals at the height of a code glyph, which is what makes written text sit in the rain rather than beside it. Latin letters carry more detail per glyph than the code does, so matching it exactly can read as shouting. Glyphs style only, and a change rebuilds the alphabet."
        boldCheck = form.check("Bold", "clockBoldCheck")
        boldCheck.toolTip = "Uses the family's own bold face. A family without one is left "
            + "as it is. Nothing to do with the rain's own code, which has one weight."
        colorPopup = form.popup("Colour", ClockWindow.colours, "clockColorPopup")
        colorPopup.toolTip = "palette takes the rain's own colours; cursor uses the cursor "
            + "colour, usually white, which makes the clock stand out."

        form.gap()
        form.heading("Frames a second")
        form.note("A counter in a corner, drawn the same way the clock is — the "
                  + "clock's typeface, the clock's colour.")
        fpsCheck = form.check("Show a frame counter", "fpsCounterCheck", width: 220)
        fpsCheck.toolTip = "How many frames the rain is drawing each second, smoothed "
            + "over about half a second and read out twice a second. It sits in its "
            + "corner and stays there: no schedule, no fade, and nothing is drawn over "
            + "the top of it. In flat rain it is written into the grid in the rain's "
            + "own glyphs, the way the clock is. In volumetric 3D it cannot be — a "
            + "row of cells there is torn across three depths — so there it is drawn "
            + "on the glass, before the tube, and takes the scanlines with everything "
            + "else."
        fpsCornerPopup = form.popup("Corner", ClockWindow.corners, "fpsCornerPopup")
        fpsCornerPopup.toolTip = "Which corner. In flat rain that is a corner of the "
            + "grid the rain is drawn on; in volumetric 3D, where the counter is drawn "
            + "on the glass instead, a corner of the screen."
        fpsSizeSlider = form.slider("Size (3D only)", "fpsSize", min: 0.01, max: 0.15,
                                    decimals: 3)
        fpsSizeSlider.toolTip = "How tall a digit is, as a share of the screen — and "
            + "only in volumetric 3D, where the counter is drawn on the glass because "
            + "the grid has no fixed place on screen to put it. In every flat mode it "
            + "is written into the rain itself, one glyph per cell, and takes the size "
            + "the rain's own glyphs have."
        fpsInsetSlider = form.slider("Inset (glyphs)", "fpsInset", min: 0, max: 12,
                                     decimals: 0)
        fpsInsetSlider.toolTip = "How far in from the corner, counted in the counter's "
            + "own glyphs, on both sides. Hard against the edge is the first thing a "
            + "curved tube throws away."

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = NSColor.systemOrange
        warningLabel.frame = NSRect(x: form.labelX, y: 20, width: 520, height: 32)
        warningLabel.maximumNumberOfLines = 2
        form.content.addSubview(warningLabel)
    }

    func reload() {
        let config = settings.effectiveConfig
        showCheck.state = config.clock ? .on : .off
        stylePopup.selectItem(withTitle:
            ClockWindow.styles.contains(config.clockStyle) ? config.clockStyle : "shape")
        check24.state = config.clock24 ? .on : .off
        secondsCheck.state = config.clockSeconds ? .on : .off
        dateCheck.state = config.clockDate ? .on : .off
        orientationPopup.selectItem(withTitle:
            ClockWindow.orientations.contains(config.clockOrientation)
                ? config.clockOrientation : "horizontal")
        // Volumetric folds both to one answer, and the config already says so
        // — these read the effective config, so they show what will happen.
        let inCorridor = config.volumetric
        form.inUse(orientationPopup, config.clock && config.clockStyle == "glyphs"
                   && !inCorridor)
        corridorNote.stringValue = inCorridor && config.clock
            ? "3D: written down one column, in glyphs — see the tooltip." : ""
        positionPopup.selectItem(withTitle:
            ClockWindow.positions.contains(config.clockPosition)
                ? config.clockPosition : "centre")
        sizeSlider.value = config.clockSize
        dateSizeSlider.value = config.clockDateSize
        dateGapSlider.value = config.clockDateGap
        everyField.stringValue = ClockWindow.format(config.clockEvery)
        holdField.stringValue = ClockWindow.format(config.clockHold)

        legibilitySlider.value = config.clockLegibility
        fadeSlider.value = config.clockFade
        fontPopup.selectItem(withTitle: config.clockFont.isEmpty
                             ? ClockWindow.codeFontItem : config.clockFont)
        if fontPopup.indexOfSelectedItem < 0 { fontPopup.selectItem(at: 0) }
        letterSizeSlider.value = config.clockLetterSize
        boldCheck.state = config.clockBold ? .on : .off
        colorPopup.selectItem(withTitle:
            ClockWindow.colours.contains(config.clockColorSource)
                ? config.clockColorSource : "palette")

        fpsCheck.state = config.fpsCounter ? .on : .off
        let cornerName = ClockWindow.cornerValues
            .first { $0.value == config.fpsCorner }?.key ?? "upper right"
        fpsCornerPopup.selectItem(withTitle: cornerName)
        fpsSizeSlider.value = config.fpsSize
        fpsInsetSlider.value = config.fpsInset
        form.inUse(fpsCornerPopup, config.fpsCounter)
        // Size is the overlay's alone; in glyph space a digit is a cell.
        fpsSizeSlider.isInUse = config.fpsCounter && config.volumetric
        fpsInsetSlider.isInUse = config.fpsCounter

        // Shape style needs the grid to be fine enough to make a letter out of,
        // and there is nothing about the control itself that says so.
        sizeSlider.isInUse = config.clock && config.clockStyle == "shape"
        // Both only mean anything for a shape with a date under it.
        let datedShape = config.clock && config.clockStyle == "shape" && config.clockDate
        dateSizeSlider.isInUse = datedShape
        dateGapSlider.isInUse = datedShape
        // The fade is only a setting in shape style: glyph-space text takes the
        // rain's own trail.
        fadeSlider.isInUse = config.clock && config.clockStyle == "shape"
        form.inUse([positionPopup, fontPopup, colorPopup], config.clock)
        form.inUse(stylePopup, config.clock && !inCorridor)
        form.inUse([check24, secondsCheck, dateCheck], config.clock)
        // The rain's own code has one weight, and no letters: nothing to
        // embolden, and no AM or PM to show.
        form.inUse(boldCheck, config.clock && !config.clockUsesCode)
        form.inUse(check24, config.clock
                   && !(config.clockUsesCode && config.clockStyle == "glyphs"))
        // Glyphs style only: a shape is picked out of the grid and has a
        // size of its own already.
        letterSizeSlider.isInUse = config.clock && config.clockStyle == "glyphs"
        legibilitySlider.isInUse = config.clock

        if config.clock, config.clockStyle == "shape",
           config.numColumns < ClockWindow.columnsNeededForShape {
            warningLabel.stringValue = "Only \(config.numColumns) columns: shape style needs "
                + "about \(ClockWindow.columnsNeededForShape) to make a readable letter. "
                + "Raise Columns in the settings panel, or use glyphs style."
        } else {
            warningLabel.stringValue = ""
        }
    }

    static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case showCheck:
            settings.set("clock", showCheck.state == .on ? "true" : nil)
        case stylePopup:
            settings.set("clockStyle", pick(stylePopup, default: "shape"))
        case check24:
            settings.set("clock24", check24.state == .on ? nil : "false")
        case secondsCheck:
            settings.set("clockSeconds", secondsCheck.state == .on ? "true" : nil)
        case dateCheck:
            settings.set("clockDate", dateCheck.state == .on ? "true" : nil)
        case orientationPopup:
            settings.set("clockOrientation", pick(orientationPopup, default: "horizontal"))
        case positionPopup:
            settings.set("clockPosition", pick(positionPopup, default: "centre"))
        case everyField:
            settings.set("clockEvery", number(everyField, default: 0))
        case holdField:
            settings.set("clockHold", number(holdField, default: 10))
        case fontPopup:
            let title = fontPopup.titleOfSelectedItem ?? ""
            settings.set("clockFont", fontPopup.indexOfSelectedItem == 0 ? nil : title)
        case boldCheck:
            settings.set("clockBold", boldCheck.state == .on ? "true" : nil)
        case colorPopup:
            settings.set("clockColor", pick(colorPopup, default: "palette"))
        case fpsCheck:
            settings.set("fpsCounter", fpsCheck.state == .on ? "true" : nil)
        case fpsCornerPopup:
            let name = fpsCornerPopup.titleOfSelectedItem ?? "upper right"
            let value = ClockWindow.cornerValues[name] ?? "topRight"
            settings.set("fpsCorner", value == "topRight" ? nil : value)
        default:
            break
        }
        reload()
    }

    private func pick(_ popup: NSPopUpButton, default fallback: String) -> String? {
        let title = popup.titleOfSelectedItem ?? fallback
        return title == fallback ? nil : title
    }

    /// Blank or unreadable means "back to the default", which is friendlier
    /// than refusing to accept what was typed.
    private func number(_ field: NSTextField, default fallback: Double) -> String? {
        guard let parsed = ConfigParams.jsParseFloat(field.stringValue) else { return nil }
        return parsed == fallback ? nil : ClockWindow.format(parsed)
    }
}
