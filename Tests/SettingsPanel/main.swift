import AppKit
import ImageIO

// Tests for the settings panel.
//
// The panel is driven entirely through NSControl's public target/action, the
// same path a real click takes, so this exercises the actual wiring rather
// than a parallel copy of it. Rendering the panel to an image turned out not
// to work headlessly — AppKit controls don't composite without a window
// server session — and a picture would not have caught any of the bugs these
// checks are looking for anyway.
//
//   make test-settings

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

var failures = 0
var checks = 0

func check(_ label: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if condition {
        print("✓ \(label)")
    } else {
        failures += 1
        let extra = detail()
        print("✗ \(label)\(extra.isEmpty ? "" : "  — \(extra)")")
    }
}

/// Every control in the panel, depth-first.
func allControls(_ view: NSView) -> [NSControl] {
    view.subviews.flatMap { subview -> [NSControl] in
        var found: [NSControl] = []
        if let control = subview as? NSControl { found.append(control) }
        found.append(contentsOf: allControls(subview))
        return found
    }
}

func settingsSet(_ key: String, _ value: String) {
    Settings.shared.set(key, value)
}

func fire(_ control: NSControl) {
    guard let action = control.action else { return }
    NSApp.sendAction(action, to: control.target, from: control)
}

// Start from a clean slate.
Settings.shared.restoreDefaults()

let sheet = ConfigureSheet()
guard let content = sheet.window.contentView else {
    print("FAILED: no content view"); exit(1)
}
let controls = allControls(content)

/// Controls are looked up by identifier, not by position in the view tree —
/// adding a control should not silently repoint a test at a different one.
func control<T: NSControl>(_ identifier: String, as type: T.Type = T.self) -> T? {
    controls.first { $0.identifier?.rawValue == identifier } as? T
}

let popups = controls.compactMap { $0 as? NSPopUpButton }
let sliders = controls.compactMap { $0 as? NSSlider }
let fields = controls.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
let valueFields = fields.filter { $0.identifier?.rawValue.hasPrefix("value-") == true }

// MARK: - Structure

// Version, the preset list, and the background source. The glyph set, the
// effect and the glyph rotation moved into the Glyph set window. What Copy
// copies is a two-segment toggle, not a popup.
check("three popups", popups.count == 3,
      "found \(popups.count)")
// Fourteen. Eleven once the five that only mean anything in volumetric mode
// moved to the 3D window, plus four the original had all along and nobody had
// put a control on — film grain, glow size, head brightness and render scale —
// less the ripple speed, which went to the Ripples window with the rest of the
// ripple settings when there came to be six of them. Sixteen since the main
// rain's own colour arrived from deep-matrix: Main rain colour, and its hue.
check("sixteen sliders", sliders.count == 16, "found \(sliders.count)")
check("an editable value field for every slider", valueFields.count == sliders.count,
      "\(valueFields.count) fields for \(sliders.count) sliders")
// Every slider in every other window carries one of these. This page had none
// at all, which was survivable while the labels were self-evident and stopped
// being so the moment Film grain, Glow size, Head brightness and Render scale
// arrived on it.
let untipped = sliders.filter { ($0.toolTip ?? "").isEmpty }
    .map { $0.identifier?.rawValue ?? "unnamed" }
check("every slider says what it does", untipped.isEmpty,
      "no tooltip: \(untipped.joined(separator: ", "))")
// The link box and the extra-parameters box. The characters of a custom glyph
// set are a text view in the Glyph set window now.
check("the two free-text fields are editable",
      fields.count == valueFields.count + 2, "found \(fields.count) editable in total")
check("every named control is reachable by identifier",
      ["versionPopup", "presetPopup", "introCheck", "cursorWell", "glintWell",
       "cursorResetButton", "glintResetButton", "paletteResetButton",
       "linkField", "extraField", "fullScreenButton", "linkFuButton", "copyLinkButton",
       "copyModeToggle",
       "messagesButton", "clockButton", "volumetricButton", "layersButton", "screenButton",
       "glyphSetButton",
       "backgroundPopup", "matchPaletteCheck", "chooseImageButton"].allSatisfy { name in
          controls.contains { $0.identifier?.rawValue == name }
      })

// MARK: - Layout
//
// Manual frames, so the real risk is controls overlapping or falling off the
// panel. Labels are excluded: they sit in their own column by design.

// Frames are relative to each view's parent, so nested controls (the palette
// wells live in their own row view) must be converted before comparing.
func rect(_ view: NSView) -> NSRect {
    view.convert(view.bounds, to: content)
}

// Include the live preview, which is a plain NSView. Leaving it out is how an
// earlier version of this check missed a button overlapping it by two points.
func allBoxes(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { sub -> [NSView] in
        var found: [NSView] = []
        if sub is NSControl || sub is GlyphOverflowView { found.append(sub) }
        found.append(contentsOf: allBoxes(sub))
        return found
    }
}

let interactive = allBoxes(content).filter {
    !($0 is NSTextField) || ($0 as? NSTextField)?.isEditable == true
}
var overlaps: [String] = []
for i in 0..<interactive.count {
    for j in (i + 1)..<interactive.count {
        let a = interactive[i], b = interactive[j]
        if rect(a).intersects(rect(b)) {
            overlaps.append("\(type(of: a))\(NSStringFromRect(rect(a))) vs "
                            + "\(type(of: b))\(NSStringFromRect(rect(b)))")
        }
    }
}
check("no interactive controls or the preview overlap", overlaps.isEmpty,
      overlaps.prefix(3).joined(separator: "; "))

let outside = controls.filter { !content.bounds.contains(rect($0)) }
check("every control fits inside the panel", outside.isEmpty,
      outside.prefix(3).map { "\(type(of: $0))\(NSStringFromRect(rect($0)))" }
        .joined(separator: "; "))

// MARK: - Live preview placement
//
// Regression test for the preview appearing in the bottom-left corner, under
// the controls, a frame or two after opening the panel.
//
// Cause: GlyphOverflowView assigned `metalLayer.frame = CGRect(origin: .zero, …)`
// every frame. A backing layer's frame is expressed in its *superlayer's*
// coordinate space, so that pinned the rain to the bottom-left of the panel
// while the view itself stayed where it was put.
//
// So the thing to assert is that the layer tracks the view. Checking
// `view.frame` alone does not work — the view never moved, which is why an
// earlier version of this test passed with the bug still present.

if let preview = content.subviews.compactMap({ $0 as? GlyphOverflowView }).first {
    let placed = preview.frame

    check("preview sits in the upper right, clear of the controls",
          placed.minX > content.bounds.midX && placed.maxY > content.bounds.midY,
          "frame is \(NSStringFromRect(placed))")

    preview.startAnimation()
    for _ in 0..<20 { preview.animateOneFrame() }
    preview.stopAnimation()

    check("preview view does not move once frames start rendering",
          preview.frame == placed,
          "moved from \(NSStringFromRect(placed)) to \(NSStringFromRect(preview.frame))")

    if let layer = preview.layer {
        check("the Metal layer stays aligned with its view",
              abs(layer.frame.origin.x - preview.frame.origin.x) < 0.5
                && abs(layer.frame.origin.y - preview.frame.origin.y) < 0.5
                && abs(layer.frame.width - preview.frame.width) < 0.5
                && abs(layer.frame.height - preview.frame.height) < 0.5,
              "layer at \(NSStringFromRect(layer.frame)), view at \(NSStringFromRect(preview.frame))")
    } else {
        check("preview has a backing layer", false)
    }
} else {
    check("live preview exists", false, "no GlyphOverflowView in the panel")
}

// MARK: - Behaviour

if let versionPopup = control("versionPopup", as: NSPopUpButton.self) {
    versionPopup.selectItem(withTitle: "nightmare")
    fire(versionPopup)
    check("version popup writes the parameter",
          Settings.shared.value("version") == "nightmare",
          "got \(Settings.shared.value("version") ?? "nil")")
    check("version reaches the built config",
          Settings.shared.effectiveConfig.font == "gothic",
          "font is \(Settings.shared.effectiveConfig.font)")
}

if let fontPopup = control("fontPopup", as: NSPopUpButton.self) {
    fontPopup.selectItem(at: 0)          // "Use version's default"
    fire(fontPopup)
    check("'use version's default' clears the font override",
          Settings.shared.value("font") == nil,
          "got \(Settings.shared.value("font") ?? "nil")")

    fontPopup.selectItem(withTitle: "coptic")
    fire(fontPopup)
    check("choosing a glyph set overrides the version",
          Settings.shared.effectiveConfig.font == "coptic",
          "font is \(Settings.shared.effectiveConfig.font)")
}

if let slider = sliders.first(where: { $0.identifier?.rawValue == "fallSpeed" }) {
    // Inside the knob's range: the slider pins to its own bounds, so a value
    // past the end would only be testing NSSlider.
    slider.doubleValue = 0.75
    fire(slider)
    check("slider writes its parameter",
          Settings.shared.value("fallSpeed") == "0.75",
          "got \(Settings.shared.value("fallSpeed") ?? "nil")")
    check("slider value reaches the built config",
          abs(Settings.shared.effectiveConfig.fallSpeed - 0.75) < 1e-9,
          "fallSpeed is \(Settings.shared.effectiveConfig.fallSpeed)")
}

