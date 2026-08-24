import AppKit

/// Volumetric 3D, in a window of its own.
///
/// Everything here does nothing at all in 2D — a corridor of glyphs coming at
/// you needs depths before it can have a density, an approach speed or a plane
/// to focus on. Sitting in the main panel, five controls greyed out or quietly
/// inert was most of what anyone saw. Slant is *not* here: it tilts the 2D rain
/// too, so it stays where it can be found.
final class VolumetricWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: VolumetricWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var onCheck: NSButton!
    private var textDepthSlider: ValueSlider!
    private var textSpreadSlider: ValueSlider!
    private var onScreenCheck: NSButton!
    private var centreBiasSlider: ValueSlider!
    private var minGlyphSlider: ValueSlider!
    private var densitySlider: ValueSlider!
    private var approachSlider: ValueSlider!
    private var nearBlurSlider: ValueSlider!
    private var nearBlurFromSlider: ValueSlider!
    private var nearBlurCurveSlider: ValueSlider!

    @discardableResult
    static func show() -> VolumetricWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = VolumetricWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 540),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "3D"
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
        if VolumetricWindow.current === self { VolumetricWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 560, height: 540, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        form.heading("Rain with depth")
        onCheck = form.check("3D (volumetric)", "volumetricCheck", width: 200)
        onCheck.toolTip = "Glyphs on a grid in space rather than a flat sheet. Switching "
            + "this on puts the faux-3D sheets away: they are the other kind of depth."
        densitySlider = form.slider("Density", "density", min: 0.25, max: 4)
        densitySlider.toolTip = "How many columns are packed into the grid's width. Above "
            + "1 they overlap, which is what makes the depth read."
        approachSlider = form.slider("Approach speed", "forwardSpeed", min: 0, max: 0.5,
                                     decimals: 3)
        approachSlider.toolTip = "How fast the columns travel towards the lens. Multiplied "
            + "by the animation speed on the main page, and shown to three places because "
            + "everything worth having is in the first tenth of it. 0 holds the corridor "
            + "still, with the rain still falling down it."

        form.gap()
        form.heading("Messages")
        form.note("Written down one column, so where it lands is how far away it is. "
                  + "Left is near, right is far.")
        textDepthSlider = form.slider("Text distance", "volumetricTextDepth",
                                      min: 0, max: 1, reversed: true)
        textDepthSlider.toolTip = "Left is right at the lens, right is the far end of the "
            + "corridor. Brought back to whatever this phrase can occupy: a long one cannot "
            + "come as near as a short one without being taller than the screen."
        textSpreadSlider = form.slider("Allowed either side", "volumetricTextDepthSpread",
                                       min: 0.01, max: 1)
        textSpreadSlider.toolTip = "How far off that distance a column may be, and how "
            + "sharply the preference falls away inside that. A column at the asked-for "
            + "distance is far likelier to be picked than one at the edge of the band. "
            + "Half the corridor either way is already all of it, since the corridor wraps; "
            + "past that the preference itself flattens, until at 1 distance barely counts."
        centreBiasSlider = form.slider("Pull to the middle", "volumetricTextCentreBias",
                                       min: 0, max: 4)
        centreBiasSlider.toolTip = "Sharpens as a column nears the lens, where an off-centre "
            + "phrase is both enormous and halfway out of frame. 0 spreads them evenly "
            + "across whatever is in view."
        onScreenCheck = form.check("Keep phrases on screen", "textOnScreenCheck", width: 220)
        onScreenCheck.toolTip = "Every cell inside the frame. Bites near the lens, where a "
            + "phrase grows taller than the screen; does nothing at the far end, where it is "
            + "only small and faint."
        minGlyphSlider = form.slider("Smallest glyph", "volumetricTextMinGlyph",
                                     min: 0, max: 0.04, decimals: 3)
        minGlyphSlider.toolTip = "As a share of the screen's height. Depends on the column "
            + "count and nothing else: at 80 columns a glyph is a fortieth of the screen at "
            + "the far end, at 400 a two-hundredth. Gives way rather than leave a phrase "
            + "nowhere to go."

        form.gap()
        form.heading("Blur up close")
        form.note("Nothing in the distance softens. A column blurs once it is nearer "
                  + "than the depth below, and goes on blurring the nearer it gets.")
        nearBlurSlider = form.slider("Blur", "nearBlur", min: 0, max: 1)
        nearBlurSlider.toolTip = "How soft the nearest columns get. 0 turns it off. "
            + "The knob stops at 1, which is soft rather than gone — a near column is "
            + "enormous on screen. Type up to 8 in the box for a proper smear."
        nearBlurFromSlider = form.slider("Starts at", "nearBlurFrom", min: 0, max: 0.99)
        nearBlurFromSlider.toolTip = "0 is the far distance, 1 is right at the lens. "
            + "Lower starts the blur sooner and so blurs more of the rain."
        nearBlurCurveSlider = form.slider("Curve", "nearBlurCurve", min: -1, max: 1)
        nearBlurCurveSlider.toolTip = "How the blur builds across that stretch. 0 is a "
            + "straight ramp. Below 0 it arrives early and levels off; above 0 it holds "
            + "back and gathers right at the lens."
    }

    func reload() {
        let config = settings.effectiveConfig
        onCheck.state = config.volumetric ? .on : .off
        textDepthSlider.value = config.volumetricTextDepth
        textSpreadSlider.value = config.volumetricTextDepthSpread
        centreBiasSlider.value = config.volumetricTextCentreBias
        minGlyphSlider.value = config.volumetricTextMinGlyph
        onScreenCheck.state = config.volumetricTextOnScreen ? .on : .off
        densitySlider.value = config.density
        approachSlider.value = config.forwardSpeed
        nearBlurSlider.value = config.nearBlur
        nearBlurFromSlider.value = config.nearBlurFrom
        nearBlurCurveSlider.value = config.nearBlurCurve

        // Everything below the switch needs depths to act on.
        for slider in [densitySlider, approachSlider, nearBlurSlider,
                       nearBlurFromSlider, nearBlurCurveSlider,
                       textDepthSlider, textSpreadSlider, centreBiasSlider,
                       minGlyphSlider] {
            slider?.isInUse = config.volumetric
        }
        form.inUse(onScreenCheck, config.volumetric)
        // Nothing to keep small when nothing is being kept on screen.
        minGlyphSlider.isInUse = config.volumetric && config.volumetricTextOnScreen
        nearBlurFromSlider.isInUse = config.volumetric && config.nearBlur > 0
        nearBlurCurveSlider.isInUse = config.volumetric && config.nearBlur > 0
    }

    private func sliderChanged(_ key: String, _ text: String) {
        // No special case for forwardSpeed any more: the slider was built
        // asking for three decimals and now says so itself.
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case onScreenCheck:
            settings.set("volumetricTextOnScreen",
                         onScreenCheck.state == .on ? "true" : "false")
        case onCheck:
            settings.set("volumetric", onCheck.state == .on ? "true" : "false")
            // The faux 3D sheets are the other kind of depth; switching this on
            // puts them away rather than drawing both.
            if onCheck.state == .on {
                settings.set("layers", nil)
                settings.set("layer1", nil)
                settings.set("layer2", nil)
                settings.set("frontLayer", nil)
            }
        default:
            break
        }
        reload()
    }
}
