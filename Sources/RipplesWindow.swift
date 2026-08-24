import AppKit

/// Ripples, in a window of its own.
///
/// They used to be three rows under a "Clicking" heading on the main page, and
/// three was already the most that page could carry. There are six now — two
/// kinds of ripple, what sets them off, and how hard — so they go the way the
/// clock and the sheets went before them.
///
/// Two quite different things are drawn here, and it is worth being plain about
/// which is which. The **ring** is this app's own: one expanding hoop of lit
/// cells in the rain's grid, one cell thick, fading as it goes. The **wave** is
/// Rezmason's, lifted out of the mirror effect — `sin(t * 40) / t`, a train of
/// concentric rings that both nudges the picture and brightens it, and reads as
/// water rather than as a lit hoop.
final class RipplesWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: RipplesWindow?
    private let settings = Settings.shared

    /// Written the way they read; the parameter takes the same words.
    static let styles = ["ring", "wave", "both"]

    private var form: FormLayout!
    private var onCheck: NSButton!
    private var atPointerCheck: NSButton!
    private var stylePopup: NSPopUpButton!
    private var speedSlider: ValueSlider!
    private var strengthSlider: ValueSlider!
    private var travelsCheck: NSButton!
    private var everySlider: ValueSlider!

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

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 510),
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

    private func build() {
        form = FormLayout(width: 560, height: 510, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        form.heading("What sets one off")
        onCheck = form.check("A click", "clickRippleCheck", width: 200)
        onCheck.toolTip = "A click never reaches the installed screensaver — one "
            + "dismisses it — so this is for the app and the full screen view. In the "
            + "full screen view a double click goes full screen and back."
        atPointerCheck = form.check("at the pointer", "clickAtPointerCheck", width: 200)
        atPointerCheck.toolTip = "Start it where the pointer is. With this off, each "
            + "click starts somewhere new at random."
        everySlider = form.slider("On its own every (s)", "autoRippleEvery",
                                  min: 0, max: 60, decimals: 0)
        everySlider.toolTip = "Ripples that set themselves off, with nothing clicked — "
            + "which is the only kind the installed screensaver can ever show. 0 is "
            + "never. The gap is jittered a fifth either way so they do not arrive like "
            + "a metronome, and each one lands somewhere new."

        form.gap()
        form.heading("What one looks like")
        stylePopup = form.popup("Style", RipplesWindow.styles, "rippleStylePopup")
        stylePopup.toolTip = "ring is this app's own: one expanding hoop of lit glyphs. "
            + "wave is Rezmason's, taken out of the mirror effect — a train of "
            + "concentric rings that bends the picture as well as brightening it, and "
            + "reads as water. both fires them together."
        speedSlider = form.slider("Speed", "clickRippleSpeed", min: 0.05, max: 1)
        speedSlider.toolTip = "How fast the front travels outward. A multiplier: 1 is "
            + "the speed it was drawn at, and the box will take more than the knob "
            + "reaches. It sets the pace of both kinds."
        strengthSlider = form.slider("Wave intensity", "clickWaveStrength",
                                     min: 0, max: 3)
        strengthSlider.toolTip = "How hard the wave pushes — both the bend and the "
            + "brightening, which scale together, so turning it down gives a gentle "
            + "swell rather than a weak pulse. 1 is the original's own figure."

        travelsCheck = form.check("Travels outward from the click",
                                  "clickWaveTravelsCheck", width: 280)
        travelsCheck.toolTip = "On, the ringing is carried in a packet that sits on the "
            + "wavefront: it starts at the click, moves outward, weakens as it spreads "
            + "and then goes entirely. Off is the film's own maths, which is a sinc — "
            + "not zero anywhere — so the instant a click lands the whole screen is "
            + "already ringing, and it reads as the screen being struck rather than a "
            + "place on it. Faithful, and the reason this switch exists."

        _ = form.note("The wave is drawn over the finished picture, so it ripples "
                      + "whatever the effect drew — the background photograph "
                      + "included. The original had a camera behind the code and "
                      + "rippled only the code; with no camera, water over the glass "
                      + "is the better answer.")
    }

    func reload() {
        let config = settings.effectiveConfig
        onCheck.state = config.clickRipples ? .on : .off
        atPointerCheck.state = config.clickRipplesAtPointer ? .on : .off
        stylePopup.selectItem(withTitle:
            RipplesWindow.styles.contains(config.clickRippleStyle)
                ? config.clickRippleStyle : "ring")
        speedSlider.value = config.clickRippleSpeed
        strengthSlider.value = config.clickWaveStrength
        everySlider.value = config.autoRippleEvery

        // Dimmed, never disabled — a look is assembled and then revealed.
        let anything = config.clickRipples || config.autoRippleEvery > 0
        form.inUse(atPointerCheck, config.clickRipples)
        form.inUse(stylePopup, anything)
        speedSlider.isInUse = anything
        let waving = anything && config.clickRippleStyle != "ring"
        strengthSlider.isInUse = waving
        travelsCheck.state = config.clickWaveTravels ? .on : .off
        form.inUse(travelsCheck, waving)
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case onCheck:
            settings.set("clickRipples", onCheck.state == .on ? "true" : nil)
        case atPointerCheck:
            settings.set("clickRipplesAtPointer",
                         atPointerCheck.state == .on ? nil : "false")
        case travelsCheck:
            // On is the default, so it is off that has to be written.
            settings.set("clickWaveTravels",
                         travelsCheck.state == .on ? nil : "false")
        case stylePopup:
            let title = stylePopup.titleOfSelectedItem ?? "ring"
            settings.set("clickRippleStyle", title == "ring" ? nil : title)
        default:
            break
        }
        reload()
    }
}
