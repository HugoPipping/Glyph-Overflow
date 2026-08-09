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

    private var countPopup: NSPopUpButton!
    private var frontCheck: NSButton!
    private var warningLabel: NSTextField!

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

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 760),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        window.title = "Faux 3D"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if LayersWindow.current === self { LayersWindow.current = nil }
    }

    // MARK: - Layout

    private func build() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 760))
        window.contentView = content

        var y: CGFloat = 760 - 44
        let labelX: CGFloat = 20
        let labelWidth: CGFloat = 160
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

        let blurb = NSTextField(wrappingLabelWithString:
            "Flat sheets of rain behind and in front of the main one, each at its own "
            + "scale, brightness and speed. Sizes are multiples of the main column count, "
            + "so the stack stays in proportion when you change it.")
        blurb.frame = NSRect(x: labelX, y: y - 22, width: 580, height: 44)
        blurb.font = .systemFont(ofSize: 11)
        blurb.textColor = .secondaryLabelColor
        content.addSubview(blurb)
        y -= 62

        label("Sheets behind")
        countPopup = NSPopUpButton(frame: NSRect(x: controlX, y: y - 3, width: 120, height: 26))
        countPopup.addItems(withTitles: ["none", "one", "two"])
        countPopup.target = self
        countPopup.action = #selector(changed(_:))
        countPopup.identifier = .init("layerCountPopup")
        content.addSubview(countPopup)

        frontCheck = NSButton(checkboxWithTitle: "A sheet in front",
                              target: self, action: #selector(changed(_:)))
        frontCheck.identifier = .init("frontLayerCheck")
        frontCheck.frame = NSRect(x: controlX + 140, y: y, width: 200, height: 22)
        frontCheck.toolTip = "Large, out-of-focus glyphs drifting across everything else."
        content.addSubview(frontCheck)
        y -= 38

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
        func sheet(_ title: String, prefix: String, sizeKey: String, inFront: Bool) {
            label(title, bold: true)
            y -= 26
            slider("Sheet scale", key: sizeKey, min: 0.2, max: 5, reversed: inFront,
                   note: inFront
                     ? "Right brings the sheet forward: fewer, larger glyphs. The number "
                       + "is a multiple of the main column count, so it falls as the "
                       + "sheet comes nearer."
                     : "Right pushes the sheet further back: more, smaller glyphs. The "
                       + "number is a multiple of the main column count.")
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
            y -= 10
        }

        sheet("Behind — first sheet", prefix: "layer1", sizeKey: "layer1Scale", inFront: false)
        sheet("Behind — second sheet", prefix: "layer2", sizeKey: "layer2Scale", inFront: false)
        sheet("In front", prefix: "front", sizeKey: "frontScale", inFront: true)

        warningLabel = NSTextField(labelWithString: "")
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = .systemOrange
        warningLabel.frame = NSRect(x: labelX, y: 18, width: 580, height: 18)
        content.addSubview(warningLabel)
    }

    // MARK: - Sync

    func reload() {
        let config = settings.effectiveConfig

        countPopup.selectItem(at: max(0, min(2, config.layers)))
        frontCheck.state = config.frontLayer ? .on : .off

        for row in rows {
            let value = LayersWindow.value(of: row.key, in: config)
            row.control.value = value
            let columns = Int((Double(config.numColumns) * value).rounded())
            row.columnsLabel?.stringValue = String(format: "%d columns", columns)
            // A sheet nobody has switched on should not look as though it is
            // doing anything — but it stays adjustable, so a stack can be set
            // up and then revealed rather than switched on and then fixed.
            let inUse: Bool
            if row.key.hasPrefix("layer1") { inUse = config.layers >= 1 }
            else if row.key.hasPrefix("layer2") { inUse = config.layers >= 2 }
            else { inUse = config.frontLayer }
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

    @objc private func changed(_ sender: NSControl) {
        if sender === countPopup {
            let count = countPopup.indexOfSelectedItem
            settings.set("layers", count == 0 ? nil : String(count))
            // Two kinds of depth at once is neither; asking for sheets turns
            // the volumetric mode off rather than quietly ignoring one of them.
            if count > 0 { settings.set("volumetric", nil) }
        } else if sender === frontCheck {
            settings.set("frontLayer", frontCheck.state == .on ? "true" : nil)
            if frontCheck.state == .on { settings.set("volumetric", nil) }
        } else if let key = sender.identifier?.rawValue,
                  let row = rows.first(where: { $0.key == key }) {
            settings.set(key, String(format: "%.2f", row.control.value))
        }
        reload()
    }
}
