import AppKit

/// The dive, in a window of its own (deep-matrix's, spelled as on the web).
///
/// Click a glyph and fly into it: its strokes open onto a rain of its own
/// behind it, the camera goes through, and that rain becomes the screen. Or let
/// it dive on its own, which is the only way the installed screensaver — which
/// never sees a click — can.
final class DiveWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: DiveWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var diveCheck: NSButton!
    private var autoCheck: NSButton!
    private var speedSlider: ValueSlider!
    private var columnsSlider: ValueSlider!
    private var slowSlider: ValueSlider!
    private var flashSlider: ValueSlider!
    private var holdSlider: ValueSlider!
    private var floorSlider: ValueSlider!
    private var autoMinSlider: ValueSlider!
    private var autoMaxSlider: ValueSlider!

    @discardableResult
    static func show() -> DiveWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let dive = DiveWindow()
        current = dive
        dive.window.makeKeyAndOrderFront(nil)
        return dive
    }

    static let width: CGFloat = 560
    static let height: CGFloat = 520

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: DiveWindow.width, height: DiveWindow.height),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Dive"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func settingsChanged() { reload() }

    func windowWillClose(_ notification: Notification) {
        if DiveWindow.current === self { DiveWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: DiveWindow.width, height: DiveWindow.height,
                          target: self, action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        diveCheck = form.heading("The dive", check: "on", "diveCheck")
        diveCheck.toolTip = "Click a glyph to fly into it, out into a rain of its own. "
            + "A click never reaches the installed screensaver, so there it needs "
            + "Dives on its own. Flat rain only: not in 3D or polar."
        _ = form.note("From deep-matrix: every glyph is a window onto a rain of its own.")
        autoCheck = form.check("Dives on its own", "diveAutoCheck", width: 260)
        autoCheck.toolTip = "Again and again, into well-lit glyphs near the middle, "
            + "carrying straight on into the next."
        speedSlider = form.slider("Speed", "diveSpeed", min: 0.05, max: 2)
        speedSlider.toolTip = "How fast a click flies in, and the auto-dive goes. "
            + "At 1 a dive takes four seconds."
        columnsSlider = form.slider("Columns inside", "diveColumns", min: 4, max: 120,
                                    decimals: 0)
        columnsSlider.toolTip = "Columns of the rain behind a glyph across it when the "
            + "dive begins, and so how far behind the glyph that rain lies."
        slowSlider = form.slider("Slow time", "diveSlow", min: 0, max: 1)
        slowSlider.toolTip = "How much the rain dived out of slows as its glyphs grow: "
            + "0 not at all, 1 to a stop."
        flashSlider = form.slider("Flash", "diveFlash", min: 0, max: 2)
        flashSlider.toolTip = "How brightly the picked glyph lights up, for a moment, "
            + "as the dive starts, so a click is seen to have been caught."
        holdSlider = form.slider("Hold glow", "diveHold", min: 0, max: 1)
        holdSlider.toolTip = "How low the chosen glyph may fade while it is flown into, "
            + "as a share of its brightness when picked: 1 not at all, 0 as the rain."
        floorSlider = form.slider("Floor", "diveFloor", min: 0, max: 1)
        floorSlider.toolTip = "How dark the rain seen through a glyph's strokes may go "
            + "as the glyph fades."

        form.gap()
        form.heading("The auto-dive picks glyphs")
        autoMinSlider = form.slider("At least", "diveAutoMin", min: 0, max: 1)
        autoMinSlider.toolTip = "How bright a glyph the auto-dive picks, at least, as a "
            + "share of the brightest it sees."
        autoMaxSlider = form.slider("At most", "diveAutoMax", min: 0, max: 1)
        autoMaxSlider.toolTip = "And at most."
    }

    func reload() {
        let config = settings.effectiveConfig
        diveCheck.state = config.dive ? .on : .off
        autoCheck.state = config.diveAuto ? .on : .off
        speedSlider.value = config.diveSpeed
        columnsSlider.value = config.diveColumns
        slowSlider.value = config.diveSlow
        flashSlider.value = config.diveFlash
        holdSlider.value = config.diveHold
        floorSlider.value = config.diveFloor
        autoMinSlider.value = config.diveAutoMin
        autoMaxSlider.value = config.diveAutoMax

        // Dimmed, never disabled — a look is assembled and then revealed.
        let on = config.dive
        form.inUse(autoCheck, on)
        for slider in [speedSlider, columnsSlider, slowSlider, flashSlider, holdSlider,
                       floorSlider] {
            slider?.isInUse = on
        }
        autoMinSlider.isInUse = on && config.diveAuto
        autoMaxSlider.isInUse = on && config.diveAuto
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        // The defaults are stored as nothing, so only a change is written down.
        func flag(_ key: String, _ button: NSButton) {
            settings.set(key, button.state == .on ? "true" : nil)
        }
        switch sender {
        case diveCheck: flag("dive", diveCheck)
        case autoCheck: flag("diveAuto", autoCheck)
        default: break
        }
        reload()
    }
}
