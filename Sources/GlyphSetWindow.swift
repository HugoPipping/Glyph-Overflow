import AppKit
import UniformTypeIdentifiers

/// What the rain is made of, in a window of its own.
///
/// The glyph set, how a glyph is drawn, and — when the set is generated from an
/// installed typeface rather than one of the bundled atlases — which characters
/// go into it. All of this used to sit at the top of the main page, where four
/// popups and a text field pushed everything else down and only two of them
/// meant anything unless a custom set was chosen.
final class GlyphSetWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {

    let window: NSWindow
    private static var current: GlyphSetWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var fontPopup: NSPopUpButton!
    private var effectPopup: NSPopUpButton!
    private var effectPictureButton: NSButton!
    private var effectPictureName: NSTextField!
    private var rotationPopup: NSPopUpButton!
    private var flipCheck: NSButton!
    private var blankCheck: NSButton!

    private var familyPopup: NSPopUpButton!
    private var boldCheck: NSButton!
    private var letterSizeSlider: ValueSlider!
    private var glyphsView: NSTextView!
    private var coverageNote: NSTextField!
    private var browseButton: NSButton!
    private var paletteButton: NSButton!
    private var resetButton: NSButton!
    private var setsPopup: NSPopUpButton!
    private var saveSetButton: NSButton!
    private var deleteSetButton: NSButton!

    /// Saved character sets ride on the same prefixed-preset machinery the
    /// Screen window's looks do. The prefix matches exactly one setting —
    /// `glyphs` — because "glyphBold" and the rest start with "glyph" and not
    /// "glyphs", which is a happier accident than it deserves to be.
    private static let setsPrefix = "glyphs"
    private static let noSetItem = "(none)"

    private var browser: GlyphBrowserWindow?

    /// The bundled atlases, plus `custom` — which is not an atlas at all but an
    /// instruction to build one from an installed typeface. It sits in the same
    /// list because that is where someone looks for it.
    static let fonts = [
        "matrixcode", "resurrections", "megacity", "gothic", "coptic",
        "huberfishA", "huberfishD", "gtarg_alientext", "gtarg_tenretniolleh",
        "neomatrixology", Fonts.customName,
    ]
    static let useVersionsFont = "Use version's default"

    static let effects = [
        "palette", "plain", "stripes", "pride", "trans", "image", "mirror", "none",
    ]
    static let rotations = ["0", "90", "180", "270"]

    /// Offered first when a custom glyph set is switched on and no font has been
    /// chosen yet, in this order.
    ///
    /// Bitstream Vera Sans Mono first: it is the one that looks most like the
    /// film's own code — even weight, open counters, legible at the size a
    /// column of rain gives a glyph. It does not ship with macOS, so the rest
    /// are the fallbacks, monospaced and present on every Mac.
    static let preferredFonts = [
        "Bitstream Vera Sans Mono", "Menlo", "Courier New", "Helvetica",
    ]

    /// Every setting this window owns, so the main page knows to leave them out
    /// of its "extra parameters" box.
    static let ownedKeys: Set<String> = [
        "font", "effect", "glyphRotation", "glyphFlip", "skipBlankGlyphs",
        "fontFamily", "fontFile", "glyphs", "glyphBold", "glyphLetterSize",
        "effectImage",
    ]