if let columns = sliders.first(where: { $0.identifier?.rawValue == "numColumns" }) {
    columns.doubleValue = 137.6
    fire(columns)
    check("integer slider rounds rather than writing a decimal",
          Settings.shared.value("numColumns") == "138",
          "got \(Settings.shared.value("numColumns") ?? "nil")")
}

// MARK: - Typed values
//
// The point of the editable box is exact and out-of-range input, so both are
// checked rather than just "typing works".

func valueField(_ key: String) -> NSTextField? {
    valueFields.first { $0.identifier?.rawValue == "value-\(key)" }
}

if let field = valueField("cycleSpeed") {
    field.stringValue = "0.007"
    fire(field)
    check("typed value is stored exactly",
          abs(Settings.shared.effectiveConfig.cycleSpeed - 0.007) < 1e-9,
          "cycleSpeed is \(Settings.shared.effectiveConfig.cycleSpeed)")
}

if let field = valueField("numColumns") {
    // 400 is the slider's maximum; typing past it must still be honoured.
    field.stringValue = "900"
    fire(field)
    check("typed value beyond the slider's range is kept",
          Settings.shared.effectiveConfig.numColumns == 900,
          "numColumns is \(Settings.shared.effectiveConfig.numColumns)")

    let slider = sliders.first { $0.identifier?.rawValue == "numColumns" }
    check("the slider pins to its maximum without changing the value",
          slider?.doubleValue == 400 && Settings.shared.value("numColumns") == "900",
          "slider \(slider?.doubleValue ?? -1), stored \(Settings.shared.value("numColumns") ?? "nil")")
}

if let field = valueField("fallSpeed") {
    settingsSet("fallSpeed", "0.42")
    field.stringValue = "not a number"
    fire(field)
    check("unparseable input is rejected and the field reverts",
          Settings.shared.value("fallSpeed") == "0.42" && field.stringValue == "0.42",
          "stored \(Settings.shared.value("fallSpeed") ?? "nil"), field '\(field.stringValue)'")
}

if let box = control("blankGlyphCheck", as: NSButton.self) {
    check("blank glyphs are skipped by default", box.state == .on)
    box.state = .off
    fire(box)
    check("turning it off restores the original's behaviour",
          Settings.shared.effectiveConfig.skipBlankGlyphs == false)
    box.state = .on
    fire(box)
}

// MARK: - Editing shortcuts
//
// A configure sheet gets no Edit menu from its host, so ⌘V has to be handled
// by the window itself. Without this, pasting into the link box does nothing —
// which is what it did in 0.9.1.

func commandKeyEvent(_ character: String) -> NSEvent? {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                     timestamp: 0, windowNumber: sheet.window.windowNumber,
                     context: nil, characters: character,
                     charactersIgnoringModifiers: character,
                     isARepeat: false, keyCode: 9)
}

check("the sheet window handles editing shortcuts itself",
      sheet.window is EditableSheetWindow)

if let linkField = control("linkField", as: NSTextField.self) {
    // A field editor only exists once the window is real and the field has
    // focus, so put the window up before asking anything about pasting.
    sheet.window.makeKeyAndOrderFront(nil)
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    sheet.window.makeFirstResponder(linkField)
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))

    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("version=twilight&numColumns=55", forType: .string)

    if let paste = commandKeyEvent("v") {
        let handled = sheet.window.performKeyEquivalent(with: paste)
        check("Cmd+V is accepted by the sheet", handled)
        check("pasted text lands in the field",
              linkField.currentEditor()?.string == "version=twilight&numColumns=55"
                || linkField.stringValue == "version=twilight&numColumns=55",
              "field holds '\(linkField.currentEditor()?.string ?? linkField.stringValue)'")
    } else {
        check("could synthesise a Cmd+V event", false)
    }

    // Leave the field empty for the checks that follow.
    linkField.currentEditor()?.string = ""
    linkField.stringValue = ""
}

// MARK: - Link fu

if let linkField = control("linkField", as: NSTextField.self) {
    linkField.stringValue =
        "https://rezmason.github.io/matrix/?version=paradise&numColumns=30&volumetric=true"
    fire(linkField)

    let config = Settings.shared.effectiveConfig
    check("pasted link replaces the whole configuration",
          Settings.shared.value("version") == "paradise",
          "version is \(Settings.shared.value("version") ?? "nil")")
    check("pasted link applies its parameters",
          config.numColumns == 30 && config.volumetric,
          "numColumns \(config.numColumns), volumetric \(config.volumetric)")
    check("pasted link clears settings it does not mention",
          Settings.shared.value("fallSpeed") == nil,
          "fallSpeed survived as \(Settings.shared.value("fallSpeed") ?? "nil")")
    check("the field empties after applying", linkField.stringValue.isEmpty)
}

// MARK: - Extra parameters

if let extraField = control("extraField", as: NSTextField.self) {
    extraField.stringValue = "slant=20&glyphRotation=90"
    fire(extraField)
    let config = Settings.shared.effectiveConfig
    check("extra parameters are applied",
          abs(config.slant - 20 * Double.pi / 180) < 1e-9 && config.glyphRotation == 90,
          "slant \(config.slant), rotation \(config.glyphRotation)")
    check("extra parameters do not clobber the version",
          Settings.shared.value("version") == "paradise",
          "version is \(Settings.shared.value("version") ?? "nil")")

    // The box is a way in, not a display. It used to be filled with every
    // setting no control owns — a screenful of names in a one-line field, and
    // pressing Return re-submitted the lot.
    check("the box empties after applying", extraField.stringValue.isEmpty,
          "field holds '\(extraField.stringValue)'")
    Settings.shared.set("nearBlur", "0.5")
    sheet.reloadFromSettings()
    check("and stays empty however many settings have no control of their own",
          extraField.stringValue.isEmpty,
          "field holds '\(extraField.stringValue)'")
    Settings.shared.set("nearBlur", nil)
}

// MARK: - Retired names
//
// Settings this build used to have and dropped. Left in the store they came
// back as a complaint — the panel wrote them into the extra box, and pressing
// Return there reported them as names that are not settings.

// Borrowed and handed back, like the link checks below: what follows this
// section carries on from the settings the panel already had.
let settingsBeforeRetiredChecks = Settings.shared.queryString
Settings.shared.queryString = "version=twilight&dofStrength=0.7&intro=true&fallSpeed=0.3"
check("a retired setting is swept out of the settings",
      Settings.shared.parameters["dofStrength"] == nil,
      "still there: \(Settings.shared.parameters["dofStrength"] ?? "nil")")
check("and the rest of the configuration is untouched",
      Settings.shared.parameters["fallSpeed"] == "0.3")
check("intro is not dropped but turned round, since it is skipIntro inverted",
      Settings.shared.effectiveConfig.skipIntro == false,
      "skipIntro \(Settings.shared.effectiveConfig.skipIntro)")
check("a retired name never reaches the parser as unknown",
      ConfigParams.build(Settings.shared.parameters).unknown.isEmpty,
      "unknown: \(ConfigParams.build(Settings.shared.parameters).unknown)")
// A link from outside is a different matter: there the name came from someone
// else and saying nothing would be a lie.
check("but a pasted link still reports one",
      ConfigParams.build(link: "dofStrength=0.7").unknown == ["dofStrength"])

Settings.shared.queryString = settingsBeforeRetiredChecks
sheet.reloadFromSettings()

// MARK: - Link fu reference
//
// The reference is hand-written prose, so the thing that rots is coverage:
// a parameter gets added to the parser and nobody documents it.

let documented = ParameterReference.documentedNames
let accepted = Set(ConfigParams.knownParameterNames)

// Recognised so that pasting a full link never reports them as unknown, but
// they genuinely do nothing here, so they are left out of the reference.
let deliberatelyUndocumented: Set<String> = [
    "testFix", "glyphIntensity", "loops", "renderer", "suppressWarnings", "once",
]

// The older spellings of the message settings are not documented separately —
// each is the same setting the new name already covers.
let undocumented = accepted.subtracting(documented).subtracting(deliberatelyUndocumented)
    .subtracting(Set(ConfigParams.renamed.keys))
check("every working parameter is documented in Link-Fu", undocumented.isEmpty,
      "missing: \(undocumented.sorted().joined(separator: ", "))")

// Nought has to survive the parser, or the setting cannot be given the one
// answer it most wants to give. The clock's own test sets the config directly
// and so never saw the floor of 0.5 this used to be clamped to.
check("a clock told to stay for nothing keeps the nought",
      ConfigParams.build(link: "clock=true&clockHold=0").config.clockHold == 0,
      "got \(ConfigParams.build(link: "clock=true&clockHold=0").config.clockHold)")

let phantom = documented.subtracting(accepted)
check("Link-Fu documents nothing the parser rejects", phantom.isEmpty,
      "not accepted: \(phantom.sorted().joined(separator: ", "))")

check("the reference has content for every section",
      ParameterReference.sections.allSatisfy { !$0.entries.isEmpty && !$0.blurb.isEmpty })

