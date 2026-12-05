import AppKit
import UniformTypeIdentifiers

/// The screensaver's settings panel, built in code (no nib).
///
/// Layout: controls in a left column, a live preview and preset management on
/// the right. Frames are set manually, so `make test-settings` asserts that
/// nothing overlaps and everything stays inside the window — that check has
/// already caught one clipped control.
///
/// Two behaviours worth knowing:
///
/// * Sliders show the **effective** value: a version preset's own value until
///   you move the slider, at which point it becomes an explicit override.
///   Overridden rows are marked and get a reset button, so it is always clear
///   what you have changed and what came from the version.
/// * Everything is stored as one query string, the same vocabulary the
///   original uses in URLs. The paste box is therefore not a special case —
///   it just replaces that string.
final class ConfigureSheet: NSObject, NSWindowDelegate {

    let window: NSWindow

    private let settings = Settings.shared

    // Geometry
    private static let windowWidth: CGFloat = 820
    // Was 948 with headings and the glyph-set rows on it, and 876 before that.
    // The headings made the page taller and busier than the flat list they were
    // breaking up; the glyph set has a window of its own now; and the line of
    // grey text that repeated the whole configuration under the boxes is gone.
    // The floor is about 730 — below that the background section in the preview
    // column reaches the buttons — so this leaves a little air. The layout test
    // catches the overlap if it stops being enough.
    // Not 742, which is what the left column now needs: the right column never
    // carried the grey note that went, so shrinking by its 18 points walked the
    // right column into the buttons along the bottom. The taller of the two
    // sets the height.
    // 846 since the main rain's own colour arrived: two rows, under the rest.
    private static let windowHeight: CGFloat = 846
    private static let leftMargin: CGFloat = 20
    private static let labelWidth: CGFloat = 150
    private static let controlX: CGFloat = 180
    private static let controlWidth: CGFloat = 230
    private static let previewX: CGFloat = 450
    private static let previewWidth: CGFloat = 350

    private var versionPopup: NSPopUpButton!
    private var introCheck: NSButton!
    private var linkField: NSTextField!
    private var extraField: NSTextField!
    private var copyLinkButton: NSButton!
    private var copyModeToggle: NSSegmentedControl!
    private var wallpaperCheck: NSButton!

    private var cursorWell: NSColorWell!
    private var glintWell: NSColorWell!
    private var cursorGlintLabel: NSTextField!
    private var paletteLabel: NSTextField!
    private var cursorResetButton: NSButton!
    private var glintResetButton: NSButton!
    private var paletteResetButton: NSButton!
    private var paletteWells: [NSColorWell] = []
    private var paletteRow: NSView!

    private var presetPopup: NSPopUpButton!
    private var backgroundPopup: NSPopUpButton!
    private var chooseImageButton: NSButton!
    private var matchPaletteCheck: NSButton!

    private var previewView: GlyphOverflowView?

    private enum SliderColumn { case left, right }

    private struct SliderSpec {
        let key: String
        let title: String
        let min: Double
        let max: Double
        let decimals: Int
        let read: (MatrixConfig) -> Double
        /// Stored value differs from displayed value (slant is degrees in,
        /// radians out).
        var toStored: (Double) -> String = { String(format: "%.2f", $0) }
        var fromConfig: ((MatrixConfig) -> Double)?
        var column: SliderColumn = .left
        /// The heading this row sits under. A heading is drawn when it changes
        /// from the row above, so the order of this list *is* the layout.
        var group: String = ""
        /// What it does, on hover. Every slider in every other window has one
        /// of these; the main page had none at all until the four the original
        /// had always carried arrived without an obvious meaning between them.
        var tip: String = ""
    }

    /// The left column, in the order it is drawn, under the headings it is
    /// drawn under. Every other window in the app groups its settings and says
    /// what each one is for; this page was fifteen sliders in a flat list.
    private static let sliderSpecs: [SliderSpec] = [
        SliderSpec(key: "numColumns", title: "Columns", min: 10, max: 400, decimals: 0,
                   read: { Double($0.numColumns) },
                   toStored: { String(Int($0.rounded())) },
                   group: "The rain",
                   tip: "How many columns across the screen, which is also how small each "
                      + "glyph is. Everything else that is measured in cells follows it."),
        SliderSpec(key: "fallSpeed", title: "Fall speed", min: 0, max: 1, decimals: 2,
                   read: { $0.fallSpeed }, group: "The rain",
                   tip: "How fast a drop travels down its column. 0 stops the rain where "
                      + "it is; the glyphs go on changing."),
        SliderSpec(key: "cycleSpeed", title: "Glyph cycling", min: 0, max: 0.1, decimals: 3,
                   read: { $0.cycleSpeed },
                   toStored: { String(format: "%.3f", $0) },
                   group: "The rain",
                   tip: "How often a glyph turns into another one where it stands. "
                      + "Nothing to do with falling — a still rain still cycles."),
        SliderSpec(key: "animationSpeed", title: "Animation speed", min: 0, max: 3, decimals: 2,
                   read: { $0.animationSpeed }, group: "The rain",
                   tip: "The clock everything else runs on: falling, cycling, and the "
                      + "approach speed in 3D are all multiplied by it."),
        SliderSpec(key: "raindropLength", title: "Raindrop length", min: 0.1, max: 3, decimals: 2,
                   read: { $0.raindropLength }, group: "The rain",
                   tip: "How long a lit trail is behind each drop, and so how much of a "
                      + "column is lit at once."),
        // Stored in degrees, held in the config as radians.
        SliderSpec(key: "slant", title: "Slant (degrees)", min: -45, max: 45, decimals: 0,
                   read: { $0.slant * 180 / .pi },
                   toStored: { String(Int($0.rounded())) },
                   group: "The rain",
                   tip: "Tilts the whole grid. Kept here rather than in the 3D window "
                      + "because it tilts the flat rain too."),

        SliderSpec(key: "bloomStrength", title: "Glow strength", min: 0, max: 1, decimals: 2,
                   read: { $0.bloomStrength }, group: "Light",
                   tip: "How much light spills off a bright glyph onto what is around it. "
                      + "0 skips the whole bloom pass."),
        SliderSpec(key: "bloomSize", title: "Glow size", min: 0, max: 1, decimals: 2,
                   read: { $0.bloomSize }, group: "Light",
                   tip: "How far that spill reaches. 0 turns the glow off outright, "
                      + "however far the strength is up."),
        // No slider for glyphIntensity, which sits beside cursorIntensity in
        // the original's parameter list and looks like its twin. It is dead
        // there — parsed, defaulted to 1, and never handed to a shader — and
        // dead here for the same reason. A control for it would move a number
        // nothing reads.
        SliderSpec(key: "cursorIntensity", title: "Head brightness", min: 0, max: 4,
                   decimals: 2, read: { $0.cursorIntensity }, group: "Light",
                   tip: "The bright glyph at the front of each drop, against the trail "
                      + "behind it. Its colour is the cursor well below."),
        // `ditherMagnitude` is the original's own: per-pixel dimming, there to
        // hide the banding in the palette's gradients. Called Dither, as on the
        // web, now that real film grain has a control of its own.
        SliderSpec(key: "ditherMagnitude", title: "Dither", min: 0, max: 1, decimals: 2,
                   read: { $0.ditherMagnitude }, group: "Light",
                   tip: "Fine noise that hides the banding in a smooth palette. "
                      + "Film grain proper, and the tube's static, are in the Screen window."),

        SliderSpec(key: "resolution", title: "Render scale", min: 0.25, max: 2, decimals: 2,
                   read: { $0.resolution }, group: "Drawing",
                   tip: "How large the rain is drawn before it is scaled to the screen. "
                      + "Below 1 is softer and cheaper — the lever to pull on an old "
                      + "machine. Above 1 costs more and buys very little."),

        // The main rain's own colour, from deep-matrix and spelled as there.
        // Each faux 3D sheet has the same two rows in its own window.
        SliderSpec(key: "mainTint", title: "Main rain colour", min: 0, max: 1, decimals: 2,
                   read: { $0.mainTint }, group: "Colour",
                   tip: "How much of the rain's light is turned to a colour of its own, "
                      + "keeping how bright and how white it is. 0 keeps the palette's "
                      + "colours. Its glow takes the colour too. Works with the palette "
                      + "effect; the stripes, image and mirror keep their own."),
        SliderSpec(key: "mainTintHue", title: "Hue", min: 0, max: 360, decimals: 0,
                   read: { $0.mainTintHue },
                   toStored: { String(Int($0.rounded())) },
                   group: "Colour",
                   tip: "That colour, round the colour wheel: 0 red, 60 yellow, 120 green, "
                      + "180 cyan, 240 blue, 300 magenta."),

        SliderSpec(key: "backgroundDim", title: "Dim", min: 0, max: 1, decimals: 2,
                   read: { $0.backgroundDim }, column: .right,
                   tip: "Darkens the picture behind the rain. At 1 it is black."),
        SliderSpec(key: "backgroundBlur", title: "Blur", min: 0, max: 1, decimals: 2,
                   read: { $0.backgroundBlur }, column: .right,
                   tip: "Softens the picture behind the rain, so it reads as a backdrop "
                      + "rather than as something to look at."),
        SliderSpec(key: "paletteSaturation", title: "Colour strength", min: 0, max: 3,
                   decimals: 2,
                   read: { $0.paletteSaturation }, column: .right,
                   tip: "How strongly the rain takes its colours. 0 is grey, 1 is as "
                      + "given, above 1 pushes them further."),
    ]