    @discardableResult
    static func show() -> GlyphSetWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let made = GlyphSetWindow()
        current = made
        made.window.makeKeyAndOrderFront(nil)
        return made
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 700),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Glyph set"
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
        if GlyphSetWindow.current === self { GlyphSetWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 620, height: 700, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.settings.set(key, text)
            self?.reload()
        }
        window.contentView = form.content

        form.heading("What the rain is made of")
        fontPopup = form.popup("Glyph set", [GlyphSetWindow.useVersionsFont]
                               + GlyphSetWindow.fonts, "fontPopup")
        fontPopup.toolTip = "Ten atlases ship with the app. The last, custom, is not an "
            + "atlas at all but an instruction to build one from a typeface you have."
        effectPopup = form.popup("Effect", GlyphSetWindow.effects, "effectPopup")
        effectPictureButton = form.buttons([("Choose picture…", "effectPictureButton")])[0]
        effectPictureButton.toolTip = "The picture the image and mirror effects show "
            + "through the rain. Its own, not the background picture on the main page — "
            + "an original link that says url= is still read, so a link from "
            + "rezmason.github.io keeps working."
        effectPictureName = form.note("")
        effectPopup.toolTip = "What colours the finished picture. Lives here because it is "
            + "the last thing done to the glyphs. Note that none is a debug view rather "
            + "than a plain one — it shows the raw brightness the palette reads."
        rotationPopup = form.popup("Glyph rotation", GlyphSetWindow.rotations,
                                   "rotationPopup")
        rotationPopup.toolTip = "Turns every glyph in its cell. The original only really "
            + "supports quarter turns, so those are what is offered."
        flipCheck = form.check("Mirror glyphs", "glyphFlipCheck")
        flipCheck.toolTip = "Every glyph drawn back to front, which is how the rain reads "
            + "in the film — from behind the screen. The original has it too."
        blankCheck = form.check("Skip blank glyphs", "blankGlyphCheck", width: 230)
        blankCheck.toolTip = "Two of the bundled atlases contain an empty cell. The "
            + "original draws it, leaving occasional holes in the rain; turn this off to "
            + "match it."

        form.gap()
        form.heading("Built from a typeface you have")
        form.note("Only used when the glyph set above is custom. The atlas is built once "
                  + "and kept, so coming back to it later is instant.")
        familyPopup = form.popup("Font", FontOutlines.installedFamilies(),
                                 "customFontPopup")
        familyPopup.toolTip = "Any installed family. Anything the font cannot draw is "
            + "left out of the set."
        boldCheck = form.check("Bold", "glyphBoldCheck")
        boldCheck.toolTip = "On by default: a regular weight at the size a column of "
            + "rain gives a glyph is thin enough to vanish. Builds from the family's "
            + "real bold face where it has one, "
            + "rather than thickening the outlines. A family with no bold stays as it is."
        letterSizeSlider = form.slider("Glyph size", "glyphLetterSize", min: 0.4, max: 1.6)
        letterSizeSlider.toolTip = "How much of its cell a glyph fills. Baked into the "
            + "atlas rather than applied when drawing, so changing it builds a new one."

        form.label("Characters")
        let scroll = NSScrollView(frame: NSRect(x: form.controlX, y: form.y - 78,
                                                width: form.controlWidth, height: 98))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        glyphsView = NSTextView(frame: NSRect(x: 0, y: 0,
                                              width: form.controlWidth, height: 98))
        glyphsView.identifier = .init("glyphsField")
        glyphsView.isRichText = false
        glyphsView.font = .systemFont(ofSize: 15)
        glyphsView.delegate = self
        glyphsView.isAutomaticQuoteSubstitutionEnabled = false
        glyphsView.isAutomaticTextReplacementEnabled = false
        scroll.documentView = glyphsView
        form.content.addSubview(scroll)
        form.gap(112)

        let buttons = form.buttons([("Browse the font…", "browseGlyphsButton"),
                                    ("Character Viewer", "characterViewerButton"),
                                    ("Reset", "glyphsResetButton")])
        browseButton = buttons[0]
        browseButton.toolTip = "Every character this font can actually draw, in a grid. "
            + "Click one to add it."
        paletteButton = buttons[1]
        paletteButton.toolTip = "The system's own Emoji & Symbols palette. It offers all "
            + "of Unicode rather than this font, so a character picked there may be one "
            + "the font has no glyph for — the note below says when that has happened."
        resetButton = buttons[2]
        resetButton.toolTip = "Back to the built-in alphabet."
        coverageNote = form.note("")

        form.gap()
        setsPopup = form.popup("Saved sets", [GlyphSetWindow.noSetItem], "glyphSetsPopup")
        setsPopup.toolTip = "Character sets you have saved, so a set worth having is "
            + "worth having twice. Choosing one replaces the characters above and "
            + "nothing else — the typeface, the weight and the size stay as they are."
        let setButtons = form.buttons([("Save these characters…", "saveGlyphSetButton"),
                                       ("Delete", "deleteGlyphSetButton")])
        saveSetButton = setButtons[0]
        saveSetButton.toolTip = "Saves what is in the box above under a name you choose."
        deleteSetButton = setButtons[1]
        deleteSetButton.toolTip = "Removes the set chosen above. The characters in the "
            + "box are left alone."
    }

    private func reloadSetsPopup() {
        let names = settings.presetNames(prefix: GlyphSetWindow.setsPrefix)
        setsPopup.removeAllItems()
        setsPopup.addItem(withTitle: GlyphSetWindow.noSetItem)
        setsPopup.addItems(withTitles: names)
        // Show which one is up, when one is: the saved value is a query string
        // holding the single `glyphs` setting, so this compares like with like.
        let current = settings.value("glyphs")
        let stored = settings.presets(prefix: GlyphSetWindow.setsPrefix)
        let match = names.first {
            ConfigParams.parameters(from: stored[$0] ?? "")["glyphs"] == current
        }
        setsPopup.selectItem(withTitle: match ?? GlyphSetWindow.noSetItem)
        // Dimmed rather than disabled, like everything else here. Clicking it
        // with nothing chosen does nothing, which is what it looks like.
        form.inUse(deleteSetButton, match != nil)
    }

    /// A sheet, never `runModal`.
    ///
    /// The panel test fires every button in every window with nothing on
    /// screen, and a modal alert there waits for a click that can never come —
    /// it hung the suite for ten minutes once already. A sheet on a window
    /// nobody is showing simply never appears and the code carries on.
    private func askForSetName() {
        let alert = NSAlert()
        alert.messageText = "Save these characters as a set"
        alert.informativeText = "Give it a name you'll recognise."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = settings.effectiveConfig.resolvedGlyphFont ?? "My glyphs"
        alert.accessoryView = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.settings.savePreset(named: field.stringValue,
                                     prefix: GlyphSetWindow.setsPrefix)
            self.reload()
        }
    }

    // MARK: - Sync

    func reload() {
        let params = settings.parameters
        let config = settings.effectiveConfig

        if let font = params["font"], GlyphSetWindow.fonts.contains(font) {
            fontPopup.selectItem(withTitle: font)
        } else {
            fontPopup.selectItem(at: 0)
        }
        effectPopup.selectItem(withTitle:
            GlyphSetWindow.effects.contains(config.effect) ? config.effect : "palette")
        let rotation = String(Int(config.glyphRotation.rounded()))
        rotationPopup.selectItem(withTitle:
            GlyphSetWindow.rotations.contains(rotation) ? rotation : "0")
        flipCheck.state = config.glyphFlip ? .on : .off
        blankCheck.state = config.skipBlankGlyphs ? .on : .off

        if let family = config.customFontName, familyPopup.itemTitles.contains(family) {
            familyPopup.selectItem(withTitle: family)
        } else if let fallback = defaultFamily() {
            familyPopup.selectItem(withTitle: fallback)
        }
        boldCheck.state = config.glyphBold ? .on : .off
        letterSizeSlider.value = config.glyphLetterSize
        if glyphsView.string != config.customGlyphs {
            glyphsView.string = config.customGlyphs
        }

        // Dimmed rather than switched off — see ScreenWindow's note. A typeface,
        // a size and a set of characters chosen before the glyph set is switched
        // to custom are kept, and used the moment it is.
        let isCustom = params["font"] == Fonts.customName
        form.inUse([familyPopup, boldCheck, browseButton, paletteButton, resetButton],
                   isCustom)
        letterSizeSlider.isInUse = isCustom
        glyphsView.enclosingScrollView?.alphaValue = isCustom ? 1 : FormLayout.dimmed

        coverageNote.stringValue = coverageDescription(config)
        reloadSetsPopup()

        // The two effects that show a picture through the rain, and nothing
        // else on this window, care about it.
        let showsPicture = config.effect == "image" || config.effect == "mirror"
        form.inUse(effectPictureButton, showsPicture)
        let picture = settings.value("effectImage") ?? settings.value("url")
        effectPictureName.stringValue = showsPicture
            ? (picture.map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? "No picture chosen — the rain falls over white.")
            : ""
        effectPictureName.alphaValue = showsPicture ? 1 : FormLayout.dimmed
    }

    /// Kept next to the settings rather than remembered by path, for the same
    /// reason the background picture is: the installed screensaver runs in a
    /// container and cannot open a file outside it, and this is the one moment
    /// the chosen file is readable.
    private func chooseEffectPicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Pick a picture for the image effect to show through the rain"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let kept = BackgroundImage.keep(url, in: Settings.supportDirectory) else {
            let alert = NSAlert()
            alert.messageText = "That picture could not be read"
            alert.informativeText = "\(url.lastPathComponent) could not be opened. If it "
                + "lives on iCloud Drive it may not be downloaded yet — open it in Finder "
                + "once, then choose it again."
            alert.beginSheetModal(for: window, completionHandler: nil)
            return
        }
        settings.set("effectImage", kept.path)
    }

    /// What the set will actually contain, and what it quietly will not.
    ///
    /// The system Character Viewer offers all of Unicode, so it is easy to pick
    /// a character this font has no glyph for — and the atlas builder drops it
    /// without a word. This is that word.
    private func coverageDescription(_ config: MatrixConfig) -> String {
        guard config.font == Fonts.customName else { return "" }
        let asked = config.customGlyphs.isEmpty
            ? CustomGlyphSet.defaultCharacters : config.customGlyphs
        let unique = Array(NSOrderedSet(array: Array(asked)).map { $0 as! Character })
        guard let family = config.resolvedGlyphFont else { return "" }
        let missing = FontOutlines.charactersMissing(from: family, in: unique)
        if missing.isEmpty {
            return "\(unique.count) character\(unique.count == 1 ? "" : "s")."
        }
        return "\(unique.count - missing.count) of \(unique.count) characters — "
            + "\(missing.count) not in this font, and left out: "
            + String(missing.prefix(12)) + (missing.count > 12 ? "…" : "")
    }

    private func defaultFamily() -> String? {
        let installed = familyPopup.itemTitles
        return GlyphSetWindow.preferredFonts.first { installed.contains($0) }
            ?? installed.first
    }

    // MARK: - Changes

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case fontPopup:
            let choice = fontPopup.titleOfSelectedItem
            settings.set("font", choice == GlyphSetWindow.useVersionsFont ? nil : choice)
            // Switching to custom with no typeface named would leave the rain on
            // the bundled atlas with nothing on screen to say why.
            if choice == Fonts.customName, settings.value("fontFamily") == nil,
               let family = defaultFamily() {
                settings.set("fontFamily", family)
            }
        case effectPopup:
            settings.set("effect", effectPopup.titleOfSelectedItem)
        case effectPictureButton:
            chooseEffectPicture()
        case rotationPopup:
            let value = rotationPopup.titleOfSelectedItem ?? "0"
            settings.set("glyphRotation", value == "0" ? nil : value)
        case flipCheck:
            settings.set("glyphFlip", flipCheck.state == .on ? "true" : nil)
        case blankCheck:
            settings.set("skipBlankGlyphs", blankCheck.state == .on ? "true" : "false")
        case familyPopup:
            settings.set("fontFamily", familyPopup.titleOfSelectedItem)
        case boldCheck:
            // Bold is the default now, so it is *off* that has to be written.
            settings.set("glyphBold", boldCheck.state == .on ? nil : "false")
        case browseButton:
            openBrowser()
        case paletteButton:
            window.makeFirstResponder(glyphsView)
            NSApp.orderFrontCharacterPalette(nil)
        case resetButton:
            settings.set("glyphs", nil)
        case setsPopup:
            let chosen = setsPopup.titleOfSelectedItem ?? GlyphSetWindow.noSetItem
            if chosen == GlyphSetWindow.noSetItem {
                settings.set("glyphs", nil)
            } else {
                settings.applyPreset(named: chosen, prefix: GlyphSetWindow.setsPrefix)
            }
        case saveSetButton:
            askForSetName()
        case deleteSetButton:
            let chosen = setsPopup.titleOfSelectedItem ?? GlyphSetWindow.noSetItem
            if chosen != GlyphSetWindow.noSetItem {
                settings.deletePreset(named: chosen, prefix: GlyphSetWindow.setsPrefix)
            }
        default:
            break
        }
        reload()
    }

    func textDidChange(_ notification: Notification) {
        // Newlines and spaces are how a long list stays readable in the box;
        // neither is a glyph anyone wants in the rain.
        let typed = glyphsView.string.filter { !$0.isWhitespace }
        settings.set("glyphs", typed.isEmpty ? nil : typed)
        coverageNote.stringValue = coverageDescription(settings.effectiveConfig)
    }

    private func openBrowser() {
        guard let family = settings.effectiveConfig.resolvedGlyphFont else { return }
        browser = GlyphBrowserWindow.show(family: family) { [weak self] character in
            guard let self else { return }
            let current = self.settings.value("glyphs")
                ?? self.settings.effectiveConfig.customGlyphs
            guard !current.contains(character) else { return }
            self.settings.set("glyphs", current + String(character))
            self.reload()
        }
    }
}