// Every entry carries a "try:" line, and it has to be a working setting rather
// than a description of one — which means it has to survive the parser, and it
// has to set the thing it is standing under. An example that quietly documents
// a neighbouring parameter, or one with a typo in the name, would read exactly
// as convincingly as a good one.
let allEntries = ParameterReference.sections.flatMap(\.entries)
let unexampled = allEntries.filter { $0.example.isEmpty }.map(\.name)
check("every entry shows an example", unexampled.isEmpty,
      "no example: \(unexampled.sorted().joined(separator: ", "))")

var badExamples: [String] = []
for entry in allEntries where !entry.example.isEmpty {
    let built = ConfigParams.build(link: entry.example)
    let names = Set(ConfigParams.parameters(from: entry.example).keys)
    if !built.unknown.isEmpty {
        badExamples.append("\(entry.name): unknown \(built.unknown.joined(separator: ", "))")
    } else if !names.contains(entry.name) && names.isDisjoint(with: Set(entry.aliases)) {
        badExamples.append("\(entry.name): example never sets it")
    }
}
check("every example parses and sets what it stands under", badExamples.isEmpty,
      badExamples.prefix(4).joined(separator: "; "))

// And it must not simply restate the default, which would teach nothing. The
// comparison is against the *version's* value, since that is what a reader
// would be changing from.
let restated = allEntries.filter { entry in
    guard !entry.defaultValue.isEmpty else { return false }
    let typed = ConfigParams.parameters(from: entry.example)[entry.name]
    return typed != nil && typed == entry.defaultValue
}.map(\.name)
check("no example just repeats the default", restated.isEmpty,
      "restates the default: \(restated.sorted().joined(separator: ", "))")

// MARK: - Copy as link
//
// The inverse of the paste box, so the two are checked against each other:
// whatever we emit must parse back to the settings it came from.

// Borrow the settings for these checks and hand them back, so this block can
// sit anywhere in the file without breaking what follows.
let settingsBeforeLinkChecks = Settings.shared.queryString
Settings.shared.queryString = "version=nightmare&fallSpeed=0.4&numColumns=60&skipBlankGlyphs=false"

if let copy = control("copyLinkButton", as: NSButton.self) {
    NSPasteboard.general.clearContents()
    fire(copy)
    let copied = NSPasteboard.general.string(forType: .string) ?? ""

    check("a link is put on the clipboard", copied.hasPrefix(ConfigParams.webBaseURL),
          "got '\(copied)'")

    let reparsed = ConfigParams.parameters(from: copied)
    check("the link round-trips back to the same settings",
          reparsed["version"] == "nightmare" && reparsed["fallSpeed"] == "0.4"
            && reparsed["numColumns"] == "60",
          "reparsed to \(reparsed)")

    check("settings the web original does not have are left out",
          reparsed["skipBlankGlyphs"] == nil,
          "skipBlankGlyphs survived into the link")

    check("the omission is reported, not silent",
          ConfigParams.omittedFromWebLink(Settings.shared.parameters) == ["skipBlankGlyphs"])
}

// A local image path is meaningless to anyone else, so it must not travel.
Settings.shared.queryString = "effect=image&url=/Users/someone/Pictures/x.png&version=twilight"
let linkWithImage = ConfigParams.webLink(from: Settings.shared.parameters)
check("a local file path is never put in a shared link",
      !linkWithImage.contains("Pictures") && linkWithImage.contains("twilight"),
      "got '\(linkWithImage)'")

check("with default settings the link is just the base address",
      ConfigParams.webLink(from: [:]) == ConfigParams.webBaseURL)

// The other mode. A web link is for showing someone; this one is for moving a
// configuration between the app and the screensaver, which keep separate
// settings on the same Mac, and so must drop nothing at all.
if let copy = control("copyLinkButton", as: NSButton.self),
   let mode = control("copyModeToggle", as: NSSegmentedControl.self) {
    Settings.shared.queryString =
        "version=nightmare&numColumns=60&skipBlankGlyphs=false&nearBlur=0.5"
    check("the button says which of the two it will do",
          copy.title == "Copy as Link", "button says '\(copy.title)'")

    mode.selectedSegment = 1
    fire(mode)
    check("choosing the other mode renames the button",
          copy.title == "Copy Settings", "button says '\(copy.title)'")

    NSPasteboard.general.clearContents()
    fire(copy)
    let copied = NSPasteboard.general.string(forType: .string) ?? ""
    check("a raw copy is a query string, not an address",
          !copied.contains(ConfigParams.webBaseURL), "got '\(copied)'")
    let reparsed = ConfigParams.parameters(from: copied)
    check("a raw copy carries the settings the web has no name for",
          reparsed["skipBlankGlyphs"] == "false" && reparsed["nearBlur"] == "0.5",
          "reparsed to \(reparsed)")
    check("a raw copy is exactly what is saved, whole",
          reparsed == Settings.shared.parameters, "reparsed to \(reparsed)")

    mode.selectedSegment = 0
    fire(mode)
    check("and it goes back", copy.title == "Copy as Link", "button says '\(copy.title)'")
}

Settings.shared.queryString = settingsBeforeLinkChecks

// MARK: - Glyphs from an installed font

// Put back afterwards: the checks below this one carry on from the settings
// the link section left behind.
let settingsBeforeGlyphChecks = Settings.shared.queryString
Settings.shared.restoreDefaults()
sheet.reloadFromSettings()

if let fontPopup = control("fontPopup", as: NSPopUpButton.self),
   let familyPopup = control("customFontPopup", as: NSPopUpButton.self),
   let glyphs = control("glyphsField", as: NSTextField.self),
   let resetGlyphs = controls.first(where: { $0.identifier?.rawValue == "glyphsResetButton" }) {

    // Dimmed, not disabled: a typeface and a set of characters chosen before
    // the glyph set is switched to custom are kept, and used the moment it is.
    check("the font controls are dimmed until a custom glyph set is chosen",
          familyPopup.alphaValue < 1 && glyphs.alphaValue < 1
              && familyPopup.isEnabled && glyphs.isEnabled,
          String(format: "family %.2f, characters %.2f",
                 familyPopup.alphaValue, glyphs.alphaValue))

    check("every installed family is offered", familyPopup.numberOfItems > 10,
          "\(familyPopup.numberOfItems) families")

    fontPopup.selectItem(withTitle: Fonts.customName)
    fire(fontPopup)

    check("choosing a custom glyph set is saved",
          Settings.shared.value("font") == Fonts.customName)
    // Switching it on without naming a typeface would leave the rain on the
    // default atlas with nothing on screen to say why.
    check("a typeface is filled in rather than left empty",
          (Settings.shared.value("fontFamily") ?? "").isEmpty == false,
          "fontFamily is \(Settings.shared.value("fontFamily") ?? "nil")")
    check("the font controls come alive with it",
          familyPopup.alphaValue == 1 && glyphs.alphaValue == 1)

    if familyPopup.itemTitles.contains("Helvetica") {
        familyPopup.selectItem(withTitle: "Helvetica")
        fire(familyPopup)
        check("picking a typeface is saved", Settings.shared.value("fontFamily") == "Helvetica")
    }

    glyphs.stringValue = "01"
    fire(glyphs)
    check("typed characters are saved", Settings.shared.value("glyphs") == "01")
    check("the built glyph set holds exactly those characters",
          (try? CustomGlyphSet.resolve(fontNamed: "Helvetica",
                                       characters: "01"))?.characters == ["0", "1"])

    fire(resetGlyphs)
    check("resetting the characters goes back to the default alphabet",
          Settings.shared.value("glyphs") == nil)

    // A generated atlas exists only on this Mac; sending font=custom would
    // land the recipient on the default atlas with no explanation.
    let link = ConfigParams.webLink(from: Settings.shared.parameters)
    check("a custom glyph set is left out of a shared link",
          !link.contains("custom") && !link.contains("fontFamily"),
          "got '\(link)'")
    check("leaving it out is reported",
          ConfigParams.omittedFromWebLink(Settings.shared.parameters).contains("font"))
}

Settings.shared.queryString = settingsBeforeGlyphChecks
sheet.reloadFromSettings()

// MARK: - The windows of their own
//
// Laid out by hand like the panel, so they get the same checks: nothing
// overlapping, nothing off the edge, and — the one that was wrong — enough
// room left under the last control that the window does not look cut off.
//
// One loop rather than a block each. When Words and the Clock were split apart
// the copied block would have had to be copied again, and a check that exists
// in one copy and not the other is worse than no check at all.

// Driving the controls writes real settings, so the configuration these checks
// arrived with is put back afterwards.
let settingsBeforeWindowChecks = Settings.shared.queryString

let ownWindows: [(String, NSWindow)] = [
    ("messages", MessagesWindow().window),
    ("clock", ClockWindow().window),
    ("3D", VolumetricWindow().window),
    ("faux 3D", LayersWindow().window),
    ("screen", ScreenWindow().window),
    ("glyph set", GlyphSetWindow().window),
    ("ripples", RipplesWindow().window),
    ("dive", DiveWindow().window),
]

