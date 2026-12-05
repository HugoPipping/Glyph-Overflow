import AppKit

/// The faux 3D layers, in a window of its own.
///
/// Six controls per sheet and three sheets, so it goes the same way the words
/// and clock did: its own window rather than more rows in a panel that is
/// already full.
///
/// Sizes are **multiples of the main column count**, not absolute numbers.
/// Absolute counts would come adrift the moment the main grid changed — set 80
/// columns, tune the layers, raise it to 200 and the stack no longer makes
/// sense. Each row shows what the multiple works out to.
final class LayersWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: LayersWindow?

    private let settings = Settings.shared

    private var allCheck: NSButton!
    private var layer1Check: NSButton!
    private var layer2Check: NSButton!
    private var frontCheck: NSButton!
    private var warningLabel: NSTextField!

    /// What was on when the whole section was switched off, so switching it
    /// back on brings the same stack back rather than a default one. Panel
    /// state, not a setting: it is worth exactly as long as the window is open.
    private var rememberedSheets: (one: Bool, two: Bool, front: Bool)?

    /// One row of controls, and the setting each writes to.
    private struct Row {
        let key: String
        let control: ValueSlider
        /// What a scale multiple works out to in columns — worth saying, since
        /// the number itself is a multiple of something set elsewhere.
        let columnsLabel: NSTextField?
    }
    private var rows: [Row] = []

    @discardableResult
    static func show() -> LayersWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let layers = LayersWindow()
        current = layers
        layers.window.makeKeyAndOrderFront(nil)
        return layers
    }

    // Wider and taller since each sheet got a colour of its own: one row more
    // per sheet, with the hue beside the amount rather than under it, which
    // keeps the window short enough for a laptop's screen.
    private static let width: CGFloat = 870
    private static let height: CGFloat = 844

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: LayersWindow.width,
                                height: LayersWindow.height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        window.title = "Faux 3D"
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
        if LayersWindow.current === self { LayersWindow.current = nil }
    }

    // MARK: - Layout

    private func build() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: LayersWindow.width,
                                           height: LayersWindow.height))
        window.contentView = content

        var y: CGFloat = LayersWindow.height - 44
        let labelX: CGFloat = 20
        let controlX: CGFloat = 190

        @discardableResult
        func label(_ text: String, bold: Bool = false, width: CGFloat = 160)
            -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = bold ? .left : .right
            if bold { field.font = .boldSystemFont(ofSize: 13) }
            field.frame = NSRect(x: bold ? labelX : labelX, y: y,
                                 width: bold ? 420 : width, height: 20)
            content.addSubview(field)
            return field
        }

        /// A slider on the same row as a switch, to its right.
        func beside(_ title: String, key: String, tip: String) {
            let x = controlX + 260
            let name = NSTextField(labelWithString: title)
            name.alignment = .right
            name.frame = NSRect(x: x, y: y, width: 90, height: 20)
            content.addSubview(name)
            let control = ValueSlider(key: key, min: 0, max: 1, decimals: 2)
                { [weak self] key, text in self?.sliderChanged(key, text) }
            control.rowLabel = name
            control.toolTip = tip
            control.place(in: content, x: x + 98, y: y, width: 300)
            rows.append(Row(key: key, control: control, columnsLabel: nil))
        }

        let blurb = NSTextField(wrappingLabelWithString:
            "Flat sheets of rain behind and in front of the main one, each at its own "
            + "scale, brightness and speed. Sizes are multiples of the main column count, "
            + "so the stack stays in proportion when you change it.")
        blurb.frame = NSRect(x: labelX, y: y - 22, width: LayersWindow.width - 40, height: 44)
        blurb.font = .systemFont(ofSize: 11)
        blurb.textColor = .secondaryLabelColor
        content.addSubview(blurb)
        y -= 62

        // One switch for the section and one for each sheet, the way the Screen
        // window is arranged. There used to be a popup here counting the sheets
        // behind — none, one, two — which meant the far sheet could not be had
        // without the near one, and which read as an odd exception next to a
        // checkbox for the sheet in front.
        allCheck = NSButton(checkboxWithTitle: "Show the extra sheets",
                            target: self, action: #selector(changed(_:)))
        allCheck.identifier = .init("layersOnCheck")
        allCheck.font = .boldSystemFont(ofSize: 13)
        allCheck.frame = NSRect(x: labelX, y: y, width: 420, height: 22)
        allCheck.toolTip = "Off draws none of them. Switching it back on brings back "
            + "whichever sheets were up before."
        content.addSubview(allCheck)
        // Opacity for the whole stack, on the switch's own row.
        let opacityTip = "How much the nearer layers' glyphs cover the rain behind them: a "
            + "lit glyph's strokes wholly, a fading one less. 0 adds every layer's light "
            + "together, as the film's own rain does."
        beside("Opacity", key: "glyphOpacity", tip: opacityTip)
        y -= 38

        func sectionCheck(_ title: String, _ name: String, _ tip: String) -> NSButton {
            let check = NSButton(checkboxWithTitle: title,
                                 target: self, action: #selector(changed(_:)))
            check.identifier = .init(name)
            check.font = .boldSystemFont(ofSize: 13)
            check.frame = NSRect(x: labelX, y: y, width: 420, height: 22)
            check.toolTip = tip
            content.addSubview(check)
            return check
        }

        func slider(_ title: String, key: String, min: Double, max: Double,
                    decimals: Int = 2, reversed: Bool = false, note: String? = nil) {
            let name = label(title)
            let control = ValueSlider(key: key, min: min, max: max, decimals: decimals,
                                      reversed: reversed)
                { [weak self] key, text in self?.sliderChanged(key, text) }
            control.rowLabel = name
            control.toolTip = note
            control.place(in: content, x: controlX, y: y, width: 300)

            var columnsLabel: NSTextField?
            if key.hasSuffix("Scale") {
                let label = NSTextField(labelWithString: "")
                label.frame = NSRect(x: controlX + 310, y: y - 2, width: 110, height: 20)
                label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                label.textColor = .secondaryLabelColor
                content.addSubview(label)
                columnsLabel = label
            }

            rows.append(Row(key: key, control: control, columnsLabel: columnsLabel))
            y -= 28
        }

        // The sheet's own colour: how much, and beside it the hue. Spelled as
        // on the web, where the sheet in front is `layer0`.
        func colour(_ prefix: String) {
            let name = label("Own colour")
            let amount = ValueSlider(key: "\(prefix)Tint", min: 0, max: 1, decimals: 2)
                { [weak self] key, text in self?.sliderChanged(key, text) }
            amount.rowLabel = name
            amount.toolTip = "How much of the sheet's light is turned to a colour of its "
                + "own, keeping how bright and how white it is. 0 keeps the palette's "
                + "colours. Its glow takes the colour too."
            amount.place(in: content, x: controlX, y: y, width: 300)
            rows.append(Row(key: amount.key, control: amount, columnsLabel: nil))

            let hueX = controlX + 310
            let hueName = NSTextField(labelWithString: "Hue")
            hueName.alignment = .right
            hueName.frame = NSRect(x: hueX, y: y, width: 40, height: 20)
            content.addSubview(hueName)
            let hue = ValueSlider(key: "\(prefix)TintHue", min: 0, max: 360, decimals: 0)
                { [weak self] key, text in self?.sliderChanged(key, text) }
            hue.rowLabel = hueName
            hue.toolTip = "The sheet's colour, round the colour wheel: 0 red, 60 yellow, "
                + "120 green, 180 cyan, 240 blue, 300 magenta."
            hue.place(in: content, x: hueX + 48, y: y, width: 300)
            rows.append(Row(key: hue.key, control: hue, columnsLabel: nil))
            y -= 28
        }

        // The size slider runs the way the sheet's own depth does, which is not
        // the same direction for a sheet behind and a sheet in front.
        //
        // The number underneath is a multiple of the main column count, and
        // more columns means smaller glyphs — so the number counts *smallness*,
        // and a slider that follows it raw would make "more" mean "less" on
        // every one of these rows. What the eye reads instead is distance: drag
        // a sheet behind further right and it goes further back, drag the sheet
        // in front further right and it comes further forward. Both are "more
        // of what this sheet is for", which is what a slider ought to mean.
        //
        // So the two behind keep the raw sense and the one in front is
        // mirrored. Only the knob moves; the stored multiple is untouched, so
        // links and presets are unaffected either way.
        func sheet(_ title: String, prefix: String, sizeKey: String, inFront: Bool,
                   check name: String, tip: String) -> NSButton {
            let check = sectionCheck(title, name, tip)
            if inFront {
                beside("Opacity", key: "layer0Opacity",
                       tip: "How much its glyphs hide what's behind them. 0: their light adds "
                          + "to it; 1: they cover it.")
            }
            y -= 26
            // A sheet behind reaches twelve, where the knob is doing the work
            // a dense backdrop wants at a modest main grid; the box goes to
            // twenty-four. The sheet in front keeps the old five, because it is
            // nearer than the rain by definition and everything it is for lives
            // below one.
            slider("Sheet scale", key: sizeKey, min: 0.2, max: inFront ? 5 : 12,
                   reversed: inFront,
                   note: inFront
                     ? "Right brings the sheet forward: fewer, larger glyphs. The number "
                       + "is a multiple of the main column count, so it falls as the "
                       + "sheet comes nearer."
                     : "Right pushes the sheet further back: more, smaller glyphs. The "
                       + "number is a multiple of the main column count. The box takes up "
                       + "to 24 if the knob is not enough.")
            slider("Brightness", key: "\(prefix)Brightness", min: 0.02, max: 1.5,
                   note: "A sheet that is meant to sit behind the rain has to be dimmer "
                       + "than it, or it reads as a second wall rather than as distance.")
            slider("Fall speed", key: "\(prefix)FallSpeed", min: 0.05, max: 3,
                   note: "A multiple of the main fall speed. Slower reads as further "
                       + "away, which is most of what makes a flat sheet look deep.")
            slider("Drop spacing", key: "\(prefix)Drops", min: 0.2, max: 5,
                   note: "How far apart the drops are. Sparser keeps a distant sheet "
                       + "from becoming a second wall of noise.")
            slider("Glyph cycling", key: "\(prefix)CycleSpeed", min: 0.05, max: 3,
                   note: "A multiple of the main cycling speed — how often a glyph "
                       + "changes into another.")
            slider("Blur", key: "\(prefix)Blur", min: 0, max: 1,
                   note: "0 is perfectly sharp. Every glyph on the sheet is blurred by "
                       + "the same amount, since a flat sheet has only one distance. The "
                       + "knob stops at 1; type up to 8 in the box for a smear.")
            colour(inFront ? "layer0" : prefix)
            y -= 10
            return check
        }

        layer1Check = sheet("Behind — first sheet", prefix: "layer1",
                            sizeKey: "layer1Scale", inFront: false,
                            check: "layer1Check",
                            tip: "The nearer of the two sheets behind the rain.")
        layer2Check = sheet("Behind — second sheet", prefix: "layer2",
                            sizeKey: "layer2Scale", inFront: false,
                            check: "layer2Check",
                            tip: "The further of the two. It can be had on its own: the "
                               + "two sheets are independent now, not a count.")
        frontCheck = sheet("In front", prefix: "front", sizeKey: "frontScale", inFront: true,
                           check: "frontLayerCheck",
                           tip: "Large, out-of-focus glyphs drifting across everything "
                              + "else.")

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = .systemOrange
        warningLabel.frame = NSRect(x: labelX, y: 18, width: LayersWindow.width - 40, height: 18)
        content.addSubview(warningLabel)
    }

    // MARK: - Sync

    func reload() {
        let config = settings.effectiveConfig

        let anySheet = config.hasExtraLayers
        allCheck.state = anySheet ? .on : .off
        layer1Check.state = config.layer1On ? .on : .off
        layer2Check.state = config.layer2On ? .on : .off
        frontCheck.state = config.frontLayer ? .on : .off
        // Dimmed, never disabled: a stack can be assembled with the section
        // switched off and then revealed. Same rule as everywhere else.
        for check in [layer1Check, layer2Check, frontCheck] {
            check?.alphaValue = anySheet ? 1 : FormLayout.dimmed
        }

        for row in rows {
            let value = LayersWindow.value(of: row.key, in: config)
            row.control.value = value
            let columns = Int((Double(config.numColumns) * value).rounded())
            row.columnsLabel?.stringValue = String(format: "%d columns", columns)
            // A sheet nobody has switched on should not look as though it is
            // doing anything — but it stays adjustable, so a stack can be set
            // up and then revealed rather than switched on and then fixed.
            var inUse: Bool
            if row.key == "glyphOpacity" { inUse = config.layer1On || config.layer2On }
            else if row.key == "layer0Opacity" { inUse = config.frontLayer }
            else if row.key.hasPrefix("layer1") { inUse = config.layer1On }
            else if row.key.hasPrefix("layer2") { inUse = config.layer2On }
            else { inUse = config.frontLayer }
            // A colour reaches the picture only through the palette, and a hue
            // only once there is some of its colour.
            if row.key.hasSuffix("Tint") || row.key.hasSuffix("TintHue") {
                inUse = inUse && config.effectColoursByPalette
            }
            if row.key.hasSuffix("TintHue") {
                let amountKey = String(row.key.dropLast(3))
                inUse = inUse && LayersWindow.value(of: amountKey, in: config) > 0
            }
            row.control.isInUse = inUse
            row.columnsLabel?.alphaValue = inUse ? 1 : FormLayout.dimmed
        }

        warningLabel.stringValue = config.hasExtraLayers && settings.value("volumetric") != nil
            ? "Volumetric 3D is switched off while these layers are on — they are two "
              + "different kinds of depth, and running both is neither."
            : ""
    }

    /// Reading a slider's value out of the config by name, so the rows can be
    /// declared as a list rather than as eighteen near-identical properties.
    private static func value(of key: String, in config: MatrixConfig) -> Double {
        switch key {
        case "layer1Scale": return config.layer1Scale
        case "layer1Brightness": return config.layer1Brightness
        case "layer1FallSpeed": return config.layer1FallSpeed
        case "layer1Drops": return config.layer1Drops
        case "layer1CycleSpeed": return config.layer1CycleSpeed
        case "layer1Blur": return config.layer1Blur
        case "layer2Scale": return config.layer2Scale
        case "layer2Brightness": return config.layer2Brightness
        case "layer2FallSpeed": return config.layer2FallSpeed
        case "layer2Drops": return config.layer2Drops
        case "layer2CycleSpeed": return config.layer2CycleSpeed
        case "layer2Blur": return config.layer2Blur
        case "frontScale": return config.frontScale
        case "frontBrightness": return config.frontBrightness
        case "frontFallSpeed": return config.frontFallSpeed
        case "frontDrops": return config.frontDrops
        case "frontCycleSpeed": return config.frontCycleSpeed
        case "frontBlur": return config.frontBlur
        case "glyphOpacity": return config.glyphOpacity
        case "layer0Opacity": return config.layer0Opacity
        case "layer0Tint": return config.layer0Tint
        case "layer0TintHue": return config.layer0TintHue
        case "layer1Tint": return config.layer1Tint
        case "layer1TintHue": return config.layer1TintHue
        case "layer2Tint": return config.layer2Tint
        case "layer2TintHue": return config.layer2TintHue
        default: return 1
        }
    }

    // MARK: - Actions

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        // Two kinds of depth at once is neither.
        reload()
        NotificationCenter.default.post(name: Settings.didChange, object: nil)
    }

    /// Writes all three switches at once, and clears the old count.
    ///
    /// The count has to go every time: a link or preset carrying `layers=2` is
    /// still in the settings, and leaving it beside a `layer1=false` would make
    /// what happens depend on which of the two was read last. Written together,
    /// there is only ever one answer.
    private func setSheets(one: Bool, two: Bool, front: Bool) {
        settings.set("layers", nil)
        settings.set("layer1", one ? "true" : nil)
        settings.set("layer2", two ? "true" : nil)
        settings.set("frontLayer", front ? "true" : nil)
        // Two kinds of depth at once is neither; asking for sheets turns the
        // volumetric mode off rather than quietly ignoring one of them.
        if one || two || front { settings.set("volumetric", nil) }
    }

    @objc private func changed(_ sender: NSControl) {
        if sender === allCheck {
            if allCheck.state == .on {
                // Back to whatever was up before it was switched off. With
                // nothing to go back to — the window was opened with the whole
                // section off — the near sheet is the one to start from.
                let back = rememberedSheets ?? (one: true, two: false, front: false)
                setSheets(one: back.one, two: back.two, front: back.front)
            } else {
                let config = settings.effectiveConfig
                rememberedSheets = (config.layer1On, config.layer2On, config.frontLayer)
                setSheets(one: false, two: false, front: false)
            }
        } else if sender === layer1Check || sender === layer2Check || sender === frontCheck {
            setSheets(one: layer1Check.state == .on,
                      two: layer2Check.state == .on,
                      front: frontCheck.state == .on)
        } else if let key = sender.identifier?.rawValue,
                  let row = rows.first(where: { $0.key == key }) {
            settings.set(key, ValueSlider.format(row.control.value,
                                                 decimals: row.control.decimals))
        }
        reload()
    }
}