/// Every character a font can actually draw, in a grid, click to add.
///
/// The system's Emoji & Symbols palette offers all of Unicode and knows nothing
/// about the font in hand, so picking from it is picking blind: a character the
/// font has no glyph for is dropped from the atlas without a word. This asks the
/// font what it has — `CTFontCopyCharacterSet` — and offers only that.
///
/// Drawn as one view rather than built out of controls. A font with four
/// thousand glyphs is four thousand buttons otherwise, and a grid of text is a
/// dozen lines of `draw`.
final class GlyphBrowserWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: GlyphBrowserWindow?

    /// A ceiling on how much is offered. CJK families run to tens of thousands
    /// of glyphs, and a grid nobody can scroll to the end of is not a chooser.
    static let mostShown = 4096

    @discardableResult
    static func show(family: String, pick: @escaping (Character) -> Void)
        -> GlyphBrowserWindow {
        current?.window.close()
        let made = GlyphBrowserWindow(family: family, pick: pick)
        current = made
        made.window.makeKeyAndOrderFront(nil)
        return made
    }

    private init(family: String, pick: @escaping (Character) -> Void) {
        let characters = FontOutlines.charactersDrawable(by: family,
                                                         limit: GlyphBrowserWindow.mostShown)
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "\(family) — \(characters.count) glyphs"
        super.init()
        window.delegate = self

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 480))
        scroll.hasVerticalScroller = true
        scroll.autoresizingMask = [.width, .height]
        let grid = GlyphGridView(characters: characters, family: family, pick: pick)
        grid.frame = NSRect(x: 0, y: 0, width: 545, height: grid.heightNeeded(width: 545))
        scroll.documentView = grid
        window.contentView = scroll
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if GlyphBrowserWindow.current === self { GlyphBrowserWindow.current = nil }
    }
}