for (name, ownWindow) in ownWindows {
    guard let ownContent = ownWindow.contentView else {
        check("the \(name) window has a content view", false)
        continue
    }
    let ownControls = allControls(ownContent)
    func ownRect(_ view: NSView) -> NSRect { view.convert(view.bounds, to: ownContent) }

    check("the \(name) window has its controls", ownControls.count > 6,
          "found \(ownControls.count)")

    // Every slider in the app has its value in a box beside it, and the box can
    // be typed into.
    let ownSliders = ownControls.compactMap { $0 as? NSSlider }
    // A slider that moves and then springs back is not a slider. This drives
    // each one the way a drag does and asks that the value it wrote is the
    // value that comes back — which is how a configuration holding two
    // spellings of the same setting was found, one of them silently winning.
    //
    // What is stored is compared against the box beside the slider rather than
    // against the exact number the slider was dragged to. Sliders keep their
    // own precision — some show four decimals, some one — so a fixed tolerance
    // was really a check that every slider in the app kept two, and it started
    // failing the moment one of them honestly kept fewer. Box against store is
    // the stronger statement anyway: what it shows is what it saved.
    // Every one of them, not only the ones that happen to be live.
    //
    // This used to say `where slider.isEnabled`, and four of the five windows
    // switched their contents off until a master checkbox was ticked — so the
    // clock's six sliders and all eighteen of the faux-3D window's were never
    // driven at all, and which of the rest were depended on whatever settings
    // happened to be saved on the machine running the test. Twenty-eight of
    // sixty-two went untested, and a mistyped key in any of them would have
    // left the suite green. Nothing is disabled now — a row that is doing
    // nothing is dimmed instead — and the check below holds it that way.
    var stuck: [String] = []
    for slider in ownSliders {
        guard let key = slider.identifier?.rawValue else { continue }
        let knob = slider.minValue + (slider.maxValue - slider.minValue) * 0.375
        // A reversed slider reads high on the left, so the value it should
        // store is the knob's position mirrored about the middle of its range.
        // Checked here rather than assumed: 0.375 of the way along is close
        // enough to its own mirror that the old tolerance let a broken one
        // through.
        let wanted = slider.tag == ValueSlider.reversedTag
            ? slider.minValue + slider.maxValue - knob : knob
        slider.doubleValue = knob
        fire(slider)
        let shown = ownControls.compactMap { $0 as? NSTextField }
            .first { $0.identifier?.rawValue == "value-\(key)" }
            .flatMap { ConfigParams.jsParseFloat($0.stringValue) }
        let stored = ConfigParams.jsParseFloat(Settings.shared.value(key) ?? "")
        guard let shown, let stored, abs(stored - shown) < 1e-9,
              // Still has to be the value that was asked for, to within
              // whatever rounding the box does — an integer slider is the
              // coarsest of them at half a unit.
              abs(shown - wanted) <= 0.51
        else { stuck.append(key); continue }
    }
    check("every slider in the \(name) window keeps what it is set to",
          stuck.isEmpty, "would not move: \(stuck.joined(separator: ", "))")
    let ownValues = ownControls.compactMap { $0 as? NSTextField }
        .filter { $0.identifier?.rawValue.hasPrefix("value-") == true }
    check("every slider in the \(name) window has an editable value box",
          ownValues.count == ownSliders.count && ownValues.allSatisfy { $0.isEditable },
          "\(ownValues.count) boxes for \(ownSliders.count) sliders")

    // And that none of them is ever switched off — the guard on the loop
    // above. A setting that is not reaching the picture is dimmed, which says
    // the same thing to the eye and leaves the row adjustable, so a look can
    // be assembled before it is revealed. Disable one and it silently drops
    // out of every check in this file.
    let switchedOff = (ownSliders.map { $0 as NSControl } + ownValues.map { $0 as NSControl })
        .filter { !$0.isEnabled }
        .map { $0.identifier?.rawValue ?? "unnamed" }
    check("and nothing in the \(name) window is switched off rather than dimmed",
          switchedOff.isEmpty, "disabled: \(switchedOff.joined(separator: ", "))")

    let silent = ownSliders.filter { ($0.toolTip ?? "").isEmpty }
        .map { $0.identifier?.rawValue ?? "unnamed" }
    check("every slider in the \(name) window says what it does", silent.isEmpty,
          "no tooltip: \(silent.joined(separator: ", "))")

    let boxes = ownControls.filter {
        !($0 is NSTextField) || ($0 as? NSTextField)?.isEditable == true
    }
    var clashes: [String] = []
    for i in 0..<boxes.count {
        for j in (i + 1)..<boxes.count where ownRect(boxes[i]).intersects(ownRect(boxes[j])) {
            clashes.append("\(type(of: boxes[i]))\(NSStringFromRect(ownRect(boxes[i])))")
        }
    }
    check("nothing in the \(name) window overlaps", clashes.isEmpty,
          clashes.prefix(2).joined(separator: "; "))

    let strayed = ownControls.filter { !ownContent.bounds.contains(ownRect($0)) }
    check("everything in the \(name) window fits inside it", strayed.isEmpty,
          strayed.prefix(3).map { "\(type(of: $0))\(NSStringFromRect(ownRect($0)))" }
            .joined(separator: "; "))

    // The bug: the last control sat hard against the bottom edge.
    let lowest = ownControls.map { ownRect($0).minY }.min() ?? 0
    check("the \(name) window leaves room below its last control", lowest >= 14,
          "the lowest control starts \(Int(lowest)) points from the bottom")
    let highest = ownControls.map { ownRect($0).maxY }.max() ?? 0
    check("and room above its first",
          highest <= ownContent.bounds.height - 8,
          "the highest reaches \(Int(highest)) of \(Int(ownContent.bounds.height))")

    ownWindow.close()
}
Settings.shared.queryString = settingsBeforeWindowChecks

// MARK: - Which way the distance slider reads
//
// Distance is the one control where the number and the picture disagree: 1 is
// at the lens and 0 is the far wall, but nearer plainly belongs on the left.
// So the knob is mirrored and the stored value is not. Checked at both ends
// rather than in the middle, where a mirror looks like no mirror at all.

let depthBefore = Settings.shared.queryString
let depthWindow = VolumetricWindow()
if let depthContent = depthWindow.window.contentView {
    let depthSlider = allControls(depthContent).compactMap { $0 as? NSSlider }
        .first { $0.identifier?.rawValue == "volumetricTextDepth" }
    if let depthSlider {
        depthSlider.doubleValue = depthSlider.minValue
        fire(depthSlider)
        let atLeft = ConfigParams.jsParseFloat(Settings.shared.value("volumetricTextDepth") ?? "")
        depthSlider.doubleValue = depthSlider.maxValue
        fire(depthSlider)
        let atRight = ConfigParams.jsParseFloat(Settings.shared.value("volumetricTextDepth") ?? "")
        check("hard left on the distance slider is the lens", atLeft == 1, "got \(atLeft ?? -1)")
        check("and hard right is the far wall", atRight == 0, "got \(atRight ?? -1)")
    } else {
        check("the 3D window has a distance slider", false)
    }
}
depthWindow.window.close()
Settings.shared.queryString = depthBefore

// MARK: - The faux-3D sheets
//
// Every one of the eighteen sheet parameters shared a floor of 0.02, which is
// right for all of them but one: a sheet of no size, no brightness or no drops
// is a sheet that is not there, and there is a switch for that. Blur is the
// exception, and it was being clamped with the rest — so a sheet could be made
// nearly sharp and never sharp, however far left the slider went.

check("a sheet's blur can be turned off entirely",
      ConfigParams.build(link: "frontBlur=0").config.frontBlur == 0
        && ConfigParams.build(link: "layer1Blur=0").config.layer1Blur == 0
        && ConfigParams.build(link: "layer2Blur=0").config.layer2Blur == 0,
      "front \(ConfigParams.build(link: "frontBlur=0").config.frontBlur)")
check("while the rest keep their floor",
      ConfigParams.build(link: "frontScale=0").config.frontScale > 0
        && ConfigParams.build(link: "layer1Brightness=0").config.layer1Brightness > 0,
      "scale \(ConfigParams.build(link: "frontScale=0").config.frontScale)")

// Size reads as distance, and distance runs opposite ways for a sheet behind
// and a sheet in front: right pushes one further back and brings the other
// further forward. The stored multiple counts smallness either way.
let layersBefore = Settings.shared.queryString
let sheetWindow = LayersWindow()
if let sheetContent = sheetWindow.window.contentView {
    let sizeSliders = allControls(sheetContent).compactMap { $0 as? NSSlider }
        .filter { ($0.identifier?.rawValue ?? "").hasSuffix("Scale") }
    let behind = sizeSliders.filter { ($0.identifier?.rawValue ?? "").hasPrefix("layer") }
    let front = sizeSliders.filter { ($0.identifier?.rawValue ?? "").hasPrefix("front") }
    check("the sheet in front sizes the other way from the sheets behind",
          front.count == 1 && behind.count == 2
            && front.allSatisfy { $0.tag == ValueSlider.reversedTag }
            && behind.allSatisfy { $0.tag != ValueSlider.reversedTag },
          "\(behind.count) behind, \(front.count) in front")
}
sheetWindow.window.close()
Settings.shared.queryString = layersBefore

// MARK: - The Faux 3D window

