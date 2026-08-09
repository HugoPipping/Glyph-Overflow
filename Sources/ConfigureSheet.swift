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
    // Grew by one slider row when the ripple speed control arrived; the
    // layout test catches the overlap if this stops being enough.
    private static let windowHeight: CGFloat = 948
    private static let leftMargin: CGFloat = 20
    private static let labelWidth: CGFloat = 150
    private static let controlX: CGFloat = 180
    private static let controlWidth: CGFloat = 230
    private static let previewX: CGFloat = 450
    private static let previewWidth: CGFloat = 350

    private var versionPopup: NSPopUpButton!
    private var fontPopup: NSPopUpButton!
    private var customFontPopup: NSPopUpButton!
    private var glyphsField: NSTextField!
    private var glyphsResetButton: NSButton!
    private var clickRippleCheck: NSButton!
    private var clickAtPointerCheck: NSButton!
    private var effectPopup: NSPopUpButton!
    private var rotationPopup: NSPopUpButton!
    private var introCheck: NSButton!
    private var blankGlyphCheck: NSButton!
    private var glyphFlipCheck: NSButton!
    private var linkField: NSTextField!
    private var extraField: NSTextField!
    private var summaryLabel: NSTextField!

    private var cursorWell: NSColorWell!
    private var glintWell: NSColorWell!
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
        SliderSpec(key: "fallSpeed", title: "Fall speed", min: 0, max: 2, decimals: 2,
                   read: { $0.fallSpeed }, group: "The rain",
                   tip: "How fast a drop travels down its column. 0 stops the rain where "
                      + "it is; the glyphs go on changing."),
        SliderSpec(key: "cycleSpeed", title: "Glyph cycling", min: 0, max: 0.5, decimals: 3,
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
        // hide the banding in the palette's gradients. At anything past a tenth
        // it is plainly film grain, which is what the label says it is.
        SliderSpec(key: "ditherMagnitude", title: "Film grain", min: 0, max: 1, decimals: 2,
                   read: { $0.ditherMagnitude }, group: "Light",
                   tip: "Fine noise over the whole picture. It is there to hide the "
                      + "banding in a smooth palette, and past a tenth it reads as grain. "
                      + "Not the tube's static, which is in the Screen window."),

        SliderSpec(key: "resolution", title: "Render scale", min: 0.25, max: 2, decimals: 2,
                   read: { $0.resolution }, group: "Drawing",
                   tip: "How large the rain is drawn before it is scaled to the screen. "
                      + "Below 1 is softer and cheaper — the lever to pull on an old "
                      + "machine. Above 1 costs more and buys very little."),

        SliderSpec(key: "clickRippleSpeed", title: "Ripple speed", min: 0.1, max: 5, decimals: 2,
                   read: { $0.clickRippleSpeed }, group: "Clicking",
                   tip: "How fast the ring travels outward from the click."),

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

    /// The bundled atlases, plus `custom` — which is not an atlas at all but
    /// an instruction to build one from an installed typeface. It sits in the
    /// same list because that is where someone looks for it.
    private static let fonts = [
        "matrixcode", "resurrections", "megacity", "gothic", "coptic",
        "huberfishA", "huberfishD", "gtarg_alientext", "gtarg_tenretniolleh",
        "neomatrixology", Fonts.customName,
    ]

    /// Offered first when a custom glyph set is switched on and no font has
    /// been chosen yet. Monospaced, present on every Mac, and legible small —
    /// which is what rain asks of a typeface.
    private static let preferredCustomFonts = ["Menlo", "Courier New", "Helvetica"]

    private static let effects = [
        "palette", "plain", "stripes", "pride", "trans", "image", "mirror", "none",
    ]

    private static let rotations = ["0", "90", "180", "270"]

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
        Set(["version", "font", "effect", "volumetric", "skipIntro", "skipBlankGlyphs",
             "glyphRotation", "glyphFlip", "fontFamily", "fontFile", "glyphs",
             "clickRipples", "clickRipplesAtPointer", "clickRippleSpeed",
             "background", "paletteFromBackground", "url",
             "cursorRGB", "cursorColor", "cursorHSL",
             "glintRGB", "glintColor", "glintHSL",
             "palette", "paletteRGB", "paletteHSL"]
            + sliderSpecs.map(\.key))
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
    }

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
        fontPopup = popup("Glyph set", ConfigureSheet.fonts, extraFirst: "Use version's default")

        // Custom glyph sets. Both rows stay in place and grey out when the
        // glyph set is one of the bundled atlases — hiding them would make the
        // whole column jump every time the popup above changes.
        customFontPopup = popup("Font", FontOutlines.installedFamilies())
        customFontPopup.identifier = .init("customFontPopup")
        customFontPopup.toolTip = "Any installed typeface. The atlas is built once "
            + "and kept, so switching back to it later is instant."

        let charactersLabel = addLabel("Characters", at: y, to: content)
        glyphsField = NSTextField(frame: NSRect(x: cx, y: y - 3, width: cw - 66, height: 24))
        rowLabels[ObjectIdentifier(glyphsField)] = charactersLabel
        glyphsField.identifier = .init("glyphsField")
        glyphsField.target = self
        glyphsField.action = #selector(controlChanged(_:))
        glyphsField.placeholderString = "A–Z a–z 0–9"
        glyphsField.toolTip = "The characters the rain is made of. Repeats are ignored, "
            + "and anything the font cannot draw is left out."
        content.addSubview(glyphsField)

        glyphsResetButton = NSButton(title: "Reset", target: self,
                                     action: #selector(resetGlyphs(_:)))
        glyphsResetButton.frame = NSRect(x: cx + cw - 60, y: y - 4, width: 60, height: 26)
        glyphsResetButton.bezelStyle = .rounded
        glyphsResetButton.controlSize = .small
        glyphsResetButton.identifier = .init("glyphsResetButton")
        content.addSubview(glyphsResetButton)
        y -= 32

        effectPopup = popup("Effect", ConfigureSheet.effects)
        rotationPopup = popup("Glyph rotation", ConfigureSheet.rotations)

        // Stable identifiers, so the panel's own code and its tests can find
        // controls by name rather than by position in the view tree.
        versionPopup.identifier = .init("versionPopup")
        fontPopup.identifier = .init("fontPopup")
        effectPopup.identifier = .init("effectPopup")
        rotationPopup.identifier = .init("rotationPopup")

        introCheck = NSButton(checkboxWithTitle: "Intro sweep",
                              target: self, action: #selector(controlChanged(_:)))
        introCheck.identifier = .init("introCheck")
        introCheck.frame = NSRect(x: cx, y: y, width: 130, height: 22)
        content.addSubview(introCheck)

        glyphFlipCheck = NSButton(checkboxWithTitle: "Mirror glyphs",
                                  target: self, action: #selector(controlChanged(_:)))
        glyphFlipCheck.identifier = .init("glyphFlipCheck")
        glyphFlipCheck.toolTip = "Every glyph drawn back to front, which is how the rain "
            + "reads in the film — from behind the screen. The original has it too."
        glyphFlipCheck.frame = NSRect(x: cx + 135, y: y, width: 115, height: 22)
        content.addSubview(glyphFlipCheck)
        y -= 24

        blankGlyphCheck = NSButton(checkboxWithTitle: "Skip blank glyphs",
                                   target: self, action: #selector(controlChanged(_:)))
        blankGlyphCheck.identifier = .init("blankGlyphCheck")
        blankGlyphCheck.toolTip = "Two fonts contain a blank cell. The original draws it, "
            + "leaving occasional holes in the rain; turn this off to match it."
        blankGlyphCheck.frame = NSRect(x: cx, y: y, width: 230, height: 22)
        content.addSubview(blankGlyphCheck)
        y -= 24

        // Sliders, each with a value readout and a reset button that only
        // lights up when that setting is explicitly overridden — under the
        // heading its group names. The heading is drawn when the group changes,
        // so the order of `sliderSpecs` is the order of the page.
        var currentGroup = ""
        for spec in ConfigureSheet.sliderSpecs where spec.column == .left {
            if spec.group != currentGroup {
                currentGroup = spec.group
                y -= 8
                addHeading(spec.group, at: y, to: content)
                y -= 22
                // The two ripple checkboxes belong with the speed they govern,
                // rather than up among the glyph-set switches where they used
                // to sit. The note says the thing worth knowing about all
                // three: a click never reaches the screensaver, because a
                // click is what dismisses it.
                if spec.group == "Clicking" { addClickChecks(at: &y, in: content) }
            }
            addSliderRow(spec, at: y, labelX: ConfigureSheet.leftMargin,
                         labelWidth: ConfigureSheet.labelWidth,
                         controlX: cx, controlWidth: cw, in: content)
            y -= 26
        }

        y -= 6
        buildRestOfLeftColumn(in: content, startingAt: &y)
    }

    private func addHeading(_ text: String, at y: CGFloat, to parent: NSView) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        label.frame = NSRect(x: ConfigureSheet.leftMargin, y: y, width: 300, height: 20)
        parent.addSubview(label)
    }

    private func addNote(_ text: String, at y: CGFloat, to parent: NSView) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .tertiaryLabelColor
        label.frame = NSRect(x: ConfigureSheet.leftMargin, y: y, width: 400, height: 14)
        parent.addSubview(label)
    }

    private func addClickChecks(at y: inout CGFloat, in content: NSView) {
        let cx = ConfigureSheet.controlX
        addNote("A click never reaches the screensaver — one dismisses it. This is for "
                + "the app and the full screen view.", at: y + 4, to: content)
        y -= 18

        clickRippleCheck = NSButton(checkboxWithTitle: "Ripple on click",
                                    target: self, action: #selector(controlChanged(_:)))
        clickRippleCheck.identifier = .init("clickRippleCheck")
        clickRippleCheck.toolTip = "Clicking sends a ripple through the rain. In the full "
            + "screen view a double click goes full screen and back."
        clickRippleCheck.frame = NSRect(x: cx, y: y, width: 140, height: 22)
        content.addSubview(clickRippleCheck)

        clickAtPointerCheck = NSButton(checkboxWithTitle: "at the pointer",
                                       target: self, action: #selector(controlChanged(_:)))
        clickAtPointerCheck.identifier = .init("clickAtPointerCheck")
        clickAtPointerCheck.toolTip = "Start the ripple where the pointer is. With this off, "
            + "each click starts somewhere new at random."
        clickAtPointerCheck.frame = NSRect(x: cx + 145, y: y, width: 130, height: 22)
        content.addSubview(clickAtPointerCheck)
        y -= 26
    }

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
            reset.toolTip = "Reset to the version's value"
            reset.target = self
            reset.action = #selector(resetSlider(_:))
            reset.identifier = NSUserInterfaceItemIdentifier(spec.key)
            content.addSubview(reset)
            sliderResetButtons[spec.key] = reset
        }
    }

    private func buildRestOfLeftColumn(in content: NSView, startingAt y: inout CGFloat) {
        let cx = ConfigureSheet.controlX
        let cw = ConfigureSheet.controlWidth

        // Colour wells
        _ = addLabel("Cursor / glint", at: y, to: content)
        cursorWell = NSColorWell(frame: NSRect(x: cx, y: y - 2, width: 44, height: 24))
        cursorWell.target = self
        cursorWell.action = #selector(cursorColorChanged(_:))
        cursorWell.identifier = .init("cursorWell")
        content.addSubview(cursorWell)

        glintWell = NSColorWell(frame: NSRect(x: cx + 52, y: y - 2, width: 44, height: 24))
        glintWell.target = self
        glintWell.action = #selector(glintColorChanged(_:))
        glintWell.identifier = .init("glintWell")
        content.addSubview(glintWell)
        y -= 32

        _ = addLabel("Palette", at: y, to: content)
        paletteRow = NSView(frame: NSRect(x: cx, y: y - 2, width: cw, height: 24))
        content.addSubview(paletteRow)
        y -= 34

        // Link fu
        _ = addLabel("Paste a matrix link", at: y, to: content)
        linkField = NSTextField(frame: NSRect(x: cx, y: y - 3, width: cw, height: 24))
        linkField.placeholderString = "rezmason.github.io/matrix/?version=…"
        linkField.target = self
        linkField.action = #selector(linkPasted(_:))
        linkField.identifier = .init("linkField")
        content.addSubview(linkField)
        y -= 22

        let hint = NSTextField(labelWithString: "Press Return to apply every setting in the link.")
        hint.frame = NSRect(x: cx, y: y, width: cw, height: 16)
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .tertiaryLabelColor
        content.addSubview(hint)
        y -= 28

        _ = addLabel("Extra parameters", at: y, to: content)
        extraField = NSTextField(frame: NSRect(x: cx, y: y - 3, width: cw, height: 24))
        extraField.placeholderString = "ditherMagnitude=0.1"
        extraField.target = self
        extraField.action = #selector(extraChanged(_:))
        extraField.identifier = .init("extraField")
        content.addSubview(extraField)
        y -= 30

        summaryLabel = NSTextField(labelWithString: "")
        summaryLabel.frame = NSRect(x: ConfigureSheet.leftMargin, y: y,
                                    width: 390, height: 16)
        summaryLabel.font = .monospacedSystemFont(ofSize: 9, weight: .regular)
        summaryLabel.textColor = .tertiaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingMiddle
        content.addSubview(summaryLabel)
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

        // Three rows now, not two.
        y -= 74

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

        let copyLink = NSButton(title: "Copy as Link", target: self,
                                action: #selector(copyAsLink(_:)))
        copyLink.frame = NSRect(x: 366, y: 16, width: 140, height: 30)
        copyLink.bezelStyle = .rounded
        copyLink.identifier = .init("copyLinkButton")
        copyLink.toolTip = "Copy these settings as a rezmason.github.io link, "
            + "to open in a browser or send to someone"
        content.addSubview(copyLink)

        let fullScreen = NSButton(title: "Preview Full Screen", target: self,
                                  action: #selector(showFullScreen(_:)))
        fullScreen.frame = NSRect(x: 186, y: 16, width: 170, height: 30)
        fullScreen.bezelStyle = .rounded
        fullScreen.identifier = .init("fullScreenButton")
        fullScreen.toolTip = "Show these settings full screen. Any key or click exits."
        content.addSubview(fullScreen)
    }

    @objc private func showFullScreen(_ sender: Any) {
        FullScreenPreview.show()
    }

    @objc private func showLinkFu(_ sender: Any) {
        LinkFuWindow.show()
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

    @objc private func showScreen(_ sender: Any) {
        ScreenWindow.show()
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
            alert.runModal()
            return
        }
        settings.set("url", kept.path)
        settings.set("background", "file")
        reloadFromSettings()
    }

    @objc private func copyAsLink(_ sender: Any) {
        let params = settings.parameters
        let link = ConfigParams.webLink(from: params)

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)

        // Say what could not travel, rather than handing over a link that
        // quietly does less than the settings it came from.
        let omitted = ConfigParams.omittedFromWebLink(params)
        summaryLabel.stringValue = omitted.isEmpty
            ? "Copied: \(link)"
            : "Copied — \(omitted.joined(separator: ", ")) left out, the web version has no such setting"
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

        if let font = params["font"], ConfigureSheet.fonts.contains(font) {
            fontPopup.selectItem(withTitle: font)
        } else {
            fontPopup.selectItem(at: 0)
        }

        let isCustom = params["font"] == Fonts.customName
        if let family = config.customFontName,
           customFontPopup.itemTitles.contains(family) {
            customFontPopup.selectItem(withTitle: family)
        } else if let fallback = defaultCustomFont() {
            customFontPopup.selectItem(withTitle: fallback)
        }
        glyphsField.stringValue = config.customGlyphs
        glyphsField.placeholderString = String(CustomGlyphSet.defaultCharacters.prefix(28)) + "…"
        // Dimmed rather than switched off — see ScreenWindow's note. A typeface
        // and a set of characters chosen before the glyph set is switched to
        // custom are kept and used the moment it is. The reset *button* stays
        // disabled: it is an action, not a setting, and there is nothing for it
        // to undo.
        setInUse(customFontPopup, isCustom)
        setInUse(glyphsField, isCustom)
        glyphsResetButton.isEnabled = isCustom && !config.customGlyphs.isEmpty

        effectPopup.selectItem(withTitle:
            ConfigureSheet.effects.contains(config.effect) ? config.effect : "palette")

        let rotation = String(Int(config.glyphRotation.rounded()))
        rotationPopup.selectItem(withTitle:
            ConfigureSheet.rotations.contains(rotation) ? rotation : "0")

        introCheck.state = config.skipIntro ? .off : .on
        blankGlyphCheck.state = config.skipBlankGlyphs ? .on : .off
        glyphFlipCheck.state = config.glyphFlip ? .on : .off
        clickRippleCheck.state = config.clickRipples ? .on : .off
        clickAtPointerCheck.state = config.clickRipplesAtPointer ? .on : .off
        setInUse(clickAtPointerCheck, config.clickRipples)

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
            markOverridden(spec.key, params[spec.key] != nil)
        }

        cursorWell.color = nsColor(config.cursorColor)
        glintWell.color = nsColor(config.glintColor)
        rebuildPaletteWells(config.palette)

        let extras = params.filter { !ConfigureSheet.handledKeys.contains($0.key) }
        extraField.stringValue = Settings.encode(extras)

        reloadPresetPopup()

        summaryLabel.stringValue = settings.queryString.isEmpty
            ? "(default settings)"
            : settings.queryString
    }

    private func reloadPresetPopup() {
        presetPopup.removeAllItems()
        presetPopup.addItem(withTitle: "—")
        presetPopup.addItems(withTitles: settings.presetNames)
        if let match = settings.matchingPresetName {
            presetPopup.selectItem(withTitle: match)
        } else {
            presetPopup.selectItem(at: 0)
        }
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
        } else if sender == fontPopup {
            let chosen = fontPopup.indexOfSelectedItem == 0 ? nil : fontPopup.titleOfSelectedItem
            settings.set("font", chosen)
            // Choosing "custom" with no typeface behind it would leave the
            // rain on the default atlas with no hint as to why, so a font is
            // filled in the moment it is switched on.
            if chosen == Fonts.customName, settings.value("fontFamily") == nil {
                settings.set("fontFamily", customFontPopup.titleOfSelectedItem
                             ?? defaultCustomFont())
            }
        } else if sender == customFontPopup {
            settings.set("fontFamily", customFontPopup.titleOfSelectedItem)
        } else if sender == glyphsField {
            let text = glyphsField.stringValue
            settings.set("glyphs", text.isEmpty ? nil : text)
        } else if sender == effectPopup {
            settings.set("effect", effectPopup.titleOfSelectedItem)
        } else if sender == rotationPopup {
            let value = rotationPopup.titleOfSelectedItem
            settings.set("glyphRotation", value == "0" ? nil : value)
        } else if sender == introCheck {
            settings.set("skipIntro", introCheck.state == .on ? "false" : "true")
        } else if sender == blankGlyphCheck {
            settings.set("skipBlankGlyphs", blankGlyphCheck.state == .on ? "true" : "false")
        } else if sender == glyphFlipCheck {
            settings.set("glyphFlip", glyphFlipCheck.state == .on ? "true" : nil)
        } else if sender == clickRippleCheck {
            settings.set("clickRipples", clickRippleCheck.state == .on ? "true" : nil)
        } else if sender == clickAtPointerCheck {
            settings.set("clickRipplesAtPointer",
                         clickAtPointerCheck.state == .on ? nil : "false")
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
        summaryLabel.stringValue = settings.queryString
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
        summaryLabel.stringValue = settings.queryString
    }

    private func markOverridden(_ key: String, _ overridden: Bool) {
        sliderResetButtons[key]?.isHidden = !overridden
        sliderTitleLabels[key]?.textColor = overridden ? .controlAccentColor : .labelColor
        sliderTitleLabels[key]?.font = overridden
            ? .boldSystemFont(ofSize: NSFont.systemFontSize)
            : .systemFont(ofSize: NSFont.systemFontSize)
    }

    @objc private func resetSlider(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        settings.set(key, nil)
        reloadFromSettings()
    }

    @objc private func cursorColorChanged(_ sender: NSColorWell) {
        let (r, g, b) = components(sender.color)
        settings.set("cursorRGB", "\(r),\(g),\(b)")
        summaryLabel.stringValue = settings.queryString
    }

    @objc private func glintColorChanged(_ sender: NSColorWell) {
        let (r, g, b) = components(sender.color)
        settings.set("glintRGB", "\(r),\(g),\(b)")
        summaryLabel.stringValue = settings.queryString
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
        summaryLabel.stringValue = settings.queryString
    }

    @objc private func linkPasted(_ sender: NSTextField) {
        let text = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let parsed = ConfigParams.parameters(from: text)
        guard !parsed.isEmpty else {
            summaryLabel.stringValue = "nothing recognised in that link"
            return
        }
        settings.parameters = parsed
        sender.stringValue = ""
        reloadFromSettings()

        let unknown = ConfigParams.build(parsed).unknown
        if !unknown.isEmpty {
            summaryLabel.stringValue =
                "applied; ignored unknown: \(unknown.sorted().joined(separator: ", "))"
        }
    }

    @objc private func extraChanged(_ sender: NSTextField) {
        var params = settings.parameters.filter { ConfigureSheet.handledKeys.contains($0.key) }
        for (name, value) in ConfigParams.parameters(from: sender.stringValue) {
            params[name] = value
        }
        settings.parameters = params
        reloadFromSettings()
    }

    // MARK: - Presets

    @objc private func presetSelected(_ sender: NSPopUpButton) {
        guard sender.indexOfSelectedItem > 0,
              let name = sender.titleOfSelectedItem else { return }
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
        field.stringValue = settings.matchingPresetName
            ?? settings.parameters["version"]
            ?? "My Matrix"
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        settings.savePreset(named: field.stringValue)
        reloadPresetPopup()
    }

    @objc private func deletePreset(_ sender: Any) {
        guard presetPopup.indexOfSelectedItem > 0,
              let name = presetPopup.titleOfSelectedItem else { return }
        settings.deletePreset(named: name)
        reloadPresetPopup()
    }

    /// Back to the built-in alphabet, which is what an empty setting means.
    @objc private func resetGlyphs(_ sender: Any) {
        settings.set("glyphs", nil)
        reloadFromSettings()
    }

    /// The first of the preferred faces that is actually installed, falling
    /// back to whatever the popup lists first.
    private func defaultCustomFont() -> String? {
        let installed = Set(customFontPopup.itemTitles)
        return ConfigureSheet.preferredCustomFonts.first { installed.contains($0) }
            ?? customFontPopup.itemTitles.first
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
