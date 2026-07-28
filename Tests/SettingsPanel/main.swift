import AppKit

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

// MARK: - Structure

check("five popups (version, glyph set, effect, rotation, presets)", popups.count == 5,
      "found \(popups.count)")
check("nine sliders", sliders.count == 9, "found \(sliders.count)")
check("two editable text fields", fields.count == 2, "found \(fields.count)")
check("every named control is reachable by identifier",
      ["versionPopup", "fontPopup", "effectPopup", "rotationPopup", "presetPopup",
       "volumetricCheck", "introCheck", "cursorWell", "glintWell",
       "linkField", "extraField"].allSatisfy { name in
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

let interactive = controls.filter { !($0 is NSTextField) || ($0 as? NSTextField)?.isEditable == true }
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
check("no interactive controls overlap", overlaps.isEmpty,
      overlaps.prefix(3).joined(separator: "; "))

let outside = controls.filter { !content.bounds.contains(rect($0)) }
check("every control fits inside the panel", outside.isEmpty,
      outside.prefix(3).map { "\(type(of: $0))\(NSStringFromRect(rect($0)))" }
        .joined(separator: "; "))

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
    slider.doubleValue = 1.25
    fire(slider)
    check("slider writes its parameter",
          Settings.shared.value("fallSpeed") == "1.25",
          "got \(Settings.shared.value("fallSpeed") ?? "nil")")
    check("slider value reaches the built config",
          abs(Settings.shared.effectiveConfig.fallSpeed - 1.25) < 1e-9,
          "fallSpeed is \(Settings.shared.effectiveConfig.fallSpeed)")
}

if let columns = sliders.first(where: { $0.identifier?.rawValue == "numColumns" }) {
    columns.doubleValue = 137.6
    fire(columns)
    check("integer slider rounds rather than writing a decimal",
          Settings.shared.value("numColumns") == "138",
          "got \(Settings.shared.value("numColumns") ?? "nil")")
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
}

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

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
