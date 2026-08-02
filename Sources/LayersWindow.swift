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

        func label(_ text: String, bold: Bool = false, width: CGFloat = 160) {
            let field = NSTextField(labelWithString: text)
            field.alignment = bold ? .left : .right
            if bold { field.font = .boldSystemFont(ofSize: 13) }
            field.frame = NSRect(x: bold ? labelX : labelX, y: y,
                                 width: bold ? 420 : width, height: 20)
            content.addSubview(field)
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
                    decimals: Int = 2) {
            label(title)
            let control = ValueSlider(key: key, min: min, max: max, decimals: decimals)
                { [weak self] key, value in self?.sliderChanged(key, value) }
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

        func sheet(_ title: String, prefix: String, sizeKey: String) {
            label(title, bold: true)
            y -= 26
            // Under 1 is bigger glyphs, over 1 is smaller: the multiple is of
            // the column count, and more columns means each glyph is smaller.
            slider("Size", key: sizeKey, min: 0.2, max: 5)
            slider("Brightness", key: "\(prefix)Brightness", min: 0.02, max: 1.5)
            slider("Fall speed", key: "\(prefix)FallSpeed", min: 0.05, max: 3)
            slider("Drop spacing", key: "\(prefix)Drops", min: 0.2, max: 5)
            slider("Glyph cycling", key: "\(prefix)CycleSpeed", min: 0.05, max: 3)
            slider("Blur", key: "\(prefix)Blur", min: 0, max: 1)
            y -= 10
        }

        sheet("Behind — first sheet", prefix: "layer1", sizeKey: "layer1Scale")
        sheet("Behind — second sheet", prefix: "layer2", sizeKey: "layer2Scale")
        sheet("In front", prefix: "front", sizeKey: "frontScale")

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
            // A sheet nobody has switched on should not look adjustable.
            let enabled: Bool
            if row.key.hasPrefix("layer1") { enabled = config.layers >= 1 }
            else if row.key.hasPrefix("layer2") { enabled = config.layers >= 2 }
            else { enabled = config.frontLayer }
            row.control.isEnabled = enabled
            row.columnsLabel?.textColor = enabled ? .secondaryLabelColor : .tertiaryLabelColor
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

    private func sliderChanged(_ key: String, _ value: Double) {
        settings.set(key, String(format: "%.2f", value))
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