final class GlyphGridView: NSView {

    private let characters: [Character]
    private let font: NSFont
    private let pick: (Character) -> Void
    private let cell: CGFloat = 34

    init(characters: [Character], family: String, pick: @escaping (Character) -> Void) {
        self.characters = characters
        self.font = NSFont(name: family, size: 20) ?? .systemFont(ofSize: 20)
        self.pick = pick
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private var columns: Int { max(1, Int(bounds.width / cell)) }

    func heightNeeded(width: CGFloat) -> CGFloat {
        let across = max(1, Int(width / cell))
        return CGFloat((characters.count + across - 1) / across) * cell + 8
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        let across = columns
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ]
        for (i, character) in characters.enumerated() {
            let box = NSRect(x: CGFloat(i % across) * cell,
                             y: CGFloat(i / across) * cell,
                             width: cell, height: cell)
            guard box.intersects(dirtyRect) else { continue }
            NSColor.separatorColor.withAlphaComponent(0.25).setStroke()
            NSBezierPath(rect: box).stroke()
            String(character).draw(in: box.insetBy(dx: 1, dy: 4),
                                   withAttributes: attributes)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = Int(point.y / cell) * columns + Int(point.x / cell)
        guard index >= 0, index < characters.count else { return }
        pick(characters[index])
    }
}