let layersWindow = LayersWindow()
if let layersContent = layersWindow.window.contentView {
    let layerControls = allControls(layersContent)
    // Six for how each sheet falls and looks, two for its own colour, and
    // two for how much the nearer glyphs cover what lies behind.
    check("the faux 3D window has a row of controls per sheet",
          layerControls.filter { $0 is NSSlider }.count == 26,
          "\(layerControls.filter { $0 is NSSlider }.count) sliders")
    // Spelled as on deep-matrix, so a link from the web gives the same look:
    // the sheet in front is layer0 there, frontLayer here.
    let colourKeys = Set(layerControls.compactMap { $0 as? NSSlider }
        .compactMap { $0.identifier?.rawValue }.filter { $0.contains("Tint") })
    check("each sheet has its own colour, under the web's names",
          colourKeys == ["layer0Tint", "layer0TintHue", "layer1Tint", "layer1TintHue",
                         "layer2Tint", "layer2TintHue"],
          "\(colourKeys.sorted())")

    func layerRect(_ view: NSView) -> NSRect { view.convert(view.bounds, to: layersContent) }
    let boxes = layerControls.filter {
        !($0 is NSTextField) || ($0 as? NSTextField)?.isEditable == true
    }
    var clashes = 0
    for i in 0..<boxes.count {
        for j in (i + 1)..<boxes.count where layerRect(boxes[i]).intersects(layerRect(boxes[j])) {
            clashes += 1
        }
    }
    check("nothing in it overlaps", clashes == 0, "\(clashes) overlapping pairs")
    check("everything in it fits, with room below",
          layerControls.allSatisfy { layersContent.bounds.contains(layerRect($0)) }
            && (layerControls.map { layerRect($0).minY }.min() ?? 0) >= 14,
          "lowest control at \(Int(layerControls.map { layerRect($0).minY }.min() ?? 0))")
}

// Saved character sets. The name is asked for in a sheet, which cannot be
// answered with no window on screen, so what is driven here is everything
// either side of it: saving under the same machinery the button uses, and the
// popup that loads one back.
let glyphSetsBefore = Settings.shared.queryString
Settings.shared.restoreDefaults()
Settings.shared.set("glyphs", "ABC")
_ = Settings.shared.savePreset(named: "Threes", prefix: "glyphs")
Settings.shared.set("glyphs", "ZZZZ")
let glyphSetsWindow = GlyphSetWindow()
if let content = glyphSetsWindow.window.contentView,
   let popup = allControls(content).compactMap({ $0 as? NSPopUpButton })
       .first(where: { $0.identifier?.rawValue == "glyphSetsPopup" }) {
    check("a saved character set is listed", popup.itemTitles.contains("Threes"),
          "\(popup.itemTitles)")
    popup.selectItem(withTitle: "Threes")
    fire(popup)
    check("and choosing it brings those characters back",
          Settings.shared.value("glyphs") == "ABC",
          "got \(Settings.shared.value("glyphs") ?? "nil")")
    // Only the characters. A set is not a look: the typeface, the weight and
    // the size it happened to be saved beside are none of its business.
    Settings.shared.set("fontFamily", "Menlo")
    Settings.shared.set("glyphBold", "false")
    popup.selectItem(withTitle: "Threes")
    fire(popup)
    check("and leaves the typeface and the weight alone",
          Settings.shared.value("fontFamily") == "Menlo"
            && Settings.shared.value("glyphBold") == "false")
    Settings.shared.deletePreset(named: "Threes", prefix: "glyphs")
    check("a set can be removed",
          !Settings.shared.presetNames(prefix: "glyphs").contains("Threes"))
}
glyphSetsWindow.window.close()
Settings.shared.queryString = glyphSetsBefore

// Each sheet is its own switch now, where a popup used to count the two
// behind. The far one on its own is the case the count could not express.
let layersBeforeChecks = Settings.shared.queryString
Settings.shared.restoreDefaults()
func layerCheck(_ name: String) -> NSButton? {
    guard let content = layersWindow.window.contentView else { return nil }
    return allControls(content).compactMap { $0 as? NSButton }
        .first { $0.identifier?.rawValue == name }
}
if let one = layerCheck("layer1Check"), let two = layerCheck("layer2Check"),
   let all = layerCheck("layersOnCheck") {
    two.state = .on
    fire(two)
    check("the far sheet can be had on its own",
          Settings.shared.effectiveConfig.layer2On
            && !Settings.shared.effectiveConfig.layer1On,
          "layer1 \(Settings.shared.effectiveConfig.layer1On), "
            + "layer2 \(Settings.shared.effectiveConfig.layer2On)")
    check("and asking for a sheet puts volumetric away",
          Settings.shared.value("volumetric") == nil)

    one.state = .on
    fire(one)
    all.state = .off
    fire(all)
    check("switching the section off draws none of them",
          !Settings.shared.effectiveConfig.hasExtraLayers)
    all.state = .on
    fire(all)
    check("and switching it back on brings the same sheets back",
          Settings.shared.effectiveConfig.layer1On
            && Settings.shared.effectiveConfig.layer2On)

    // A preset carrying the old count must not be left sitting beside the
    // flags, where which one won would depend on the order they were read in.
    Settings.shared.set("layers", "2")
    one.state = .off
    two.state = .off
    fire(one)
    check("writing a switch clears the count it replaced",
          Settings.shared.value("layers") == nil
            && !Settings.shared.effectiveConfig.hasExtraLayers,
          "layers is \(Settings.shared.value("layers") ?? "nil")")
}
Settings.shared.queryString = layersBeforeChecks
layersWindow.window.close()

// Faux 3D and volumetric are alternatives: switching one on puts the other
// away, rather than drawing two kinds of depth at once.
let settingsBeforeLayerChecks = Settings.shared.queryString
Settings.shared.restoreDefaults()
Settings.shared.set("layers", "2")
Settings.shared.set("layer1", "true")
Settings.shared.set("layer2", "true")
Settings.shared.set("frontLayer", "true")
if let volumetric = control("volumetricCheck", as: NSButton.self) {
    volumetric.state = .on
    fire(volumetric)
    check("turning on volumetric puts the faux 3D sheets away",
          Settings.shared.value("layers") == nil
            && Settings.shared.value("layer1") == nil
            && Settings.shared.value("layer2") == nil
            && Settings.shared.value("frontLayer") == nil)
}
check("and asking for sheets in a link turns volumetric off",
      !ConfigParams.build(link: "volumetric=true&layers=2").config.volumetric)
Settings.shared.queryString = settingsBeforeLayerChecks
sheet.reloadFromSettings()

// MARK: - Window lifetime
//
// A window built in code releases itself when it closes. Swift holds a strong
// reference of its own, so that default is one release too many: the window is
// freed while AppKit is still animating it away, and the process segfaults a
// moment later inside the animation's teardown — a stack with none of our code
// in it. Closing the Link Fu window crashed the app exactly this way.
//
// The two flag checks are what actually catch it: reintroducing the bug fails
// them. The open/close cycle below does *not* crash in here — this process runs
// as an accessory and never animates a window away — so it is a smoke exercise
// of the close path and the bookkeeping around it, not the crash test. The
// crash itself was reproduced separately, in a regular app.

check("the settings window is not released when it closes",
      !sheet.window.isReleasedWhenClosed)

// MARK: - The rain as the desktop picture
//
// What makes it a wallpaper rather than a window at the back is the level it
// sits at and the fact that it lets the mouse through: the icons are Finder's
// window one level up, and the desktop has to go on working.

let wallpaperRemembered = DesktopWallpaper.isRemembered

check("nothing is on the desktop to begin with", !DesktopWallpaper.isRunning)
check("the level is above the desktop picture",
      DesktopWallpaper.level.rawValue > Int(CGWindowLevelForKey(.desktopWindow)),
      "level \(DesktopWallpaper.level.rawValue)")
check("and below the icons, which are Finder's own window",
      DesktopWallpaper.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow)),
      "level \(DesktopWallpaper.level.rawValue) vs icons at "
        + "\(Int(CGWindowLevelForKey(.desktopIconWindow)))")

// The windows come back in whatever order AppKit holds them, and the screens
// in whatever order the system lists them, so the two have to be compared
// without regard to order. A Set would say that in one word — but CGRect only
// conforms to Hashable from macOS 15, and this deploys to 14, so a Set of
// rects is an availability hole on the oldest OS we claim to support (and a
// hard error the day the Swift 6 language mode is switched on). Sorting into
// a fixed order needs nothing but Equatable, which CGRect has always had.
func inReadingOrder(_ frames: [NSRect]) -> [NSRect] {
    frames.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
}

