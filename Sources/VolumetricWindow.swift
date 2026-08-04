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
    private var isometricCheck: NSButton!
    private var densitySlider: ValueSlider!
    private var approachSlider: ValueSlider!
    private var defocusSlider: ValueSlider!
    private var focusDistanceSlider: ValueSlider!
    private var focusDepthSlider: ValueSlider!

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
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "3D"
        super.init()
        window.delegate = self
        build()
        reload()
        window.center()
    }

    func windowWillClose(_ notification: Notification) {
        if VolumetricWindow.current === self { VolumetricWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 560, height: 380, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content

        form.heading("Rain with depth")
        onCheck = form.check("3D (volumetric)", "volumetricCheck", width: 200)
        onCheck.toolTip = "Glyphs on a grid in space rather than a flat sheet. Switching "
            + "this on puts the faux-3D sheets away: they are the other kind of depth."
        isometricCheck = form.check("Isometric", "isometricCheck", width: 200)
        isometricCheck.toolTip = "No perspective — parallel lines stay parallel, and the "
            + "rain reads as a slab rather than a corridor."
        densitySlider = form.slider("Density", "density", min: 0.25, max: 4)
        densitySlider.toolTip = "How many columns are packed into the grid's width. Above "
            + "1 they overlap, which is what makes the depth read."
        approachSlider = form.slider("Approach speed", "forwardSpeed", min: 0, max: 1,
                                     decimals: 3)

        form.gap()
        form.heading("Depth of field")
        form.note("Applied per glyph rather than as a screen-space pass: the rain is drawn "
                  + "additively with no depth buffer, so there is no single depth per pixel.")
        defocusSlider = form.slider("Defocus", "dofStrength", min: 0, max: 1)
        defocusSlider.toolTip = "0 turns the whole thing off."
        focusDistanceSlider = form.slider("Focus distance", "focalDepth", min: 0, max: 1)
        focusDistanceSlider.toolTip = "0 is furthest away, 1 is right at the lens."
        focusDepthSlider = form.slider("Focus depth", "focalRange", min: 0.01, max: 1)
        focusDepthSlider.toolTip = "How much depth either side of that stays sharp."
    }

    func reload() {
        let config = settings.effectiveConfig
        onCheck.state = config.volumetric ? .on : .off
        isometricCheck.state = config.isometric ? .on : .off
        densitySlider.value = config.density
        approachSlider.value = config.forwardSpeed
        defocusSlider.value = config.dofStrength
        focusDistanceSlider.value = config.focalDepth
        focusDepthSlider.value = config.focalRange

        // Everything below the switch needs depths to act on.
        isometricCheck.isEnabled = config.volumetric
        for slider in [densitySlider, approachSlider, defocusSlider,
                       focusDistanceSlider, focusDepthSlider] {
            slider?.isEnabled = config.volumetric
        }
        focusDistanceSlider.isEnabled = config.volumetric && config.dofStrength > 0
        focusDepthSlider.isEnabled = config.volumetric && config.dofStrength > 0
    }

    private func sliderChanged(_ key: String, _ text: String) {
        // No special case for forwardSpeed any more: the slider was built
        // asking for three decimals and now says so itself.
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case onCheck:
            settings.set("volumetric", onCheck.state == .on ? "true" : "false")
            // The faux 3D sheets are the other kind of depth; switching this on
            // puts them away rather than drawing both.
            if onCheck.state == .on {
                settings.set("layers", nil)
                settings.set("frontLayer", nil)
            }
        case isometricCheck:
            settings.set("isometric", isometricCheck.state == .on ? "true" : nil)
        default:
            break
        }
        reload()
    }
}
