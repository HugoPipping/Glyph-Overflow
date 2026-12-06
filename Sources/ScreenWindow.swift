import AppKit

/// The screen the rain is being shown on.
///
/// Everything else in the settings decides what appears; this decides what it is
/// appearing *on* — a cathode ray tube, with a curved face, a raster of
/// scanlines, a phosphor mask, and phosphor that goes on glowing after the beam
/// has left.
///
/// ## Why these controls and not the usual ones
///
/// Almost every CRT shader in the world exists to put a 240-line game on a
/// modern panel, and their settings are about lining the output up with a source
/// resolution: integer scale, pixel sharpness, one scanline per source line. The
/// rain has no source resolution — it is drawn at whatever the display is. So
/// the raster here is set in physical pixels and there is nothing to align to,
/// and none of those controls would have meant anything.
///
/// ## Greyed out, and still working
///
/// A row that is not reaching the picture is dimmed, and remains fully
/// adjustable. The two used to come together — `isEnabled = false` greys a
/// control *and* takes it away — and neither half alone is right. Taking the
/// control away makes every look a two-step job: switch it on, watch something
/// you have not configured yet, then fix it. Leaving it bright says a setting
/// is doing something when it is not. Dimming without disabling says the one
/// true thing, which is that this is stored and waiting rather than live.
///
/// It also keeps the panel test honest: a disabled slider is one it cannot
/// drive, and this window is where that reasoning was first written down. The
/// rest of the app now follows it — see `FormLayout.dimmed`.
final class ScreenWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: ScreenWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var showCheck: NSButton!
    private var presetPopup: NSPopUpButton!
    private var strengthSlider: ValueSlider!

    private var curvatureSlider: ValueSlider!
    private var fillCheck: NSButton!
    private var cornerSlider: ValueSlider!
    private var vignetteSlider: ValueSlider!
    private var bezelSlider: ValueSlider!

    private var spacingSlider: ValueSlider!
    private var scanSlider: ValueSlider!
    private var beamSlider: ValueSlider!
    private var rasterDiveCheck: NSButton!
    private var rasterDiveSlider: ValueSlider!
    private var maskPopup: NSPopUpButton!
    private var pitchSlider: ValueSlider!
    private var maskSlider: ValueSlider!
    private var brightnessSlider: ValueSlider!

    private var glowSlider: ValueSlider!
    private var tintPopup: NSPopUpButton!
    private var flickerSlider: ValueSlider!
    private var rollSlider: ValueSlider!
    private var rollSpeedSlider: ValueSlider!

    private var noiseSlider: ValueSlider!
    private var noiseSizeSlider: ValueSlider!
    private var jitterSlider: ValueSlider!
    private var jitterHeightSlider: ValueSlider!
    private var verticalCheck: NSButton!
    private var lensSlider: ValueSlider!
    private var grainSlider: ValueSlider!
    private var grainSizeSlider: ValueSlider!
    private var shiftSlider: ValueSlider!
    private var ambientSlider: ValueSlider!

    private var tubeCheck: NSButton!
    private var rasterCheck: NSButton!
    private var phosphorCheck: NSButton!
    private var faultsCheck: NSButton!

    private var fadeInSlider: ValueSlider!
    private var fadeInAtSlider: ValueSlider!
    private var fadeOutSlider: ValueSlider!
    private var fadeOutAtSlider: ValueSlider!

    private var saveButton: NSButton!
    private var deleteButton: NSButton!

    /// Saved looks hold only the settings whose names start with this, so one
    /// can be dropped onto any rain without bringing a whole configuration.
    static let presetPrefix = "crt"

    static let masks = MatrixConfig.crtMasks
    static let tints = ["the palette's", "green", "amber", "white"]
    static let customTintItem = "custom"

    /// The named looks, as the settings each one stands for.
    ///
    /// Not a separate mechanism: choosing one writes these settings and then the
    /// sliders show what was written, so a preset is a starting point to argue
    /// with rather than a mode to be stuck in.
    static let presets: [(name: String, values: [String: String])] = [
        ("green terminal", [
            "crtCurvature": "0.45", "crtFillScreen": "false", "crtCorner": "0.25",
            "crtVignette": "0.4", "crtBezel": "0.85",
            "crtScanlineSpacing": "4", "crtScanlineStrength": "0.6", "crtBeamBloom": "0.6",
            "crtMask": "none", "crtMaskStrength": "0.5", "crtBrightness": "1.05",
            "crtAfterglow": "0.8", "crtAfterglowColor": "0.25,1,0.35",
            "crtFlicker": "0.35", "crtRoll": "0", "crtRollSpeed": "0.2",
            "crtNoise": "0.1", "crtNoiseSize": "2", "crtJitter": "0", "crtJitterHeight": "1",
            "crtRGBShift": "0", "crtAmbient": "0.35",
        ]),
        ("film monitor", [
            "crtCurvature": "0.12", "crtFillScreen": "true", "crtCorner": "0.1",
            "crtVignette": "0.2", "crtBezel": "0.85",
            "crtScanlineSpacing": "3", "crtScanlineStrength": "0.3", "crtBeamBloom": "0.7",
            "crtMask": "aperture", "crtMaskPitch": "3", "crtMaskStrength": "0.35",
            "crtBrightness": "1", "crtAfterglow": "0.2", "crtAfterglowColor": "",
            "crtFlicker": "0.12", "crtRoll": "0", "crtRollSpeed": "0.2",
            "crtNoise": "0", "crtNoiseSize": "2", "crtJitter": "0", "crtJitterHeight": "1",
            "crtRGBShift": "0", "crtAmbient": "0.15",
        ]),
        ("consumer TV", [
            "crtCurvature": "0.6", "crtFillScreen": "false", "crtCorner": "0.35",
            "crtVignette": "0.45", "crtBezel": "0.9",
            "crtScanlineSpacing": "5", "crtScanlineStrength": "0.5", "crtBeamBloom": "0.8",
            "crtMask": "slot", "crtMaskPitch": "6", "crtMaskStrength": "0.5",
            "crtBrightness": "1.15", "crtAfterglow": "0.4", "crtAfterglowColor": "",
            "crtFlicker": "0.3", "crtRoll": "0.25", "crtRollSpeed": "0.12",
            "crtNoise": "0.12", "crtNoiseSize": "2.5", "crtJitter": "0.05", "crtJitterHeight": "1",
            "crtRGBShift": "0.15",
            "crtAmbient": "0.3",
        ]),
        ("bad reception", [
            "crtCurvature": "0.7", "crtFillScreen": "false", "crtCorner": "0.4",
            "crtVignette": "0.55", "crtBezel": "0.9",
            "crtScanlineSpacing": "6", "crtScanlineStrength": "0.7", "crtBeamBloom": "0.9",
            "crtMask": "slot", "crtMaskPitch": "6", "crtMaskStrength": "0.6",
            "crtBrightness": "1.2", "crtAfterglow": "0.5", "crtAfterglowColor": "",
            "crtFlicker": "0.8", "crtRoll": "0.8", "crtRollSpeed": "0.35",
            "crtNoise": "0.35", "crtNoiseSize": "3", "crtJitter": "0.15", "crtJitterHeight": "1",
            "crtRGBShift": "0.3",
            "crtAmbient": "0.45",
        ]),
        // A quiet one, from the web, where it is the tube as it comes: fine
        // lines two pixels apart, a deep vignette and a touch of fringing.
        ("Adrian's CRT", [
            "crtCurvature": "0.08", "crtFillScreen": "true", "crtCorner": "0",
            "crtVignette": "1", "crtBezel": "1",
            "crtScanlineSpacing": "2", "crtScanlineStrength": "0.55", "crtBeamBloom": "0.08",
            "crtMask": "none", "crtMaskStrength": "0.5", "crtBrightness": "1.79",
            "crtAfterglow": "0.1", "crtAfterglowColor": "",
            "crtFlicker": "0", "crtRoll": "0", "crtRollSpeed": "0.2",
            "crtNoise": "0", "crtNoiseSize": "2", "crtJitter": "0.01", "crtJitterHeight": "2",
            "crtRGBShift": "0.1", "crtAmbient": "0",
        ]),
    ]
    static let pickAPreset = "(choose a look)"

    @discardableResult
    static func show() -> ScreenWindow {
        if let existing = current {
            existing.reload()
            existing.window.makeKeyAndOrderFront(nil)
            return existing
        }
        let options = ScreenWindow()
        current = options
        options.window.makeKeyAndOrderFront(nil)
        return options
    }

    override init() {
        // Two columns. One was taller than the screen it would be configured
        // on by the time the faults were added.
        window = EditableSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 820),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Screen"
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
        if ScreenWindow.current === self { ScreenWindow.current = nil }
    }

    private func build() {
        form = FormLayout(width: 1080, height: 820, target: self,
                          action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content
        let right = form.column(offsetBy: 540)

        form.heading("A cathode ray tube")
        showCheck = form.check("Show it on a CRT", "crtCheck")
        showCheck.toolTip = "Off costs nothing: the pass is not even encoded."
        presetPopup = form.popup("Look", [ScreenWindow.pickAPreset], "crtPresetPopup")
        presetPopup.toolTip = "Sets every control here at once, as a place to start from. "
            + "The five at the top are built in; anything you save yourself is listed below "
            + "them."
        let made = form.buttons([(title: "Save as…", identifier: "crtSaveButton"),
                                 (title: "Delete", identifier: "crtDeleteButton")])
        saveButton = made[0]
        deleteButton = made[1]
        saveButton.toolTip = "Saves every setting in this window under a name of your own. "
            + "Only these settings, so the look can be dropped onto any rain."
        deleteButton.toolTip = "Removes the look chosen above. Only your own can be removed; "
            + "the five built in ones stay."
        strengthSlider = form.slider("Strength", "crtStrength", min: 0, max: 1)
        strengthSlider.toolTip = "Scales the whole effect, so it can be taken down without "
            + "ten separate edits. Brightness and the mask's pitch are left alone \u{2014} "
            + "they are shape, not amount."

        form.gap()
        tubeCheck = form.heading("The tube", check: "on", "crtTubeCheck")
        curvatureSlider = form.slider("Curvature", "crtCurvature", min: 0, max: 1)
        curvatureSlider.toolTip = "How far the face of the tube bulges."
        fillCheck = form.check("Fill the screen", "crtFillCheck")
        fillCheck.toolTip = "Curving the image shrinks it and leaves the corners black, "
            + "which is the more convincing look. This zooms in until it covers every "
            + "pixel again \u{2014} at the cost of losing a little at the corners, and of "
            + "anything written near an edge bending away out of frame."
        cornerSlider = form.slider("Rounded corners", "crtCorner", min: 0, max: 1)
        cornerSlider.toolTip = "Only visible when the image is not filling the screen."
        vignetteSlider = form.slider("Vignette", "crtVignette", min: 0, max: 1)
        vignetteSlider.toolTip = "Darkening towards the edges of the picture, from the "
            + "beam striking the corners of the face at an angle."
        bezelSlider = form.slider("Surround", "crtBezel", min: 0, max: 1)
        bezelSlider.toolTip = "How dark it is beyond the edge of the picture. Never quite "
            + "black: a switched-off corner of a tube still catches the light in the room."

        rasterCheck = right.heading("The raster", check: "on", "crtRasterCheck")
        spacingSlider = right.slider("Scanline every (px)", "crtScanlineSpacing",
                                     min: 1, max: 16, decimals: 1)
        spacingSlider.toolTip = "In real pixels, not points \u{2014} on a Retina display a "
            + "stripe one point wide covers two pixels and beats against the panel's own "
            + "grid. Nothing to align to here: the rain is drawn at full resolution and "
            + "has no scanlines of its own."
        scanSlider = right.slider("Scanline strength", "crtScanlineStrength", min: 0, max: 1)
        scanSlider.toolTip = "How dark the gaps between the lines go. The spacing above "
            + "decides how many there are; this decides how much they are seen."
        beamSlider = right.slider("Beam bloom", "crtBeamBloom", min: 0, max: 1)
        beamSlider.toolTip = "How far a bright line spills across the gap above it. This is "
            + "most of what separates a tube from a picture of stripes: a dim line stays "
            + "thin, a bright one blooms until the raster all but disappears."
        rasterDiveCheck = right.check("Grows with the dive", "crtRasterDiveCheck", width: 220)
        rasterDiveCheck.toolTip = "In a dive, the scanlines and the mask are painted on the "
            + "rain dived out of, so they grow with it about the glyph flown into, handing "
            + "back to their own size as the rain inside the glyph takes over."
        rasterDiveSlider = right.slider("Darkest in a dive", "crtScanlineDiveStrength",
                                        min: 0, max: 1)
        rasterDiveSlider.toolTip = "How dark the grown lines' gaps go as they grow, from "
            + "Scanline strength at the start of the dive: 1 black."
        verticalCheck = right.check("Vertical lines", "crtVerticalCheck")
        verticalCheck.toolTip = "Turns the tube on its side, so the scanlines run down the "
            + "screen, as on some of the monitors in the film. The mask, jitter, rolling bar "
            + "and static turn with them."
        lensSlider = right.slider("Lensing", "crtLens", min: 0, max: 1)
        lensSlider.toolTip = "Each scanline acts as a little cylinder of glass: the picture "
            + "is drawn in toward its middle and pinched at its edges, with a glint along "
            + "each ridge and a touch of colour fringing. It grows with the lines, so it is "
            + "faint at a fine spacing and plain on coarse ones. 0 none."
        maskPopup = right.popup("Phosphor mask", ScreenWindow.masks, "crtMaskPopup")
        maskPopup.toolTip = "Aperture grille is Sony's vertical stripe, and the only one of "
            + "the three that survives a 1080p display. Slot is a television's staggered "
            + "arrangement, dot a monitor's triads; both want 1440p at least, and 4K to "
            + "look right. Below that they turn into moir\u{e9}."
        pitchSlider = right.slider("Mask pitch (px)", "crtMaskPitch", min: 2, max: 16,
                                   decimals: 1)
        pitchSlider.toolTip = "One whole red-green-blue group, in real pixels."
        maskSlider = right.slider("Mask strength", "crtMaskStrength", min: 0, max: 1)
        maskSlider.toolTip = "How strongly the mask above is applied. It costs brightness "
            + "by its nature, and the tube compensates for that on its own."
        brightnessSlider = right.slider("Brightness", "crtBrightness", min: 0.25, max: 3)
        brightnessSlider.toolTip = "On top of the mask's own compensation, which already "
            + "gives back exactly the light the mask takes. This is for taste."

        form.gap()
        phosphorCheck = form.heading("Phosphor and signal", check: "on", "crtPhosphorCheck")
        glowSlider = form.slider("Afterglow (s)", "crtAfterglow", min: 0, max: 5)
        glowSlider.toolTip = "How long the phosphor keeps glowing after the beam has moved "
            + "on. It suits this screensaver: the rain's trails are already decay, and the "
            + "glow reads as the same thing one level further down."
        tintPopup = form.popup("Afterglow colour", ScreenWindow.tints, "crtTintPopup")
        tintPopup.toolTip = "Old phosphor keeps its own hue whatever the signal is. "
            + "Following the palette needs no maintenance when the palette changes, so "
            + "that is what happens unless told otherwise."
        flickerSlider = form.slider("Flicker", "crtFlicker", min: 0, max: 1)
        flickerSlider.toolTip = "Mains hum in the brightness."
        rollSlider = form.slider("Rolling bar", "crtRoll", min: 0, max: 1)
        rollSlider.toolTip = "The band a camera sees when its shutter and the tube's "
            + "refresh disagree. Restful at a crawl, unbearable at speed."
        rollSpeedSlider = form.slider("Bar speed", "crtRollSpeed", min: 0.01, max: 2)
        rollSpeedSlider.toolTip = "Screen heights per second."

        // Not the tube's: the film it was shot on. Here because this is the
        // window for what the picture is seen through, and it works with the
        // tube off as well as on.
        form.gap()
        form.heading("Film")
        grainSlider = form.slider("Film grain", "filmGrain", min: 0, max: 1)
        grainSlider.toolTip = "Grain over the whole picture, like old film, with or without "
            + "the tube. Strongest in the mid-tones, faint over black. It moves at the "
            + "animation speed. 0 none, and costs nothing."
        grainSizeSlider = form.slider("Grain (px)", "filmGrainSize", min: 0.5, max: 8,
                                      decimals: 1)
        grainSizeSlider.toolTip = "How big the grains are, in screen pixels."

        right.gap()
        faultsCheck = right.heading("Faults in the signal", check: "on", "crtFaultsCheck")
        right.note("Not what a working tube does — what a tired one, or a poor cable, "
                   + "does to the picture on the way in. All off unless asked for.")
        noiseSlider = right.slider("Static", "crtNoise", min: 0, max: 1)
        noiseSlider.toolTip = "Snow on the face of the tube. Low down it is an even grain "
            + "sitting on the glass; by the top it has gone sparse and bright, which is "
            + "what a weak signal actually looks like."
        noiseSizeSlider = right.slider("Grain size", "crtNoiseSize", min: 1, max: 8)
        noiseSizeSlider.toolTip = "In screen pixels. One pixel is below what the eye can "
            + "see on a dense display, which is why this is not the smallest it goes."
        jitterSlider = right.slider("Sync jitter", "crtJitter", min: 0, max: 1, decimals: 4)
        jitterSlider.toolTip = "Losing horizontal hold: whole scanlines start late. Most "
            + "lines barely move and the occasional one tears well clear of the rest, "
            + "because a wobble on every line evenly reads as blur rather than as tearing."
        jitterHeightSlider = right.slider("Band (px)", "crtJitterHeight", min: 1, max: 16,
                                          decimals: 0)
        jitterHeightSlider.toolTip = "How many pixel rows shake together. 1 frays each row on "
            + "its own; higher tears in thicker strips. Apart from the scanlines, so both can "
            + "be had at once."
        shiftSlider = right.slider("Colour fringing", "crtRGBShift", min: 0, max: 1)
        shiftSlider.toolTip = "The three guns landing in slightly different places. Worth "
            + "knowing: the default palette is monochrome green, and splitting the channels "
            + "of a green picture makes coloured fringes rather than the misconvergence it "
            + "is imitating. It reads as intended on a palette with more than one colour."
        ambientSlider = right.slider("Room light", "crtAmbient", min: 0, max: 1)
        ambientSlider.toolTip = "Light in the room falling on the glass, which is what stops "
            + "black from being black. The least dramatic thing here and probably the one "
            + "that does most for believing the picture is behind glass rather than in it."

        right.gap()
        right.heading("Arriving and leaving")
        right.note("Timed from when the screensaver started. Leave all four at zero and "
                   + "the tube is simply on.")
        fadeInAtSlider = right.slider("Arrives after (s)", "crtFadeInAt", min: 0, max: 300,
                                      decimals: 1)
        fadeInAtSlider.toolTip = "The rain runs sharp until this moment, then the tube "
            + "gathers around it."
        fadeInSlider = right.slider("Arriving takes (s)", "crtFadeIn", min: 0, max: 120,
                                    decimals: 1)
        fadeInSlider.toolTip = "0 with a delay set means it simply appears."
        fadeOutAtSlider = right.slider("Leaves after (s)", "crtFadeOutAt", min: 0, max: 300,
                                       decimals: 1)
        fadeOutAtSlider.toolTip = "Set this and the tube clears back into the Matrix. "
            + "Together with an arrival it comes, stays, and goes."
        fadeOutSlider = right.slider("Leaving takes (s)", "crtFadeOut", min: 0, max: 120,
                                     decimals: 1)
        fadeOutSlider.toolTip = "With no delay above it, the picture starts as a tube and "
            + "clears over this long \u{2014} sharp and clear by the end."
    }

    func reload() {
        let config = settings.effectiveConfig
        showCheck.state = config.crt ? .on : .off

        // Rebuilt each time rather than added to, so a look saved under a name
        // that is already there replaces it instead of appearing twice.
        let saved = settings.presetNames(prefix: ScreenWindow.presetPrefix)
        presetPopup.removeAllItems()
        presetPopup.addItems(withTitles: [ScreenWindow.pickAPreset]
                             + ScreenWindow.presets.map { $0.name } + saved)
        presetPopup.selectItem(at: 0)
        deleteButton.isEnabled = !saved.isEmpty

        strengthSlider.value = config.crtStrength

        curvatureSlider.value = config.crtCurvature
        fillCheck.state = config.crtFillScreen ? .on : .off
        cornerSlider.value = config.crtCorner
        vignetteSlider.value = config.crtVignette
        bezelSlider.value = config.crtBezel

        spacingSlider.value = config.crtScanlineSpacing
        scanSlider.value = config.crtScanlineStrength
        beamSlider.value = config.crtBeamBloom
        rasterDiveCheck.state = config.crtRasterDive ? .on : .off
        rasterDiveSlider.value = config.crtScanlineDiveStrength
        maskPopup.selectItem(withTitle: ScreenWindow.masks.contains(config.crtMask)
                             ? config.crtMask : "none")
        if maskPopup.indexOfSelectedItem < 0 { maskPopup.selectItem(at: 0) }
        pitchSlider.value = config.crtMaskPitch
        maskSlider.value = config.crtMaskStrength
        brightnessSlider.value = config.crtBrightness

        glowSlider.value = config.crtAfterglow
        selectTint(config.crtAfterglowTint)
        flickerSlider.value = config.crtFlicker
        rollSlider.value = config.crtRoll
        rollSpeedSlider.value = config.crtRollSpeed

        tubeCheck.state = config.crtTube ? .on : .off
        rasterCheck.state = config.crtRaster ? .on : .off
        phosphorCheck.state = config.crtPhosphor ? .on : .off
        faultsCheck.state = config.crtFaults ? .on : .off

        fadeInSlider.value = config.crtFadeIn
        fadeInAtSlider.value = config.crtFadeInAt
        fadeOutSlider.value = config.crtFadeOut
        fadeOutAtSlider.value = config.crtFadeOutAt

        noiseSlider.value = config.crtNoise
        noiseSizeSlider.value = config.crtNoiseSize
        jitterSlider.value = config.crtJitter
        jitterHeightSlider.value = config.crtJitterHeight
        grainSlider.value = config.filmGrain
        grainSizeSlider.value = config.filmGrainSize
        verticalCheck.state = config.crtVertical ? .on : .off
        lensSlider.value = config.crtLens
        shiftSlider.value = config.crtRGBShift
        ambientSlider.value = config.crtAmbient

        dimWhatIsIdle(config)
    }

    /// Greys the rows that are not reaching the picture, and leaves every one
    /// of them working. See `FormLayout.dimmed`.
    ///
    /// Four group switches, one master switch, and five settings that depend on
    /// a neighbour rather than on a group. The last of those is worth reading
    /// twice: the afterglow's colour is also the static's colour, since noise
    /// in the signal drives the beam and the beam only knows one phosphor — so
    /// that row is live whenever *either* is turned up.
    private func dimWhatIsIdle(_ config: MatrixConfig) {
        let on = config.crt
        form.inUse([tubeCheck, rasterCheck, phosphorCheck, faultsCheck], on)
        strengthSlider.isInUse = on

        let tube = on && config.crtTube
        for slider in [curvatureSlider, cornerSlider, vignetteSlider, bezelSlider] {
            slider?.isInUse = tube
        }
        // Pre-shrinking to keep the corners inside the frame is measured from
        // the warp, so with no curve there is nothing to bring back.
        form.inUse(fillCheck, tube && config.crtCurvature > 0)

        let raster = on && config.crtRaster
        for slider in [spacingSlider, scanSlider, beamSlider, brightnessSlider, lensSlider] {
            slider?.isInUse = raster
        }
        form.inUse(verticalCheck, raster)
        form.inUse(rasterDiveCheck, raster && config.dive)
        rasterDiveSlider.isInUse = raster && config.dive && config.crtRasterDive
        form.inUse(maskPopup, raster)
        let masked = raster && config.crtMask != "none"
        pitchSlider.isInUse = masked
        maskSlider.isInUse = masked

        let phosphor = on && config.crtPhosphor
        for slider in [glowSlider, flickerSlider, rollSlider] { slider?.isInUse = phosphor }
        rollSpeedSlider.isInUse = phosphor && config.crtRoll > 0

        let faults = on && config.crtFaults
        for slider in [noiseSlider, jitterSlider, shiftSlider, ambientSlider] {
            slider?.isInUse = faults
        }
        noiseSizeSlider.isInUse = faults && config.crtNoise > 0
        jitterHeightSlider.isInUse = faults && config.crtJitter > 0
        grainSizeSlider.isInUse = config.filmGrain > 0

        // The one row two groups share.
        form.inUse(tintPopup, (phosphor && config.crtAfterglow > 0)
                              || (faults && config.crtNoise > 0))

        for slider in [fadeInSlider, fadeInAtSlider, fadeOutSlider, fadeOutAtSlider] {
            slider?.isInUse = on
        }
    }

    // MARK: - The afterglow's colour
    //
    // Offered as three named phosphors plus "the palette's", because naming the
    // colours people actually want is friendlier than a colour well for a
    // setting whose whole point is that it usually should not be set. A value
    // arriving from a link that is none of the three still shows honestly, as
    // an extra item saying so.

    static let namedTints: [(String, MatrixColor)] = [
        ("green", .rgb(0.25, 1, 0.35)),
        ("amber", .rgb(1, 0.72, 0.24)),
        ("white", .rgb(1, 1, 1)),
    ]

    private func selectTint(_ tint: MatrixColor?) {
        // Anything that was there for a value outside the list goes first, or a
        // window opened twice grows an item each time.
        while let extra = tintPopup.item(withTitle: ScreenWindow.customTintItem) {
            tintPopup.removeItem(at: tintPopup.index(of: extra))
        }
        guard let tint else { tintPopup.selectItem(at: 0); return }
        let wanted = tint.simd
        if let match = ScreenWindow.namedTints.first(where: { close($0.1.simd, wanted) }) {
            tintPopup.selectItem(withTitle: match.0)
        } else {
            tintPopup.addItem(withTitle: ScreenWindow.customTintItem)
            tintPopup.selectItem(withTitle: ScreenWindow.customTintItem)
        }
    }

    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
        abs(a.x - b.x) < 0.02 && abs(a.y - b.y) < 0.02 && abs(a.z - b.z) < 0.02
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        switch sender {
        case showCheck:
            settings.set("crt", showCheck.state == .on ? "true" : nil)
        case presetPopup:
            applyPreset(presetPopup.titleOfSelectedItem)
        case saveButton:
            saveCurrentAsPreset()
        case deleteButton:
            deleteChosenPreset()
        // All four are on by default, so it is the *off* case that is stored.
        case tubeCheck:
            settings.set("crtTube", tubeCheck.state == .on ? nil : "false")
        case rasterCheck:
            settings.set("crtRaster", rasterCheck.state == .on ? nil : "false")
        case phosphorCheck:
            settings.set("crtPhosphor", phosphorCheck.state == .on ? nil : "false")
        case faultsCheck:
            settings.set("crtFaults", faultsCheck.state == .on ? nil : "false")
        case verticalCheck:
            settings.set("crtVertical", verticalCheck.state == .on ? "true" : nil)
        case rasterDiveCheck:
            settings.set("crtRasterDive", rasterDiveCheck.state == .on ? "true" : nil)
        case fillCheck:
            // The default is on, so it is the *off* case that has to be stored.
            settings.set("crtFillScreen", fillCheck.state == .on ? nil : "false")
        case maskPopup:
            let title = maskPopup.titleOfSelectedItem ?? "none"
            settings.set("crtMask", title == "none" ? nil : title)
        case tintPopup:
            let title = tintPopup.titleOfSelectedItem ?? ""
            if let named = ScreenWindow.namedTints.first(where: { $0.0 == title }) {
                let c = named.1.simd
                settings.set("crtAfterglowColor",
                             String(format: "%.3f,%.3f,%.3f", c.x, c.y, c.z))
            } else if title != ScreenWindow.customTintItem {
                settings.set("crtAfterglowColor", nil)
            }
        default:
            break
        }
        reload()
    }

    private func applyPreset(_ name: String?) {
        guard let name, name != ScreenWindow.pickAPreset else { return }
        if let preset = ScreenWindow.presets.first(where: { $0.name == name }) {
            // A built-in names every setting it cares about, including the ones
            // it wants left at their defaults — so it can be applied over
            // another look without keeping half of it.
            for (key, value) in preset.values {
                settings.set(key, value.isEmpty ? nil : value)
            }
        } else {
            settings.applyPreset(named: name, prefix: ScreenWindow.presetPrefix)
        }
        // Choosing a look is asking to see it.
        settings.set("crt", "true")
        reload()
    }

    /// Asks for a name and saves everything in this window under it.
    private func saveCurrentAsPreset() {
        let alert = NSAlert()
        alert.messageText = "Save this look"
        alert.informativeText = "Only the settings in this window are saved, so the look "
            + "can be applied to any rain without bringing a whole configuration with it."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.identifier = .init("crtPresetName")
        field.placeholderString = "my tube"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // A saved look that is not switched on is a look nobody can see the
        // point of, so the switch goes in with it.
        if !name.isEmpty, name != ScreenWindow.pickAPreset,
           !ScreenWindow.presets.contains(where: { $0.name == name }) {
            settings.set("crt", "true")
            settings.savePreset(named: name, prefix: ScreenWindow.presetPrefix)
        }
        reload()
        presetPopup.selectItem(withTitle: name)
    }

    private func deleteChosenPreset() {
        guard let name = presetPopup.titleOfSelectedItem,
              name != ScreenWindow.pickAPreset,
              !ScreenWindow.presets.contains(where: { $0.name == name }) else {
            // Nothing of the user's is chosen. Saying so beats doing nothing
            // and leaving them to guess which of the two it was.
            let alert = NSAlert()
            alert.messageText = "Choose one of your own looks first"
            alert.informativeText = "The four built-in looks cannot be deleted."
            alert.runModal()
            return
        }
        settings.deletePreset(named: name, prefix: ScreenWindow.presetPrefix)
        reload()
    }
}