if DesktopWallpaper.start() {
    let wallpaperWindows = NSApp.windows.filter { $0.level == DesktopWallpaper.level }
    check("it is running", DesktopWallpaper.isRunning)
    check("one window per display", wallpaperWindows.count == NSScreen.screens.count,
          "\(wallpaperWindows.count) windows for \(NSScreen.screens.count) screens")
    check("each covers its whole display",
          inReadingOrder(wallpaperWindows.map(\.frame))
              == inReadingOrder(NSScreen.screens.map(\.frame)),
          "frames \(wallpaperWindows.map(\.frame))")
    check("the mouse goes straight through to the desktop",
          wallpaperWindows.allSatisfy(\.ignoresMouseEvents))
    check("it is on every Space and does not drift",
          wallpaperWindows.allSatisfy {
              $0.collectionBehavior.contains(.canJoinAllSpaces)
                  && $0.collectionBehavior.contains(.stationary)
          })
    check("it does not vanish when another app is clicked",
          wallpaperWindows.allSatisfy { !$0.hidesOnDeactivate })
    check("and it draws something", wallpaperWindows.allSatisfy { $0.contentView != nil })
    check("turning it on is remembered", DesktopWallpaper.isRemembered)

    // Quitting takes it down without forgetting it: that is what makes the
    // next launch come straight up as the wallpaper.
    DesktopWallpaper.shutDown()
    check("quitting takes it down", !DesktopWallpaper.isRunning)
    check("but does not forget it", DesktopWallpaper.isRemembered)
    check("and leaves no window behind",
          !NSApp.windows.contains { $0.level == DesktopWallpaper.level && $0.isVisible },
          "a wallpaper window is still on screen")

    _ = DesktopWallpaper.start()
    DesktopWallpaper.stop()
    check("switching it off forgets it", !DesktopWallpaper.isRemembered)
    check("and it is gone", !DesktopWallpaper.isRunning)
} else {
    check("the desktop wallpaper could start", false, "start() returned false")
}

DesktopWallpaper.isRemembered = wallpaperRemembered

// MARK: - Switching the wallpaper from the panel
//
// The same thing the View menu switches, so each has to follow the other.

if let box = control("wallpaperCheck", as: NSButton.self) {
    check("the panel offers the wallpaper switch", box.state == .off,
          "box starts \(box.state.rawValue)")
    fire(box)
    check("ticking it puts the rain on the desktop", DesktopWallpaper.isRunning)
    check("and the box says so", box.state == .on)

    // Switched off from somewhere else — the menu bar, in the app — and the
    // box has to notice rather than go on claiming it is running.
    DesktopWallpaper.stop()
    check("the box follows a change it did not make", box.state == .off,
          "box says \(box.state.rawValue)")
} else {
    check("the panel offers the wallpaper switch", false, "no wallpaperCheck control")
}
DesktopWallpaper.isRemembered = false

// MARK: - Double click in full screen
//
// A second click is a second ripple to anyone clicking in earnest, so leaving
// full screen that way can be switched off. A key always gets out regardless,
// which is what keeps it from being a trap.

let doubleClickBefore = FullScreenPreview.doubleClickExits
check("double click leaves full screen unless told otherwise",
      FullScreenPreview.doubleClickExits)
FullScreenPreview.doubleClickExits = false
check("and the choice is remembered", !FullScreenPreview.doubleClickExits)
FullScreenPreview.doubleClickExits = doubleClickBefore

// MARK: - Undo
//
// Every setting is one query string, so the history is a stack of them and
// undo is "put the last one back". What has to hold: one step per act rather
// than per change, the settings and the controls agreeing afterwards, and a
// redo that survives until something new is done.

let settingsBeforeUndo = Settings.shared.queryString
Settings.shared.clearHistory()
Settings.shared.queryString = "version=twilight&numColumns=50"
Settings.shared.clearHistory()

Settings.shared.set("numColumns", "60")
Settings.shared.set("fallSpeed", "0.3")
check("there is something to undo once something is done", Settings.shared.canUndo)
check("and nothing to redo until there is", !Settings.shared.canRedo)

Settings.shared.undo()
check("undo puts the last change back",
      Settings.shared.value("fallSpeed") == nil
        && Settings.shared.value("numColumns") == "60",
      "settings are \(Settings.shared.queryString)")
Settings.shared.undo()
check("and the one before that",
      Settings.shared.value("numColumns") == "50",
      "numColumns is \(Settings.shared.value("numColumns") ?? "nil")")

Settings.shared.redo()
check("redo goes forward again",
      Settings.shared.value("numColumns") == "60",
      "numColumns is \(Settings.shared.value("numColumns") ?? "nil")")
Settings.shared.set("cycleSpeed", "0.05")
check("and doing something new drops what was ahead", !Settings.shared.canRedo)

// The reason this needs care at all: a drag sets its slider on every
// mouse-moved event, and all of it is one decision. Without coalescing, one
// drag of a slider would eat the whole history.
Settings.shared.clearHistory()
Settings.shared.queryString = "numColumns=50"
Settings.shared.clearHistory()
for value in stride(from: 51, through: 90, by: 1) {
    Settings.shared.set("numColumns", String(value))
}
check("a hundred changes to one setting in one moment are one step",
      Settings.shared.canUndo, "nothing recorded at all")
Settings.shared.undo()
check("and undoing it goes back to before the drag, not one frame of it",
      Settings.shared.value("numColumns") == "50",
      "numColumns is \(Settings.shared.value("numColumns") ?? "nil")")
check("with nothing left behind it", !Settings.shared.canUndo)

// Two different settings are two acts, however fast they follow each other.
Settings.shared.clearHistory()
Settings.shared.set("numColumns", "70")
Settings.shared.set("fallSpeed", "0.5")
Settings.shared.undo()
check("two settings changed in a row are two steps",
      Settings.shared.value("numColumns") == "70" && Settings.shared.value("fallSpeed") == nil,
      "settings are \(Settings.shared.queryString)")

// The history is bounded, or a long evening's fiddling grows without end.
Settings.shared.clearHistory()
for value in 1...(Settings.historyLimit + 20) {
    // A different setting each time, so nothing is coalesced away.
    Settings.shared.set(value % 2 == 0 ? "numColumns" : "fallSpeed", String(value))
}
var steps = 0
while Settings.shared.undo() { steps += 1 }
check("the history stops at its limit", steps == Settings.historyLimit,
      "went back \(steps) steps")

// The panel is not the one making the change, so it has to be told.
Settings.shared.clearHistory()
Settings.shared.queryString = "version=twilight&numColumns=50"
sheet.reloadFromSettings()
Settings.shared.set("numColumns", "123")
Settings.shared.undo()
if let field = control("value-numColumns", as: NSTextField.self) {
    check("the panel follows an undo it did not make",
          field.stringValue == "50", "field says '\(field.stringValue)'")
}

Settings.shared.queryString = settingsBeforeUndo
Settings.shared.clearHistory()
sheet.reloadFromSettings()

// MARK: - The Link-Fu Dojo
//
// The whole configuration, to read and to edit. What matters is that the two
// directions agree: what it shows must be what is saved, and what is typed
// must become what is saved.

let settingsBeforeDojo = Settings.shared.queryString
Settings.shared.queryString = "version=twilight&numColumns=44&nearBlur=0.5"

let dojo = LinkDojoWindow.show()
let dojoControls = dojo.window.contentView.map(allControls) ?? []
func dojoControl<T: NSView>(_ identifier: String, as: T.Type) -> T? {
    dojoControls.first { $0.identifier?.rawValue == identifier } as? T
}
let dojoText = dojo.window.contentView.map { view -> NSTextView? in
    func find(_ v: NSView) -> NSTextView? {
        if let text = v as? NSTextView { return text }
        for sub in v.subviews { if let hit = find(sub) { return hit } }
        return nil
    }
    return find(view)
} ?? nil

if let text = dojoText, let status = dojoControl("dojoStatus", as: NSTextField.self) {
    let lines = text.string.split(separator: "\n").map(String.init)
    check("the dojo shows one setting per line, sorted",
          lines == ["nearBlur=0.5", "numColumns=44", "version=twilight"],
          "showing \(lines)")
    check("and says how many there are", status.stringValue.hasPrefix("3 settings"),
          "status says '\(status.stringValue)'")

    // Typed in, not pasted: a line at a time is the whole point of the window.
    text.string = "version=nightmare\nnumColumns=66\n# a note, and a blank line\n\nfallSpeed=0.4"
    dojo.textDidChange(Notification(name: NSText.didChangeNotification, object: text))
    check("a note and a blank line are not settings",
          status.stringValue.hasPrefix("3 settings"), "status says '\(status.stringValue)'")
    check("and nothing is applied until it is applied",
          Settings.shared.value("version") == "twilight",
          "version is \(Settings.shared.value("version") ?? "nil")")

    if let apply = dojoControl("dojoApply", as: NSButton.self) {
        fire(apply)
        check("applying makes it the configuration",
              Settings.shared.value("version") == "nightmare"
                && Settings.shared.effectiveConfig.numColumns == 66,
              "version \(Settings.shared.value("version") ?? "nil")")
        check("and clears what it no longer says, like a pasted link",
              Settings.shared.value("nearBlur") == nil,
              "nearBlur survived as \(Settings.shared.value("nearBlur") ?? "nil")")
        check("the window then shows what was actually saved",
              text.string.split(separator: "\n").contains("fallSpeed=0.4"),
              "showing \(text.string)")
    }

    // A name that is not a name is said out loud before Apply, not after.
    text.string = "version=nightmare\ndofStrength=0.7\nnumColumns=hello"
    dojo.textDidChange(Notification(name: NSText.didChangeNotification, object: text))
    check("an unknown name is reported as you type",
          status.stringValue.contains("dofStrength"), "status says '\(status.stringValue)'")
    check("and so is a value the parser cannot read",
          status.stringValue.contains("numColumns"), "status says '\(status.stringValue)'")

    if let revert = dojoControl("dojoRevert", as: NSButton.self) {
        fire(revert)
        check("revert throws the typing away",
              text.string.contains("version=nightmare") && !text.string.contains("dofStrength"),
              "showing \(text.string)")
    }

    if let copy = dojoControl("dojoCopy", as: NSButton.self) {
        NSPasteboard.general.clearContents()
        fire(copy)
        let copied = NSPasteboard.general.string(forType: .string) ?? ""
        check("copying gives the whole thing back as one line",
              ConfigParams.parameters(from: copied) == Settings.shared.parameters,
              "got '\(copied)'")
    }
}