    /// What every reset button on the page promises. It is the preset the
    /// settings came from when there is one, and the version's own value when
    /// there is not — see `Settings.baselineValue`.
    static let resetTip = "Back to the preset this started from, or to the version's "
        + "own value when no preset is loaded"

    private var sliders: [String: NSSlider] = [:]
    private var sliderValueLabels: [String: NSTextField] = [:]
    private var sliderTitleLabels: [String: NSTextField] = [:]
    private var sliderResetButtons: [String: NSButton] = [:]

    /// holoplay is omitted: it needs a Looking Glass display.
    private static let versions = [
        "classic", "3d", "megacity", "neomatrixology", "operator", "nightmare",
        "paradise", "resurrections", "trinity", "morpheus", "bugs",
        "palimpsest", "twilight",
    ]

    /// The glyph set, the effect and how a glyph is drawn live in
    /// `GlyphSetWindow` now, and so do the lists they choose from.

    /// "file" uses whatever picture has been chosen, copied next to the
    /// settings so the sandboxed screensaver can read it.
    ///
    /// "desktop" follows the current wallpaper and is offered **only in the
    /// app**. The installed screensaver cannot read a file outside its sandbox
    /// container, so there it worked in the app and showed black in the saver.
    /// Warning about it was the first attempt; not offering something that
    /// cannot be honoured is the better one.
    private static var backgroundSources: [String] {
        SaverLifetime.inSaverHost ? ["none", "file"] : ["none", "desktop", "file"]
    }

    /// Keys the curated controls own; anything else belongs in "extra".
    private static var handledKeys: Set<String> {
        Set(["version", "volumetric", "skipIntro",
             "ripplesOn", "wavesOn",
             "ringOnClick", "ringAtPointer", "ringEvery", "ringShape", "ringSpeed",
             "ringWidth", "waveOnClick", "waveAtPointer", "waveEvery", "waveSpeed",
             "waveStrength", "waveTravels", "waveWidth",
             "dive", "diveAuto", "diveAutoMin", "diveAutoMax", "diveSpeed", "diveColumns",
             "diveSlow", "diveFlash", "diveHold", "diveFloor",
             "background", "paletteFromBackground", "url",
             "cursorRGB", "cursorColor", "cursorHSL",
             "glintRGB", "glintColor", "glintHSL",
             "palette", "paletteRGB", "paletteHSL"]
            + sliderSpecs.map(\.key)
            + GlyphSetWindow.ownedKeys)
    }

    override init() {
        // EditableSheetWindow, not NSWindow: a configure sheet has no Edit
        // menu, so without it ⌘V does nothing in the paste box.
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0,
                                width: ConfigureSheet.windowWidth,
                                height: ConfigureSheet.windowHeight),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "Glyph Overflow"
        super.init()
        window.delegate = self
        buildUI()
        reloadFromSettings()
        startPreview()

