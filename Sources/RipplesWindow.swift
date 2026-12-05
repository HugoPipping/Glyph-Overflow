import AppKit

/// Rings and waves, in a window of their own.
///
/// Two quite different things are drawn here, and it is worth being plain about
/// which is which. The **ring** is this app's own: one expanding hoop of lit
/// cells in the rain's grid, fading as it goes. The **wave** is Rezmason's,
/// lifted out of the mirror effect — `sin(t * 40) / t`, a train of concentric
/// rings that both nudges the picture and brightens it, and reads as water
/// rather than as a lit hoop.
///
/// They once shared one switch, one timer and one speed, with a style saying
/// which of them played. Each has its own now, side by side, spelled as on the
/// web (deep-matrix); older settings are read into these on the way in.
final class RipplesWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: RipplesWindow?
    private let settings = Settings.shared

    /// The first follows the version's own ripple, a circle if it has none.
    static let shapes = ["the version's", "circle", "box"]

    private var form: FormLayout!
    private var ringsCheck: NSButton!
    private var ringClickCheck: NSButton!
    private var ringPointerCheck: NSButton!
    private var ringEverySlider: ValueSlider!
    private var shapePopup: NSPopUpButton!
    private var ringSpeedSlider: ValueSlider!
    private var ringWidthSlider: ValueSlider!

    private var wavesCheck: NSButton!
    private var waveClickCheck: NSButton!
    private var wavePointerCheck: NSButton!
    private var waveEverySlider: ValueSlider!
    private var waveSpeedSlider: ValueSlider!
    private var strengthSlider: ValueSlider!
    private var waveWidthSlider: ValueSlider!
    private var travelsCheck: NSButton!

    @discardableResult
    static func show() -> RipplesWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let ripples = RipplesWindow()
        current = ripples
        ripples.window.makeKeyAndOrderFront(nil)
        return ripples
    }

    static let width: CGFloat = 1080
    static let height: CGFloat = 430

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: RipplesWindow.width,
                                height: RipplesWindow.height),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Ripples"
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
        if RipplesWindow.current === self { RipplesWindow.current = nil }
    }

    private static let clickTip = "A click never reaches the installed screensaver — one "
        + "dismisses it — so this is for the app and the full screen view. In the full "
        + "screen view a double click goes full screen and back."
    private static let pointerTip = "Start it where the pointer is. With this off, each "
        + "click starts somewhere new at random."
    private static let everyTip = "Set off on their own, with nothing clicked — the only "
        + "kind the installed screensaver can ever show. 0 is never. The gap is jittered "
        + "a fifth either way so they do not arrive like a metronome, and each one lands "
        + "somewhere new."

    private func build() {
        form = FormLayout(width: RipplesWindow.width, height: RipplesWindow.height,
                          target: self, action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content
        let right = form.column(offsetBy: RipplesWindow.width / 2)

        // --- rings ---
        ringsCheck = form.heading("Rings", check: "on", "ripplesOnCheck")
        ringsCheck.toolTip = "Off silences every ring, and the version's own ripples, "
            + "without changing anything below."
        _ = form.note("This app's own: a hoop of lit glyphs spreading through the rain.")
        ringClickCheck = form.check("On a click", "ringOnClickCheck", width: 200)
        ringClickCheck.toolTip = RipplesWindow.clickTip
        ringPointerCheck = form.check("at the pointer", "ringAtPointerCheck", width: 200)
        ringPointerCheck.toolTip = RipplesWindow.pointerTip
        ringEverySlider = form.slider("On its own every (s)", "ringEvery",
                                      min: 0, max: 60, decimals: 0)
        ringEverySlider.toolTip = RipplesWindow.everyTip
        shapePopup = form.popup("Shape", RipplesWindow.shapes, "ringShapePopup")
        shapePopup.toolTip = "A circle, or a box the shape of the grid. The version's "
            + "follows its own ripples, so a ring looks like it belongs; a circle if it "
            + "has none."
        ringSpeedSlider = form.slider("Speed", "ringSpeed", min: 0.05, max: 3)
        ringSpeedSlider.toolTip = "How fast the hoop spreads. 1 is the pace of a version's "
            + "own ripple, six half-screens a second. A slow ring is given longer to live, "
            + "so it still reaches the edge before it fades."
        ringWidthSlider = form.slider("Width", "ringWidth", min: 0.02, max: 1)
        ringWidthSlider.toolTip = "How thick the hoop is, as a share of half the screen."

        // --- waves ---
        wavesCheck = right.heading("Waves", check: "on", "wavesOnCheck")
        wavesCheck.toolTip = "Off silences every wave without changing anything below."
        _ = right.note("Rezmason's water, from the mirror effect: it bends the whole "
                       + "finished picture, the photograph behind included.")
        waveClickCheck = right.check("On a click", "waveOnClickCheck", width: 200)
        waveClickCheck.toolTip = RipplesWindow.clickTip
        wavePointerCheck = right.check("at the pointer", "waveAtPointerCheck", width: 200)
        wavePointerCheck.toolTip = RipplesWindow.pointerTip
        waveEverySlider = right.slider("On its own every (s)", "waveEvery",
                                       min: 0, max: 60, decimals: 0)
        waveEverySlider.toolTip = RipplesWindow.everyTip
        waveSpeedSlider = right.slider("Speed", "waveSpeed", min: 0.05, max: 3)
        waveSpeedSlider.toolTip = "How fast the front travels outward. 1 is the speed it "
            + "was drawn at, and the box takes more than the knob reaches."
        strengthSlider = right.slider("Intensity", "waveStrength", min: 0, max: 3)
        strengthSlider.toolTip = "How hard the wave pushes — both the bend and the "
            + "brightening, which scale together, so turning it down gives a gentle "
            + "swell rather than a weak pulse. 1 is the original's own figure."
        waveWidthSlider = right.slider("Breadth", "waveWidth", min: 0.02, max: 0.6)
        waveWidthSlider.toolTip = "How broad the travelling wave is, as a share of the "
            + "screen's height: more rings riding together."
        travelsCheck = right.check("Travels outward from the click",
                                   "waveTravelsCheck", width: 280)
        travelsCheck.toolTip = "On, the ringing is carried in a packet that sits on the "
            + "wavefront: it starts at the click, moves outward, weakens as it spreads "
            + "and then goes entirely. Off is the film's own maths, which is a sinc — "
            + "not zero anywhere — so the instant a click lands the whole screen is "
            + "already ringing, and it reads as the screen being struck rather than a "
            + "place on it. Faithful, and the reason this switch exists."
    }

    func reload() {
        let config = settings.effectiveConfig
        ringsCheck.state = config.ripplesOn ? .on : .off
        ringClickCheck.state = config.ringOnClick ? .on : .off
        ringPointerCheck.state = config.ringAtPointer ? .on : .off
        ringEverySlider.value = config.ringEvery
        shapePopup.selectItem(withTitle: config.ringShape ?? RipplesWindow.shapes[0])
        ringSpeedSlider.value = config.ringSpeed
        ringWidthSlider.value = config.ringWidth

        wavesCheck.state = config.wavesOn ? .on : .off
        waveClickCheck.state = config.waveOnClick ? .on : .off
        wavePointerCheck.state = config.waveAtPointer ? .on : .off
        waveEverySlider.value = config.waveEvery
        waveSpeedSlider.value = config.waveSpeed
        strengthSlider.value = config.waveStrength
        waveWidthSlider.value = config.waveWidth
        travelsCheck.state = config.waveTravels ? .on : .off

        // Dimmed, never disabled — a look is assembled and then revealed.
        let rings = config.ripplesOn
        form.inUse([ringClickCheck], rings)
        ringEverySlider.isInUse = rings
        form.inUse(ringPointerCheck, rings && config.ringOnClick)
        let ringing = config.ringsPlay
        form.inUse(shapePopup, ringing)
        ringSpeedSlider.isInUse = ringing
        ringWidthSlider.isInUse = ringing

        let waves = config.wavesOn
        form.inUse([waveClickCheck], waves)
        waveEverySlider.isInUse = waves
        form.inUse(wavePointerCheck, waves && config.waveOnClick)
        let waving = config.wavesPlay
        waveSpeedSlider.isInUse = waving
        strengthSlider.isInUse = waving
        form.inUse(travelsCheck, waving)
        // The breadth is the travelling packet's; the film's own has none.
        waveWidthSlider.isInUse = waving && config.waveTravels
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        // The defaults are stored as nothing, so only a change from them is
        // written down.
        func flag(_ key: String, _ button: NSButton, defaultOn: Bool) {
            let on = button.state == .on
            settings.set(key, on == defaultOn ? nil : (on ? "true" : "false"))
        }
        switch sender {
        case ringsCheck: flag("ripplesOn", ringsCheck, defaultOn: true)
        case ringClickCheck: flag("ringOnClick", ringClickCheck, defaultOn: false)
        case ringPointerCheck: flag("ringAtPointer", ringPointerCheck, defaultOn: true)
        case wavesCheck: flag("wavesOn", wavesCheck, defaultOn: true)
        case waveClickCheck: flag("waveOnClick", waveClickCheck, defaultOn: false)
        case wavePointerCheck: flag("waveAtPointer", wavePointerCheck, defaultOn: true)
        case travelsCheck: flag("waveTravels", travelsCheck, defaultOn: true)
        case shapePopup:
            let index = shapePopup.indexOfSelectedItem
            settings.set("ringShape", index <= 0 ? nil : RipplesWindow.shapes[index])
        default:
            break
        }
        reload()
    }
}