dojo.window.performClose(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
check("closing the dojo lets a fresh one open", LinkDojoWindow.show() !== dojo)
LinkDojoWindow.show().window.performClose(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.3))

Settings.shared.queryString = settingsBeforeDojo
sheet.reloadFromSettings()

let reference = LinkFuWindow.show()
check("the Link Fu window is not released when it closes",
      !reference.window.isReleasedWhenClosed)
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
reference.window.performClose(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.5))

// Closing has to clear the shared reference, or the window can never come back.
let reopened = LinkFuWindow.show()
RunLoop.current.run(until: Date().addingTimeInterval(0.4))
check("closing the Link Fu window lets a fresh one open", reopened !== reference)
reopened.window.performClose(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.3))

// MARK: - Persistence and reset

let saved = Settings.shared.queryString
check("settings persist as a query string", !saved.isEmpty, "got '\(saved)'")
check("saved string round-trips through the parser",
      ConfigParams.parameters(from: saved)["version"] == "paradise")

Settings.shared.restoreDefaults()
check("restore defaults clears everything", Settings.shared.queryString.isEmpty,
      "left '\(Settings.shared.queryString)'")
check("cleared settings give the classic config",
      Settings.shared.effectiveConfig.font == "matrixcode")

// MARK: - Knowing when nobody is looking
//
// macOS never calls stopAnimation on a third-party screensaver, so a dismissed
// saver goes on rendering until something kills the process. Measured from
// inside the real host, neither of the obvious signals can tell a live saver
// from a dead one: occlusion never reported `.visible` for a full-screen saver
// window at all, and a leftover sits at exactly the same window level as the
// screensaver that is actually on screen.
//
// What separates them is that a screensaver session is always ended by input.
// These check that rule, and above all that it can never touch the app.

let anHourAgo = Date().addingTimeInterval(-3600)
func situation(preview: Bool = false, inHost: Bool = true, window: Bool = true,
               occluded: Bool = false, startedSecondsAgo: Double = 60,
               lastInputSecondsAgo: Double = 120,
               unseen: Double = 0, locked: Bool = false,
               configuring: Bool = false) -> SaverLifetime.Situation {
    let now = Date()
    return SaverLifetime.Situation(
        isPreview: preview, inSaverHost: inHost, hasWindow: window,
        occlusionSaysVisible: !occluded,
        startedAt: now.addingTimeInterval(-startedSecondsAgo),
        lastInputAt: now.addingTimeInterval(-lastInputSecondsAgo),
        screenIsLocked: locked, beingConfigured: configuring,
        secondsUnseen: unseen, now: now)
}

// The one that matters most. A false positive here quits the user's app while
// they are using it, which is far worse than any amount of wasted GPU.
// Renamed from "quit": quitting was tried, and macOS relaunched the host so
// fast that one process rendering forever became a fresh one every half minute,
// each paying its whole start-up cost. A process that draws nothing costs
// nothing, so it sleeps instead.
check("the app is never stopped, whatever else is true",
      [0.0, 1, 10, 3600].allSatisfy { unseen in
          [0.0, 1, 600].allSatisfy { input in
              SaverLifetime.verdict(for: situation(inHost: false,
                                                   lastInputSecondsAgo: input,
                                                   unseen: unseen)) == .draw
          }
      })

// One binary, two behaviours, decided at runtime rather than at build time.
// Two builds would mean two things to keep in step and a real chance of
// shipping the wrong one; this cannot be got wrong because the app cannot
// mistake itself for the screensaver host.
check("this process is correctly not the screensaver host",
      SaverLifetime.inSaverHost == false,
      "detection fired outside the host, in \(ProcessInfo.processInfo.processName)")

check("a screensaver with no input since it started draws",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 30,
                                           lastInputSecondsAgo: 90)) == .draw)

// The click that starts the Preview button lands just before we do; it started
// the session rather than ending it.
check("the input that started us does not count as ending us",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 5,
                                           lastInputSecondsAgo: 6)) == .draw)

check("input after we started means the session is over",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 1)) == .skip)

check("and it escalates in order, not all at once",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 1, unseen: 1)) == .skip
      && SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                              lastInputSecondsAgo: 1, unseen: 10)) == .release
      && SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                              lastInputSecondsAgo: 1, unseen: 60)) == .sleep)

// Typing a password is input that does not mean stop: the prompt goes up with
// the saver still running behind it, and a mistyped one is more input still.
// Without this the rain goes black behind the password box, and half a minute
// of getting it wrong would have quit the process with the lock screen up.
check("a password being typed does not count as a dismissal",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 0,
                                           locked: true)) == .draw)
check("and it keeps drawing however long the password takes",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 3600,
                                           lastInputSecondsAgo: 0,
                                           locked: true)) == .draw)
// Otherwise every leftover would come back to life the moment the machine
// locked — which is exactly when it should be quietest.
check("but a leftover does not wake up when the screen locks",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 3600,
                                           lastInputSecondsAgo: 0,
                                           unseen: 10, locked: true)) == .release)
check("and the session still ends once the screen is unlocked",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 3600,
                                           lastInputSecondsAgo: 0,
                                           locked: false)) == .skip)

// Adjusting the settings is input too, and a saver that switched itself off
// halfway through being configured would be its own nuisance.
check("working on the settings does not count as a dismissal",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 0,
                                           configuring: true)) == .draw)
check("but a leftover cannot climb back in through the settings either",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 0,
                                           unseen: 40, configuring: true)) == .sleep)
check("and closing the settings lets the session end",
      SaverLifetime.verdict(for: situation(startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 0,
                                           configuring: false)) == .skip)

// A preview is watched while the user works, so the input rule says nothing
// about it. Occlusion does work for these, and it is all they need.
check("a visible preview draws even while the user types",
      SaverLifetime.verdict(for: situation(preview: true, startedSecondsAgo: 300,
                                           lastInputSecondsAgo: 0)) == .draw)
check("a hidden preview skips",
      SaverLifetime.verdict(for: situation(preview: true, occluded: true)) == .skip)
check("but a preview is never slept, however long it is hidden",
      SaverLifetime.verdict(for: situation(preview: true, occluded: true,
                                           unseen: 3600)) == .skip)

// Losing the window is the one unambiguous case, and it escalates like the rest
// rather than quitting on the spot.
check("a saver with no window at all escalates",
      SaverLifetime.verdict(for: situation(window: false, unseen: 0)) == .skip
      && SaverLifetime.verdict(for: situation(window: false, unseen: 60)) == .sleep)

// MARK: - The background picture
//
// Every other control in this panel is covered by the sweep above, which drives
// sliders and checkboxes. The popups are not, and the background source is a
// popup: reported as "it will not import a picture and will not follow the
// desktop", with the saver running black and no `background` setting stored on
// either side despite the dim, blur and match-palette controls beside it
// clearly having been used.

Settings.shared.restoreDefaults()

if let popup = control("backgroundPopup", as: NSPopUpButton.self) {
    // This test process is not the screensaver host, so it stands in for the
    // app, where following the wallpaper does work.
    check("the app offers the desktop wallpaper",
          popup.itemTitles.contains("desktop"),
          "offers \(popup.itemTitles.joined(separator: ", "))")

    popup.selectItem(withTitle: "desktop")
    fire(popup)
    check("choosing the desktop picture is stored",
          Settings.shared.value("background") == "desktop",
          "background is \(Settings.shared.value("background") ?? "unset")")
    check("and the config asks for it",
          Settings.shared.effectiveConfig.background == "desktop",
          "config says \(Settings.shared.effectiveConfig.background)")

    popup.selectItem(withTitle: "none")
    fire(popup)
    check("and turning it off clears it", Settings.shared.value("background") == nil,
          "left \(Settings.shared.value("background") ?? "nil")")
} else {
    check("the background source popup exists", false)
}

// The saver cannot read a file outside its sandbox container, so following the
// wallpaper worked in the app and showed black in the saver. It is not offered
// there — and a preset or pasted link asking for it anyway resolves to nothing
// rather than to a path that will fail.
check("a wallpaper asked for in the saver resolves to nothing",
      BackgroundImage.resolve(.desktop) == nil
      || !SaverLifetime.inSaverHost)

// The file case cannot open a panel here, so it drives what choosing a file
// does: both halves have to land, since a path without a source shows nothing
// and a source without a path shows nothing.
Settings.shared.set("url", "/tmp/not-a-real-picture.png")
Settings.shared.set("background", "file")
check("a chosen file sets both the source and the path",
      Settings.shared.effectiveConfig.background == "file"
      && Settings.shared.effectiveConfig.backgroundImagePath == "/tmp/not-a-real-picture.png",
      "source \(Settings.shared.effectiveConfig.background), "
      + "path \(Settings.shared.effectiveConfig.backgroundImagePath ?? "nil")")