        // Follows a change it did not make: one of the other windows, or ⌘Z.
        // Until now the panel only ever redrew itself when it was the one
        // doing the changing.
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)
        // The View menu switches the same thing.
        NotificationCenter.default.addObserver(
            self, selector: #selector(wallpaperChanged),
            name: DesktopWallpaper.didChange, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func settingsChanged() { reloadFromSettings() }

    @objc private func wallpaperChanged() { reloadWallpaperCheck() }

    /// Covers dismissal that does not go through the Done button — the host
    /// can close the sheet itself, and the preview must stop either way.
    func windowWillClose(_ notification: Notification) {
        teardown()
    }

    // MARK: - Layout

    /// Which label names which control, so a row can be dimmed as one thing.
    private var rowLabels: [ObjectIdentifier: NSTextField] = [:]

    /// Greys a row that is not reaching the picture, and leaves it working.
    /// The same rule the other five windows follow; see `FormLayout.dimmed`.
    private func setInUse(_ control: NSControl, _ inUse: Bool) {
        let alpha = inUse ? 1 : FormLayout.dimmed
        control.alphaValue = alpha
        rowLabels[ObjectIdentifier(control)]?.alphaValue = alpha
    }

    private func addLabel(_ text: String, at y: CGFloat, to parent: NSView) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = NSRect(x: ConfigureSheet.leftMargin, y: y,
                             width: ConfigureSheet.labelWidth, height: 20)
        label.alignment = .right
        parent.addSubview(label)
        return label
    }

    private func buildUI() {
        let content = NSView(frame: NSRect(x: 0, y: 0,
                                           width: ConfigureSheet.windowWidth,
                                           height: ConfigureSheet.windowHeight))
        window.contentView = content

        buildPreviewColumn(in: content)
        buildLeftColumn(in: content)
        buildButtons(in: content)
    }

    private func buildLeftColumn(in content: NSView) {
        var y = ConfigureSheet.windowHeight - 44
        let cx = ConfigureSheet.controlX
        let cw = ConfigureSheet.controlWidth

        func popup(_ title: String, _ items: [String], extraFirst: String? = nil) -> NSPopUpButton {
            let name = addLabel(title, at: y, to: content)
            let p = NSPopUpButton(frame: NSRect(x: cx, y: y - 3, width: cw, height: 26))
            if let extraFirst { p.addItem(withTitle: extraFirst) }
            p.addItems(withTitles: items)
            p.target = self
            p.action = #selector(controlChanged(_:))
            content.addSubview(p)
            rowLabels[ObjectIdentifier(p)] = name
            y -= 32
            return p
        }

        versionPopup = popup("Version", ConfigureSheet.versions)
        versionPopup.identifier = .init("versionPopup")
        versionPopup.toolTip = "The film, the game or the demo each look was taken from. "
            + "It sets everything on this page that you have not set yourself, which is "
            + "why a reset here goes back to the version's own value."

        // The glyph set, the effect and how a glyph is drawn moved into a
        // window of their own — four popups and a text field at the top of this
        // page, only two of which meant anything unless a custom set was
        // chosen, pushed everything else down for nothing. See GlyphSetWindow.

        introCheck = NSButton(checkboxWithTitle: "Intro sweep",
                              target: self, action: #selector(controlChanged(_:)))
        introCheck.identifier = .init("introCheck")
        introCheck.toolTip = "The sweep of light that fills the screen when the rain "
            + "starts, before it settles into falling."
        introCheck.frame = NSRect(x: cx, y: y, width: 130, height: 22)
        content.addSubview(introCheck)
        y -= 26

        // Sliders, each with a value readout and a reset button that only
        // lights up when that setting has been moved off its baseline.
        //
        // No headings. They were added to break up a flat list of fifteen and
        // made the page taller and busier than the list ever was — which is the
        // opposite of what they were for. The *order* they imposed is kept: it
        // is a good order, and `group` still records it.
        var currentGroup = ""
        for spec in ConfigureSheet.sliderSpecs where spec.column == .left {
            if spec.group != currentGroup {
                currentGroup = spec.group
                y -= 6
            }
            addSliderRow(spec, at: y, labelX: ConfigureSheet.leftMargin,
                         labelWidth: ConfigureSheet.labelWidth,
                         controlX: cx, controlWidth: cw, in: content)
            y -= 28
        }

        y -= 6
        buildRestOfLeftColumn(in: content, startingAt: &y)
    }

    // The heading and note helpers that used to live here are gone with the
    // last of their callers. Nothing on this page is grey small print now.

    /// One slider row: label, slider, editable value, reset button.
    private func addSliderRow(_ spec: SliderSpec, at y: CGFloat,
                              labelX: CGFloat, labelWidth: CGFloat,
                              controlX cx: CGFloat, controlWidth cw: CGFloat,
                              in content: NSView) {
        do {
            let title = NSTextField(labelWithString: spec.title)
            title.frame = NSRect(x: labelX, y: y, width: labelWidth, height: 20)
            title.alignment = .right
            title.toolTip = spec.tip
            content.addSubview(title)
            sliderTitleLabels[spec.key] = title

            let slider = NSSlider(frame: NSRect(x: cx, y: y - 2, width: cw - 96, height: 24))
            slider.minValue = spec.min
            slider.maxValue = spec.max
            slider.target = self
            slider.action = #selector(sliderChanged(_:))
            slider.identifier = NSUserInterfaceItemIdentifier(spec.key)
            slider.toolTip = spec.tip
            content.addSubview(slider)
            sliders[spec.key] = slider

            // Editable, not a read-out. Typing accepts values beyond the
            // slider's range — the slider is a convenience, not the limit —
            // so exact or extreme values stay reachable without dropping to
            // the extra-parameters field.
            let value = NSTextField(frame: NSRect(x: cx + cw - 90, y: y - 2, width: 62, height: 22))
            value.alignment = .right
            value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            value.isEditable = true
            value.isBordered = true
            value.bezelStyle = .roundedBezel
            value.target = self
            value.action = #selector(valueFieldChanged(_:))
            value.identifier = NSUserInterfaceItemIdentifier("value-\(spec.key)")
            value.toolTip = spec.tip.isEmpty
                ? "Type an exact value. Values outside the slider's range are allowed."
                : spec.tip + "\n\nType an exact value here; values outside the slider's "
                    + "range are allowed."
            content.addSubview(value)
            sliderValueLabels[spec.key] = value

            let reset = NSButton(frame: NSRect(x: cx + cw - 24, y: y - 2, width: 24, height: 22))
            reset.bezelStyle = .inline
            reset.title = "⟲"
            reset.toolTip = ConfigureSheet.resetTip
            reset.target = self
            reset.action = #selector(resetSlider(_:))
            reset.identifier = NSUserInterfaceItemIdentifier(spec.key)
            content.addSubview(reset)
            sliderResetButtons[spec.key] = reset
        }
    }

    /// The colour keys the original spells more than one way. Reset clears all
    /// of them, or puts the baseline's spelling back; the mark reads all of
    /// them, because any one being set is the setting being set.
    static let cursorKeys = ["cursorColor", "cursorRGB", "cursorHSL"]
    static let glintKeys = ["glintColor", "glintRGB", "glintHSL"]
    static let paletteKeys = ["palette", "paletteRGB", "paletteHSL"]

    private func buildRestOfLeftColumn(in content: NSView, startingAt y: inout CGFloat) {
        let cx = ConfigureSheet.controlX
        let cw = ConfigureSheet.controlWidth

        // Colour wells, each with the reset the sliders have had all along.
        cursorGlintLabel = addLabel("Cursor / glint", at: y, to: content)
        cursorWell = NSColorWell(frame: NSRect(x: cx, y: y - 2, width: 44, height: 24))
        cursorWell.target = self
        cursorWell.action = #selector(cursorColorChanged(_:))
        cursorWell.identifier = .init("cursorWell")
        content.addSubview(cursorWell)
        cursorResetButton = addResetButton(at: NSPoint(x: cx + 46, y: y - 2),
                                           identifier: "cursorResetButton",
                                           action: #selector(resetCursor(_:)), in: content)

        glintWell = NSColorWell(frame: NSRect(x: cx + 78, y: y - 2, width: 44, height: 24))
        glintWell.target = self
        glintWell.action = #selector(glintColorChanged(_:))
        glintWell.identifier = .init("glintWell")
        content.addSubview(glintWell)
        glintResetButton = addResetButton(at: NSPoint(x: cx + 124, y: y - 2),
                                          identifier: "glintResetButton",
                                          action: #selector(resetGlint(_:)), in: content)
        y -= 32

        paletteLabel = addLabel("Palette", at: y, to: content)
        paletteRow = NSView(frame: NSRect(x: cx, y: y - 2, width: cw - 30, height: 24))
        content.addSubview(paletteRow)
        paletteResetButton = addResetButton(at: NSPoint(x: cx + cw - 24, y: y - 2),
                                            identifier: "paletteResetButton",
                                            action: #selector(resetPalette(_:)), in: content)
        y -= 40

        _ = addLabel("Paste a matrix link", at: y, to: content)
        linkField = NSTextField(frame: NSRect(x: cx, y: y - 3, width: cw, height: 24))
        linkField.placeholderString = "rezmason.github.io/matrix/?version=…"
        linkField.toolTip = "Paste a link from rezmason.github.io/matrix, or a copy of "
            + "these settings from anywhere, and press Return. What it says is applied "
            + "and everything it does not mention is cleared — it replaces the "
            + "configuration rather than adding to it. The Dojo does the same thing "
            + "with room to see what you are doing."
        linkField.target = self
        linkField.action = #selector(linkPasted(_:))
        linkField.identifier = .init("linkField")
        content.addSubview(linkField)
        y -= 22

        let hint = NSTextField(labelWithString:
            "A link, or settings copied from here. Return replaces every setting.")
        // Two lines: it says both halves of what the box does now, and the
        // second half — that it clears everything it does not mention — is
        // the one worth reading before pressing Return.
        hint.frame = NSRect(x: cx, y: y - 12, width: cw, height: 28)
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .tertiaryLabelColor
        hint.lineBreakMode = .byWordWrapping
        hint.maximumNumberOfLines = 2
        content.addSubview(hint)
        y -= 36

        _ = addLabel("Extra parameters", at: y, to: content)
        extraField = NSTextField(frame: NSRect(x: cx, y: y - 3, width: cw, height: 24))
        extraField.placeholderString = "cycleFrameSkip=2&fps=30"
        extraField.toolTip = ConfigureSheet.extraTip
        extraField.target = self
        extraField.action = #selector(extraChanged(_:))
        extraField.identifier = .init("extraField")
        content.addSubview(extraField)
        y -= 26

        // Under the two boxes, because it is the third and largest way in —
        // and beside them rather than beside Link Fu, which is the reading
        // and not the practice.
        let dojo = NSButton(frame: NSRect(x: cx, y: y, width: 160, height: 22))
        dojo.identifier = .init("dojoButton")
        dojo.isBordered = false
        dojo.target = self
        dojo.action = #selector(showDojo(_:))
        dojo.attributedTitle = NSAttributedString(string: "The Link-Fu Dojo", attributes: [
            .font: NSFont.boldSystemFont(ofSize: 12),
            .foregroundColor: NSColor(srgbRed: 0.30, green: 1.0, blue: 0.42, alpha: 1),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        dojo.alignment = .left
        dojo.toolTip = "Every setting you have, in one window, to read and to edit"
        content.addSubview(dojo)
        y -= 26
    }

    /// The box is a way in, not a display.
    ///
    /// It used to show every setting that had no control of its own and replace
    /// that whole set when you pressed Return — so typing one parameter quietly
    /// removed any others already set. It starts empty now and stays empty, and
    /// what is typed is merged in, which is the only behaviour that is safe for
    /// a box you cannot see the current contents of.
    static let extraTip = """
        Any setting, typed by name, for the ones with no control of their own.

        Write it as name=value, joining several with & — the same vocabulary a \
        rezmason.github.io link uses. Press Return and they are applied: named \
        settings are set or overwritten, everything else is left exactly as it \
        is, and the box clears again.

        A name it does not recognise is reported rather than stored. Link-Fu \
        lists every name there is, and the Dojo shows you the whole \
        configuration at once, to read and to edit.
        """

    private func addResetButton(at origin: NSPoint, identifier: String,
                                action: Selector, in content: NSView) -> NSButton {
        let reset = NSButton(frame: NSRect(x: origin.x, y: origin.y, width: 24, height: 22))
        reset.bezelStyle = .inline
        reset.title = "⟲"
        reset.toolTip = ConfigureSheet.resetTip
        reset.target = self
        reset.action = action
        reset.identifier = .init(identifier)
        content.addSubview(reset)
        return reset
    }

    private func buildPreviewColumn(in content: NSView) {
        let px = ConfigureSheet.previewX
        let pw = ConfigureSheet.previewWidth
        let ph = pw * 10 / 16
        var y = ConfigureSheet.windowHeight - 30 - ph

        previewFrame = NSRect(x: px, y: y, width: pw, height: ph)
        previewHost = content
        buildPreview()

        let caption = NSTextField(labelWithString: "Live preview")
        caption.frame = NSRect(x: px, y: y - 20, width: pw, height: 16)
        caption.font = .systemFont(ofSize: 10)
        caption.textColor = .tertiaryLabelColor
        caption.alignment = .center
        content.addSubview(caption)

        y -= 56

        let presetLabel = NSTextField(labelWithString: "Presets")
        presetLabel.frame = NSRect(x: px, y: y, width: pw, height: 18)
        presetLabel.font = .boldSystemFont(ofSize: 12)
        content.addSubview(presetLabel)
        y -= 30

        presetPopup = NSPopUpButton(frame: NSRect(x: px, y: y, width: pw, height: 26))
        presetPopup.target = self
        presetPopup.action = #selector(presetSelected(_:))
        presetPopup.identifier = .init("presetPopup")
        content.addSubview(presetPopup)
        y -= 34

        let save = NSButton(title: "Save current…", target: self, action: #selector(savePreset(_:)))
        save.frame = NSRect(x: px, y: y, width: pw / 2 - 5, height: 26)
        save.bezelStyle = .rounded
        content.addSubview(save)

        let delete = NSButton(title: "Delete", target: self, action: #selector(deletePreset(_:)))
        delete.frame = NSRect(x: px + pw / 2 + 5, y: y, width: pw / 2 - 5, height: 26)
        delete.bezelStyle = .rounded
        content.addSubview(delete)
        y -= 78

        // Link fu. A plain green link for now — Hugo is drawing the salute
        // icon (fist against palm) that will replace it.
        let linkFu = NSButton(frame: NSRect(x: px, y: y + 18, width: 120, height: 22))
        linkFu.identifier = .init("linkFuButton")
        linkFu.isBordered = false
        linkFu.target = self
        linkFu.action = #selector(showLinkFu(_:))
        linkFu.attributedTitle = NSAttributedString(string: "Link-Fu", attributes: [
            .font: NSFont.boldSystemFont(ofSize: 13),
            .foregroundColor: NSColor(srgbRed: 0.30, green: 1.0, blue: 0.42, alpha: 1),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        linkFu.alignment = .left
        linkFu.toolTip = "Every setting, what it does, and what it takes"
        content.addSubview(linkFu)


        // No blurb under the link: it said the same thing as the tooltip
        // above it, and it was drawn across the buttons beside it.

        // Four windows of their own. Messages and the clock used to share one, and
        // shared their look with it — one typeface and one legibility between
        // them, which only works while they are doing the same job.
        func windowButton(_ title: String, _ identifier: String, _ selector: Selector,
                          _ tip: String, column: CGFloat, row: CGFloat) {
            let button = NSButton(title: title, target: self, action: selector)
            let width = (pw - 150) / 2 - 4
            button.frame = NSRect(x: px + 150 + column * (width + 8),
                                  y: y + 24 - row * 30, width: width, height: 26)
            button.bezelStyle = .rounded
            button.identifier = .init(identifier)
            button.toolTip = tip
            content.addSubview(button)
        }
        windowButton("Messages…", "messagesButton", #selector(showMessages(_:)),
                     "Messages woven into the rain", column: 0, row: 0)
        windowButton("Clock…", "clockButton", #selector(showClock(_:)),
                     "A clock made of rain", column: 1, row: 0)
        windowButton("3D…", "volumetricButton", #selector(showVolumetric(_:)),
                     "Rain with depth, and the blur that comes on near the lens",
                     column: 0, row: 1)
        windowButton("Faux 3D…", "layersButton", #selector(showLayers(_:)),
                     "Sheets of rain behind and in front of the main one",
                     column: 1, row: 1)
        windowButton("Screen…", "screenButton", #selector(showScreen(_:)),
                     "The cathode ray tube it is all being shown on",
                     column: 0, row: 2)
        windowButton("Glyph set…", "glyphSetButton", #selector(showGlyphSet(_:)),
                     "What the rain is made of, and how a glyph is drawn",
                     column: 1, row: 2)
        windowButton("Ripples…", "ripplesButton", #selector(showRipples(_:)),
                     "Rings and waves through the rain, on a click or on their own",
                     column: 0, row: 3)
        windowButton("Dive…", "diveButton", #selector(showDive(_:)),
                     "Fly into a glyph, out into a rain of its own",
                     column: 1, row: 3)

        // Four rows now.
        y -= 104

        let backgroundHeading = NSTextField(labelWithString: "Background picture")
        backgroundHeading.frame = NSRect(x: px, y: y, width: pw, height: 18)
        backgroundHeading.font = .boldSystemFont(ofSize: 12)
        content.addSubview(backgroundHeading)
        y -= 30

        let bgLabel = NSTextField(labelWithString: "Source")
        bgLabel.frame = NSRect(x: px, y: y, width: 100, height: 20)
        bgLabel.alignment = .right
        content.addSubview(bgLabel)

        backgroundPopup = NSPopUpButton(frame: NSRect(x: px + 110, y: y - 3,
                                                      width: pw - 110, height: 26))
        backgroundPopup.addItems(withTitles: ConfigureSheet.backgroundSources)
        backgroundPopup.identifier = .init("backgroundPopup")
        backgroundPopup.target = self
        backgroundPopup.action = #selector(controlChanged(_:))
        content.addSubview(backgroundPopup)
        y -= 32

        chooseImageButton = NSButton(title: "Choose Picture…", target: self,
                                     action: #selector(chooseBackgroundImage(_:)))
        chooseImageButton.frame = NSRect(x: px + 110, y: y, width: pw - 110, height: 26)
        chooseImageButton.bezelStyle = .rounded
        chooseImageButton.identifier = .init("chooseImageButton")
        content.addSubview(chooseImageButton)
        y -= 32

        for spec in ConfigureSheet.sliderSpecs where spec.column == .right {
            addSliderRow(spec, at: y, labelX: px, labelWidth: 100,
                         controlX: px + 110, controlWidth: pw - 110, in: content)
            y -= 28
        }

        matchPaletteCheck = NSButton(checkboxWithTitle: "Take the rain's colour from the picture",
                                     target: self, action: #selector(controlChanged(_:)))
        matchPaletteCheck.identifier = .init("matchPaletteCheck")
        matchPaletteCheck.frame = NSRect(x: px + 110, y: y, width: pw - 110, height: 22)
        content.addSubview(matchPaletteCheck)
    }

    private func buildButtons(in content: NSView) {
        buildWallpaperRow(in: content)

        let done = NSButton(title: "Done", target: self, action: #selector(closeSheet(_:)))
        done.frame = NSRect(x: ConfigureSheet.windowWidth - 20 - 100, y: 16,
                            width: 100, height: 30)
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        content.addSubview(done)

        let reset = NSButton(title: "Restore Defaults", target: self,
                             action: #selector(restoreDefaults(_:)))
        reset.frame = NSRect(x: 20, y: 16, width: 150, height: 30)
        reset.bezelStyle = .rounded
        content.addSubview(reset)

        copyLinkButton = NSButton(title: "", target: self, action: #selector(copyAsLink(_:)))
        copyLinkButton.frame = NSRect(x: 366, y: 16, width: 140, height: 30)
        copyLinkButton.bezelStyle = .rounded
        copyLinkButton.identifier = .init("copyLinkButton")
        content.addSubview(copyLinkButton)

        // Two things to copy, and they are not the same thing. A web link is
        // the setting you want to show someone; everything, as it is, is the
        // one that survives the trip between the app and the screensaver,
        // which keep separate settings on the same Mac.
        // Small, and directly above the button rather than beside it: sitting
        // in the row of buttons it read as a third button, and what it belongs
        // to was a guess. Above it, it is plainly that button's setting.
        copyModeToggle = NSSegmentedControl(labels: ConfigureSheet.copyModes,
                                            trackingMode: .selectOne,
                                            target: self,
                                            action: #selector(copyModeChanged(_:)))
        copyModeToggle.controlSize = .small
        copyModeToggle.font = .systemFont(ofSize: 10)
        copyModeToggle.frame = NSRect(x: 366, y: 50, width: 140, height: 18)
        copyModeToggle.identifier = .init("copyModeToggle")
        copyModeToggle.toolTip = ConfigureSheet.copyModeTip
        content.addSubview(copyModeToggle)
        copyModeChanged(self)

        let fullScreen = NSButton(title: "Preview Full Screen", target: self,
                                  action: #selector(showFullScreen(_:)))
        fullScreen.frame = NSRect(x: 186, y: 16, width: 170, height: 30)
        fullScreen.bezelStyle = .rounded
        fullScreen.identifier = .init("fullScreenButton")
        fullScreen.toolTip = "Show these settings full screen. Any key or click exits."
        content.addSubview(fullScreen)
    }

    /// The desktop-wallpaper switch, on the row above the buttons.
    ///
    /// The app only. The screensaver has no business drawing a wallpaper — it
    /// is a screensaver, its host is System Settings, and the windows it would
    /// have to leave behind would outlive the panel that made them. Absent
    /// rather than dimmed, the same rule the background-source popup follows.
    private func buildWallpaperRow(in content: NSView) {
        guard !SaverLifetime.inSaverHost else { return }

        wallpaperCheck = NSButton(checkboxWithTitle: "Use as desktop wallpaper",
                                  target: self, action: #selector(toggleWallpaper(_:)))
        wallpaperCheck.frame = NSRect(x: 20, y: 54, width: 210, height: 22)
        wallpaperCheck.identifier = .init("wallpaperCheck")
        wallpaperCheck.toolTip = "Draw the rain behind your icons, on every display. "
            + "The desktop goes on working — clicks reach it as usual, which is why a "
            + "click cannot make a ripple there."
        content.addSubview(wallpaperCheck)

        // The shortcut, said quietly beside it: the menu bar has the same
        // switch, and someone who finds it here should learn the quick way.
        let shortcut = NSTextField(labelWithString: "⇧⌘D")
        shortcut.frame = NSRect(x: 232, y: 56, width: 60, height: 18)
        shortcut.font = .systemFont(ofSize: 11)
        shortcut.textColor = .tertiaryLabelColor
        content.addSubview(shortcut)
    }

    @objc private func toggleWallpaper(_ sender: Any) {
        // The switch is the wallpaper's own state, not a setting to be stored:
        // if it will not start, the box goes back to where it was rather than
        // claiming something that is not true.
        _ = DesktopWallpaper.toggle()
        reloadWallpaperCheck()
    }

    private func reloadWallpaperCheck() {
        wallpaperCheck?.state = DesktopWallpaper.isRunning ? .on : .off
    }

    @objc private func showFullScreen(_ sender: Any) {
        FullScreenPreview.show()
    }

    @objc private func showLinkFu(_ sender: Any) {
        LinkFuWindow.show()
    }

    @objc private func showDojo(_ sender: Any) {
        LinkDojoWindow.show()
    }

    @objc private func showMessages(_ sender: Any) {
        MessagesWindow.show()
    }

    @objc private func showClock(_ sender: Any) {
        ClockWindow.show()
    }

    @objc private func showVolumetric(_ sender: Any) {
        VolumetricWindow.show()
    }

    @objc private func showLayers(_ sender: Any) {
        LayersWindow.show()
    }

    @objc private func showGlyphSet(_ sender: Any) {
        GlyphSetWindow.show()
    }

    @objc private func showScreen(_ sender: Any) {
        ScreenWindow.show()
    }

    @objc private func showRipples(_ sender: Any) {
        RipplesWindow.show()
    }

    @objc private func showDive(_ sender: Any) {
        DiveWindow.show()
    }

    @objc private func chooseBackgroundImage(_ sender: Any) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Pick a picture for the rain to fall over"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        // Kept next to the settings rather than remembered by path. The
        // installed screensaver runs in a sandbox container and cannot open a
        // file outside it, so a path into Pictures or iCloud Drive is one it
        // will never be allowed to read — and the rain would simply fall over
        // black, with nothing to say why. This is the one moment the file is
        // readable, so this is when the copy is taken.
        guard let kept = BackgroundImage.keep(url, in: Settings.supportDirectory) else {
            let alert = NSAlert()
            alert.messageText = "That picture could not be read"
            alert.informativeText = "\(url.lastPathComponent) could not be opened. If it "
                + "lives on iCloud Drive it may not be downloaded yet — open it in Finder "
                + "once, then choose it again."
            show(alert)
            return
        }
        settings.set("url", kept.path)
        settings.set("background", "file")
        reloadFromSettings()
    }

    /// The two things Copy can put on the clipboard, in the toggle's order.
    static let copyModes = ["Web", "Everything"]

    static let copyModeTip = """
        What Copy puts on the clipboard.

        Web: a rezmason.github.io address that opens the nearest thing to this \
        in a browser. Everything this build added, that the web original has no \
        name for, has to be left out — and you are asked before it is.

        Everything: every setting, in full, with nothing dropped and no address \
        in front of it. This is the one to send between the app and the \
        screensaver — they keep separate settings on the same Mac — or to a \
        friend running this build. Paste it into the box above, or into the Dojo.
        """

    /// Whether Copy is in its raw mode.
    ///
    /// Kept in this side's own preferences rather than in the settings: it is
    /// how you like the button to behave, not part of any configuration, and
    /// putting it in the query string would send it to whoever you copied to.
    private var copiesEverything: Bool {
        get { UserDefaults.standard.bool(forKey: "GlyphOverflowCopiesEverything") }
        set { UserDefaults.standard.set(newValue, forKey: "GlyphOverflowCopiesEverything") }
    }

    @objc private func copyModeChanged(_ sender: Any) {
        if sender as AnyObject === copyModeToggle {
            copiesEverything = copyModeToggle.selectedSegment == 1
        }
        copyModeToggle.selectedSegment = copiesEverything ? 1 : 0
        copyLinkButton.title = copiesEverything ? "Copy Settings" : "Copy as Link"
        copyLinkButton.toolTip = copiesEverything
            ? "Copy every setting, in full, to paste into another copy of this build"
            : "Copy these settings as a rezmason.github.io link, "
                + "to open in a browser or send to someone"
    }

    /// Settings whose value is a path on this Mac.
    ///
    /// They are dropped from a web link already. In a raw copy they travel,
    /// and that is the trouble: a picture chosen in the app is kept in the
    /// app's own support folder, and the screensaver — sandboxed, with a
    /// support folder of its own inside its container — cannot read it. The
    /// settings arrive, the picture does not, and nothing on screen says why.
    static let localPathKeys = ["url", "effectImage", "fontFile"]

    @objc private func copyAsLink(_ sender: Any) {
        copiesEverything ? copyEverything() : copyWebLink()
    }

    private func put(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The copy happens first and the alert offers to change it.
    ///
    /// Asking first would mean a sheet with a completion handler, and these
    /// alerts are deliberately not modal — see `show`. So the button always
    /// does the thing its label says, immediately, and the sheet is a second
    /// chance rather than a gate: ignore it and you still have a good copy.
    private func copyWebLink() {
        let params = settings.parameters
        put(ConfigParams.webLink(from: params))

        let omitted = ConfigParams.omittedFromWebLink(params)
        guard !omitted.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Copied as a link, without \(omitted.count) setting"
            + (omitted.count == 1 ? "" : "s")
        alert.informativeText = omitted.joined(separator: ", ")
            + "\n\nThe web version has no such setting, so a link cannot carry them. "
            + "Copying everything instead gives you the whole configuration — which "
            + "this build reads and a browser does not."
        alert.addButton(withTitle: "Keep the Link")
        alert.addButton(withTitle: "Copy Everything Instead")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.put(Settings.encode(params))
        }
    }

    private func copyEverything() {
        let params = settings.parameters
        put(Settings.encode(params))

        let paths = ConfigureSheet.localPathKeys.filter { params[$0] != nil }
        guard !paths.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Copied, naming a file on this Mac"
        alert.informativeText = paths.joined(separator: ", ")
            + "\n\nThe app and the screensaver each keep their own copy of a chosen "
            + "picture, and the screensaver cannot read the app's. Pasted on the other "
            + "side, or on another Mac, everything else arrives and this does not."
        alert.addButton(withTitle: "Keep It All")
        alert.addButton(withTitle: "Copy Without the File")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            var without = params
            for name in ConfigureSheet.localPathKeys { without.removeValue(forKey: name) }
            self?.put(Settings.encode(without))
        }
    }

    // MARK: - Preview lifecycle

    /// Puts the live preview into its slot. Separate from the rest of the
    /// layout because the preview is the one part that is torn down and built
    /// again — see `prepareToShow`.
    private func buildPreview() {
        guard previewView == nil, let host = previewHost else { return }
        guard let preview = GlyphOverflowView(frame: previewFrame, isPreview: true) else { return }
        preview.autoresizingMask = []
        host.addSubview(preview)
        previewView = preview
    }

    private func startPreview() {
        buildPreview()
        previewView?.startAnimation()
    }

    /// Get the panel ready to be shown, whether for the first time or the
    /// fifth.
    ///
    /// The window itself is built once and handed to the host again each time
    /// it asks. What does *not* survive being put away is the preview: it owns
    /// a Metal renderer and an animation timer, and leaving those running
    /// behind a closed panel is what `teardown` exists to prevent. So the
    /// preview is rebuilt here, and the controls are pulled back into line with
    /// whatever the settings say now — they may have been changed from one of
    /// the other windows, or by a pasted link, while the panel was away.
    func prepareToShow() {
        // While this is up, a running screensaver must not take the clicks and
        // keystrokes aimed at these controls for a dismissal. See SaverLifetime.
        SaverLifetime.settingsPanelIsOpen = true
        reloadFromSettings()
        startPreview()
    }

    /// Called when the sheet closes. Without this the preview's animation
    /// timer and its Metal renderer would outlive the panel, and reopening
    /// settings would stack up another one each time.
    func teardown() {
        SaverLifetime.settingsPanelIsOpen = false
        previewView?.stopAnimation()
        previewView?.removeFromSuperview()
        previewView = nil
    }

    /// Where the preview goes, kept so it can be built again after a teardown.
    private var previewFrame: NSRect = .zero
    private weak var previewHost: NSView?

    // MARK: - Sync

    /// Pulls every control back into line with the saved settings.
    ///
    /// Not private so the panel's tests can change a setting behind its back
    /// and then check that the controls follow — which is how a user arriving
    /// with a pasted link or a preset sees it.
    func reloadFromSettings() {
        let params = settings.parameters
        let config = ConfigParams.build(params).config

        let version = params["version"] ?? "classic"
        versionPopup.selectItem(withTitle:
            ConfigureSheet.versions.contains(version) ? version : "classic")

        introCheck.state = config.skipIntro ? .off : .on

        let source = ConfigureSheet.backgroundSources.contains(config.background)
            ? config.background : "none"
        backgroundPopup.selectItem(withTitle: source)
        chooseImageButton.isEnabled = source == "file"
        matchPaletteCheck.state = config.paletteFromBackground ? .on : .off
        setInUse(matchPaletteCheck, source != "none")

        for spec in ConfigureSheet.sliderSpecs {
            let value = spec.read(config)
            sliders[spec.key]?.doubleValue = value
            sliderValueLabels[spec.key]?.stringValue = format(value, decimals: spec.decimals)

            // Mark rows the user has explicitly set.
            markOverridden(spec.key, settings.isOverridden(spec.key))
        }

        // The main rain's colour reaches the picture only through the palette,
        // and its hue only once there is some of it. Dimmed, never disabled.
        let tintReaches = config.effectColoursByPalette
        for (key, inUse) in [("mainTint", tintReaches),
                             ("mainTintHue", tintReaches && config.mainTint > 0)] {
            let alpha = inUse ? 1 : FormLayout.dimmed
            sliders[key]?.alphaValue = alpha
            sliderValueLabels[key]?.alphaValue = alpha
            sliderTitleLabels[key]?.alphaValue = alpha
        }

        cursorWell.color = nsColor(config.cursorColor)
        glintWell.color = nsColor(config.glintColor)
        rebuildPaletteWells(config.palette)

        markColourOverridden(cursorResetButton, cursorGlintLabel,
                             settings.isOverridden(anyOf: ConfigureSheet.cursorKeys)
                                || settings.isOverridden(anyOf: ConfigureSheet.glintKeys))
        glintResetButton.isHidden =
            !settings.isOverridden(anyOf: ConfigureSheet.glintKeys)
        cursorResetButton.isHidden =
            !settings.isOverridden(anyOf: ConfigureSheet.cursorKeys)
        markColourOverridden(paletteResetButton, paletteLabel,
                             settings.isOverridden(anyOf: ConfigureSheet.paletteKeys))

        // Deliberately not filled in: the box is a way in, not a display, and
        // its own comment has said so since the day it stopped replacing the
        // whole set. Showing every setting no control owns put a screenful of
        // names into a one-line field nobody could read, and pressing Return
        // re-submitted the lot — including any this build has since retired,
        // which is how a long-dead focal-plane setting kept being reported as
        // not a setting. Copy, in its second mode, is where the whole
        // configuration can be read.
        extraField.stringValue = ""

        reloadPresetPopup()
        reloadWallpaperCheck()

    }

    /// The preset the settings came from stays selected after they are edited,
    /// with the edit said out loud rather than the popup quietly snapping back
    /// to "\u2014". It is what every reset button on the page now measures
    /// against, so it has to be visible: otherwise nothing on screen says what
    /// a reset would reset to.
    private func reloadPresetPopup() {
        presetPopup.removeAllItems()
        presetPopup.addItem(withTitle: "—")
        for name in settings.presetNames {
            presetPopup.addItem(withTitle:
                name == settings.basePreset && settings.basePresetEdited
                    ? "\(name) (edited)" : name)
        }
        if let base = settings.basePreset {
            presetPopup.selectItem(at: max(0, settings.presetNames.firstIndex(of: base)
                                              .map { $0 + 1 } ?? 0))
        } else if let match = settings.matchingPresetName {
            presetPopup.selectItem(withTitle: match)
        } else {
            presetPopup.selectItem(at: 0)
        }
    }

    /// The preset a popup row stands for, with any "(edited)" taken back off.
    private func presetName(at index: Int) -> String? {
        guard index > 0, index - 1 < settings.presetNames.count else { return nil }
        return settings.presetNames[index - 1]
    }

    /// The palette is a ramp with a variable number of stops, so the wells are
    /// rebuilt whenever the version changes. Editing a well keeps that stop's
    /// position and changes only its colour.
    private func rebuildPaletteWells(_ palette: [PaletteEntry]) {
        paletteRow.subviews.forEach { $0.removeFromSuperview() }
        paletteWells.removeAll()

        let count = min(palette.count, 6)
        guard count > 0 else { return }
        let spacing: CGFloat = 4
        let width = min(CGFloat(44),
                        (paletteRow.bounds.width - spacing * CGFloat(count - 1)) / CGFloat(count))

        for i in 0..<count {
            let well = NSColorWell(frame: NSRect(x: CGFloat(i) * (width + spacing), y: 0,
                                                 width: width, height: 24))
            well.color = nsColor(palette[i].color)
            well.target = self
            well.action = #selector(paletteColorChanged(_:))
            well.identifier = NSUserInterfaceItemIdentifier("palette-\(i)")
            paletteRow.addSubview(well)
            paletteWells.append(well)
        }
    }

    private func nsColor(_ c: MatrixColor) -> NSColor {
        NSColor(srgbRed: CGFloat(max(0, min(1, c.r))),
                green: CGFloat(max(0, min(1, c.g))),
                blue: CGFloat(max(0, min(1, c.b))), alpha: 1)
    }

    private func components(_ color: NSColor) -> (Double, Double, Double) {
        let c = color.usingColorSpace(.sRGB) ?? color
        return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
    }

    private func format(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }

    // MARK: - Actions

    @objc private func controlChanged(_ sender: NSControl) {
        if sender == versionPopup {
            settings.set("version", versionPopup.titleOfSelectedItem)

        } else if sender == introCheck {
            settings.set("skipIntro", introCheck.state == .on ? "false" : "true")
        } else if sender == backgroundPopup {
            let source = backgroundPopup.titleOfSelectedItem ?? "none"
            settings.set("background", source == "none" ? nil : source)
        } else if sender == matchPaletteCheck {
            settings.set("paletteFromBackground",
                         matchPaletteCheck.state == .on ? "true" : "false")
        }
        reloadFromSettings()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        guard let key = sender.identifier?.rawValue,
              let spec = ConfigureSheet.sliderSpecs.first(where: { $0.key == key }) else { return }
        let value = sender.doubleValue
        settings.set(key, spec.toStored(value))
        sliderValueLabels[key]?.stringValue = format(value, decimals: spec.decimals)
        markOverridden(key, true)
    }

    /// A typed value. Stored exactly as entered (subject to parsing), so it
    /// may sit outside the slider's range; the slider then just pins to its
    /// end while the field keeps showing the real number.
    @objc private func valueFieldChanged(_ sender: NSTextField) {
        guard let key = sender.identifier?.rawValue.replacingOccurrences(of: "value-", with: ""),
              let spec = ConfigureSheet.sliderSpecs.first(where: { $0.key == key }) else { return }

        guard let typed = ConfigParams.jsParseFloat(sender.stringValue) else {
            // Unparseable: put the current value back rather than storing junk.
            let current = spec.read(ConfigParams.build(settings.parameters).config)
            sender.stringValue = format(current, decimals: spec.decimals)
            return
        }

        settings.set(key, spec.toStored(typed))
        sliders[key]?.doubleValue = typed          // NSSlider pins to its range
        sender.stringValue = format(typed, decimals: spec.decimals)
        markOverridden(key, true)
    }

    /// The colour rows, which have one label between two wells in the cursor
    /// and glint case — so the label is marked when either has moved, and each
    /// well keeps its own button.
    private func markColourOverridden(_ button: NSButton, _ label: NSTextField,
                                      _ overridden: Bool) {
        button.isHidden = !overridden
        label.textColor = overridden ? .controlAccentColor : .labelColor
        label.font = overridden
            ? .boldSystemFont(ofSize: NSFont.systemFontSize)
            : .systemFont(ofSize: NSFont.systemFontSize)
    }

    private func markOverridden(_ key: String, _ overridden: Bool) {
        sliderResetButtons[key]?.isHidden = !overridden
        sliderTitleLabels[key]?.textColor = overridden ? .controlAccentColor : .labelColor
        sliderTitleLabels[key]?.font = overridden
            ? .boldSystemFont(ofSize: NSFont.systemFontSize)
            : .systemFont(ofSize: NSFont.systemFontSize)
    }

    @objc private func resetCursor(_ sender: Any) {
        settings.reset(anyOf: ConfigureSheet.cursorKeys)
        reloadFromSettings()
    }

    @objc private func resetGlint(_ sender: Any) {
        settings.reset(anyOf: ConfigureSheet.glintKeys)
        reloadFromSettings()
    }

    @objc private func resetPalette(_ sender: Any) {
        settings.reset(anyOf: ConfigureSheet.paletteKeys)
        reloadFromSettings()
    }

    @objc private func resetSlider(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        settings.reset(key)
        reloadFromSettings()
    }

    @objc private func cursorColorChanged(_ sender: NSColorWell) {
        let (r, g, b) = components(sender.color)
        settings.set("cursorRGB", "\(r),\(g),\(b)")
    }

    @objc private func glintColorChanged(_ sender: NSColorWell) {
        let (r, g, b) = components(sender.color)
        settings.set("glintRGB", "\(r),\(g),\(b)")
    }

    @objc private func paletteColorChanged(_ sender: NSColorWell) {
        // Keep every stop's position; replace only the colours.
        let stops = ConfigParams.build(settings.parameters).config.palette
        var flat: [String] = []
        for (i, stop) in stops.enumerated() {
            let color = i < paletteWells.count ? components(paletteWells[i].color)
                                               : (stop.color.r, stop.color.g, stop.color.b)
            flat.append(contentsOf: ["\(color.0)", "\(color.1)", "\(color.2)", "\(stop.at)"])
        }
        settings.set("palette", flat.joined(separator: ","))
    }

    @objc private func linkPasted(_ sender: NSTextField) {
        let text = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let parsed = ConfigParams.parameters(from: text)
        guard !parsed.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "Nothing recognised in that"
            alert.informativeText = "A link looks like "
                + "rezmason.github.io/matrix/?version=nightmare&fallSpeed=0.2 — or paste "
                + "just the settings part."
            show(alert)
            return
        }
        settings.parameters = parsed
        sender.stringValue = ""
        reloadFromSettings()

        let unknown = ConfigParams.build(parsed).unknown
        if !unknown.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Applied, ignoring \(unknown.count) unknown name"
                + (unknown.count == 1 ? "" : "s")
            alert.informativeText = unknown.sorted().joined(separator: ", ")
                + "\n\nLink-Fu lists every name there is."
            show(alert)
        }
    }

    @objc private func extraChanged(_ sender: NSTextField) {
        let typed = ConfigParams.parameters(from: sender.stringValue)
        sender.stringValue = ""
        guard !typed.isEmpty else { return }
        var params = settings.parameters
        for (name, value) in typed { params[name] = value }
        settings.parameters = params
        reloadFromSettings()

        // Say so when a name means nothing, rather than storing it silently and
        // leaving someone to wonder why the rain did not change.
        let unknown = ConfigParams.build(typed).unknown
        if !unknown.isEmpty {
            let alert = NSAlert()
            alert.messageText = unknown.count == 1
                ? "\(unknown[0]) is not a setting"
                : "\(unknown.count) of those are not settings"
            alert.informativeText = unknown.joined(separator: ", ")
                + "\n\nLink-Fu lists every name there is."
            show(alert)
        }
    }

    // MARK: - Presets

    @objc private func presetSelected(_ sender: NSPopUpButton) {
        // The first row is "—", which means "these settings are nobody's
        // preset": it drops the baseline, so resets go back to the version's
        // values, and leaves the settings themselves exactly as they are.
        guard let name = presetName(at: sender.indexOfSelectedItem) else {
            settings.basePreset = nil
            reloadFromSettings()
            return
        }
        settings.applyPreset(named: name)
        reloadFromSettings()
    }

    @objc private func savePreset(_ sender: Any) {
        let alert = NSAlert()
        alert.messageText = "Save these settings as a preset"
        alert.informativeText = "Give it a name you'll recognise."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = settings.basePreset
            ?? settings.matchingPresetName
            ?? settings.parameters["version"]
            ?? "My Matrix"
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        settings.savePreset(named: field.stringValue)
        reloadPresetPopup()
    }

    @objc private func deletePreset(_ sender: Any) {
        guard let name = presetName(at: presetPopup.indexOfSelectedItem) else { return }
        settings.deletePreset(named: name)
        reloadPresetPopup()
    }

    /// Attached to the panel, never run modally.
    ///
    /// `runModal` blocks the caller until someone dismisses it, and the panel
    /// test fires these same actions with no window on screen — so a modal
    /// alert there waits for a click that can never come. A sheet on a window
    /// nobody is showing simply never appears, and the code carries on.
    private func show(_ alert: NSAlert) {
        alert.beginSheetModal(for: window, completionHandler: nil)
    }

    @objc private func restoreDefaults(_ sender: Any) {
        settings.restoreDefaults()
        reloadFromSettings()
    }

    @objc private func closeSheet(_ sender: Any) {
        teardown()
        // Presented as a sheet by the screensaver host, but standalone in the
        // preview harness — handle both rather than assuming.
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            // Only the preview harness runs this modally. In the app it is an
            // ordinary window, and stopping a session that was never started
            // is a complaint in the log for nothing.
            if NSApp.modalWindow === window { NSApp.stopModal() }
            window.orderOut(nil)
        }
    }
}