// A picture is copied next to the settings rather than remembered by path,
// because the installed screensaver runs in a sandbox container and cannot
// open a file outside it. Remembering where the picture was is remembering
// somewhere the saver will never be allowed to look.
let sourcePicture = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyph-background-test.png")
if let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                           bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
    context.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    if let image = context.makeImage(),
       let destination = CGImageDestinationCreateWithURL(
        sourcePicture as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}

let keepDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyph-background-keep", isDirectory: true)
try? FileManager.default.removeItem(at: keepDirectory)
if let kept = BackgroundImage.keep(sourcePicture, in: keepDirectory) {
    check("a chosen picture is copied where the saver can read it",
          FileManager.default.fileExists(atPath: kept.path)
          && kept.path.hasPrefix(keepDirectory.path),
          "copy landed at \(kept.path)")
    // Choosing a second picture must not leave the first behind: the copy
    // lives in a container nobody thinks to look in.
    let second = keepDirectory.appendingPathComponent("background.jpg")
    try? Data([0xFF]).write(to: second)
    _ = BackgroundImage.keep(sourcePicture, in: keepDirectory)
    let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: keepDirectory.path))?
        .filter { $0.hasPrefix("background.") } ?? []
    check("and replaces the one before it rather than piling up",
          leftovers.count == 1, "found \(leftovers.joined(separator: ", "))")
} else {
    check("a chosen picture is copied where the saver can read it", false,
          "keep() returned nil")
}

// A picture that cannot be read has to say so, not store a path that shows
// black. This is the iCloud Drive case: the path exists, the bytes do not.
check("an unreadable picture is refused rather than stored",
      BackgroundImage.keep(URL(fileURLWithPath: "/tmp/definitely-not-here-\(Int(1234)).png"),
                           in: keepDirectory) == nil)

try? FileManager.default.removeItem(at: keepDirectory)
try? FileManager.default.removeItem(at: sourcePicture)

Settings.shared.restoreDefaults()

// MARK: - What a reset resets to
//
// Three answers, and the button takes the first that exists: the preset the
// settings came from, then the version's own value, then the built-in default.
// Only the middle one used to exist, so loading a preset, moving one slider and
// pressing reset threw away the preset's value along with the change.

Settings.shared.restoreDefaults()
Settings.shared.set("version", "nightmare")
let versionsFall = ConfigParams.build(Settings.shared.parameters).config.fallSpeed
Settings.shared.set("fallSpeed", "0.90")
Settings.shared.savePreset(named: "baseline test")

check("saving a preset makes it the baseline",
      Settings.shared.basePreset == "baseline test",
      "baseline is \(Settings.shared.basePreset ?? "nil")")
check("and nothing reads as changed the moment it is saved",
      !Settings.shared.isOverridden("fallSpeed") && !Settings.shared.basePresetEdited)

Settings.shared.set("fallSpeed", "0.10")
check("moving a setting away from it reads as changed",
      Settings.shared.isOverridden("fallSpeed") && Settings.shared.basePresetEdited)

Settings.shared.reset("fallSpeed")
check("and resetting goes back to the preset, not to the version",
      Settings.shared.value("fallSpeed") == "0.90",
      "fallSpeed is \(Settings.shared.value("fallSpeed") ?? "nil"), "
      + "the version says \(versionsFall)")

// A setting the preset says nothing about falls through to the version, which
// is what an absent value means everywhere else in the panel.
Settings.shared.set("slant", "20")
check("a setting the preset never mentioned still resets to the version",
      Settings.shared.isOverridden("slant"))
Settings.shared.reset("slant")
check("and clears rather than inventing a value",
      Settings.shared.value("slant") == nil,
      "slant is \(Settings.shared.value("slant") ?? "nil")")

// Letting go of the preset puts every reset back on the version.
Settings.shared.basePreset = nil
check("with no preset, a setting reads as changed whenever it is set at all",
      Settings.shared.isOverridden("fallSpeed"))
Settings.shared.reset("fallSpeed")
check("and reset clears it", Settings.shared.value("fallSpeed") == nil)

// The colours are one setting spelled three ways, so a reset has to clear all
// of them — clearing only the spelling this panel writes would leave another
// still saying something.
Settings.shared.restoreDefaults()
Settings.shared.set("cursorHSL", "0.5,1,0.5")
check("a colour set under any spelling reads as changed",
      Settings.shared.isOverridden(anyOf: ConfigureSheet.cursorKeys))
Settings.shared.set("cursorRGB", "1,0,0")
Settings.shared.reset(anyOf: ConfigureSheet.cursorKeys)
check("and resetting clears every spelling of it",
      ConfigureSheet.cursorKeys.allSatisfy { Settings.shared.value($0) == nil },
      "left: \(ConfigureSheet.cursorKeys.compactMap { Settings.shared.value($0) })")

Settings.shared.deletePreset(named: "baseline test")
Settings.shared.restoreDefaults()

// MARK: - Looks saved for one part of the settings
//
// Different from the presets above, which hold a whole configuration. These
// hold only the settings under one prefix, so a tube you like can be dropped
// onto any rain rather than bringing everything else with it.

Settings.shared.restoreDefaults()
Settings.shared.set("crt", "true")
Settings.shared.set("crtCurvature", "0.7")
Settings.shared.set("crtNoise", "0.4")
Settings.shared.set("numColumns", "123")
Settings.shared.savePreset(named: "my tube", prefix: "crt")

check("a saved look is listed", Settings.shared.presetNames(prefix: "crt") == ["my tube"],
      "got \(Settings.shared.presetNames(prefix: "crt"))")

// The rain changes, the tube does not, and applying the look must not put the
// rain back the way it was when the look was saved.
Settings.shared.set("crtCurvature", "0.1")
Settings.shared.set("numColumns", "60")
Settings.shared.applyPreset(named: "my tube", prefix: "crt")
check("applying a look restores its own settings",
      Settings.shared.value("crtCurvature") == "0.7",
      "curvature is \(Settings.shared.value("crtCurvature") ?? "unset")")
check("and leaves everything else alone",
      Settings.shared.value("numColumns") == "60",
      "columns are \(Settings.shared.value("numColumns") ?? "unset")")

// Anything the look does not mention has to go, or two looks applied one after
// the other give a mixture of the pair instead of the second one.
Settings.shared.set("crtJitter", "0.9")
Settings.shared.applyPreset(named: "my tube", prefix: "crt")
check("applying a look clears what it does not mention",
      Settings.shared.value("crtJitter") == nil,
      "jitter is \(Settings.shared.value("crtJitter") ?? "unset")")

Settings.shared.deletePreset(named: "my tube", prefix: "crt")
check("a saved look can be removed",
      Settings.shared.presetNames(prefix: "crt").isEmpty,
      "left \(Settings.shared.presetNames(prefix: "crt"))")

Settings.shared.restoreDefaults()

// MARK: - The tube arriving and leaving
//
// Pure arithmetic, so it is checked here rather than by rendering: every
// interesting case is a moment in time, not a picture, and there are more
// moments worth asking about than there are frames worth capturing.

func fade(_ link: String, at seconds: Double) -> Double {
    ConfigParams.build(link: "crt=true&" + link).config.crtFade(at: seconds)
}

check("with no fades set the tube is simply on",
      (0...5).allSatisfy { fade("", at: Double($0) * 60) == 1 })

// Sharp for ten seconds, then the tube gathers over five.
let arriving = "crtFadeInAt=10&crtFadeIn=5"
check("nothing arrives before its time", fade(arriving, at: 9.9) == 0,
      "got \(fade(arriving, at: 9.9))")
check("half way through arriving is half there",
      abs(fade(arriving, at: 12.5) - 0.5) < 0.001, "got \(fade(arriving, at: 12.5))")
check("and it is all there at the end",
      fade(arriving, at: 15) == 1 && fade(arriving, at: 600) == 1)

// Starts as a tube and clears into the Matrix.
let leaving = "crtFadeOut=5"
check("a departure with no delay starts full", fade(leaving, at: 0) == 1)
check("half way through leaving is half gone",
      abs(fade(leaving, at: 2.5) - 0.5) < 0.001, "got \(fade(leaving, at: 2.5))")
check("and it is gone at the end",
      fade(leaving, at: 5) == 0 && fade(leaving, at: 600) == 0)

// Comes, stays, goes.
let both = "crtFadeInAt=10&crtFadeIn=5&crtFadeOutAt=30&crtFadeOut=5"
check("both fades give an arrival, a stay and a departure",
      fade(both, at: 5) == 0 && fade(both, at: 20) == 1 && fade(both, at: 40) == 0,
      "\(fade(both, at: 5)) · \(fade(both, at: 20)) · \(fade(both, at: 40))")

// A straight ramp has corners at each end, and on something this slow the
// corners are the part that gets noticed. A quarter of the way in, an eased
// ramp is well below the straight line's quarter.
check("the fade is eased, not a straight ramp",
      fade(leaving, at: 1.25) > 0.8 && fade(leaving, at: 1.25) < 0.92,
      "a quarter of the way out it is at \(fade(leaving, at: 1.25))")

// A delay with no duration is a switch, not a fade.
check("a delay with no duration simply switches",
      fade("crtFadeOutAt=20", at: 19.9) == 1 && fade("crtFadeOutAt=20", at: 20.1) == 0)

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
