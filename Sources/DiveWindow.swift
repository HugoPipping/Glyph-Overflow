import AppKit

/// The dive, in a window of its own (deep-matrix's, spelled as on the web).
///
/// Click a glyph and fly into it: its strokes open onto a rain of its own
/// behind it, the camera goes through, and that rain becomes the screen. Or let
/// it dive on its own, which is the only way the installed screensaver — which
/// never sees a click — can. The scroll wheel or a pinch zooms in and back out.
///
/// Two columns: the flight on the left, what is seen on the way on the right
/// (the front rain, Made of rain, the faux 3D sheets).
final class DiveWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    private static var current: DiveWindow?
    private let settings = Settings.shared

    private var form: FormLayout!
    private var diveCheck: NSButton!
    private var autoCheck: NSButton!
    private var freezeCheck: NSButton!
    private var wheelCheck: NSButton!
    private var frontCheck: NSButton!
    private var madeCheck: NSButton!
    private var sheet1Check: NSButton!
    private var sheet2Check: NSButton!
    private var nearCheck: NSButton!
    private var maskCheck: NSButton!
    private var leanCheck: NSButton!

    /// Every slider, by its key.
    private var sliders: [String: ValueSlider] = [:]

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

    static let width: CGFloat = 1080
    static let height: CGFloat = 960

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

    /// What each slider shows, read from the config.
    private static let values: [String: (MatrixConfig) -> Double] = [
        "diveSpeed": { $0.diveSpeed }, "diveColumns": { $0.diveColumns },
        "diveSlow": { $0.diveSlow }, "diveFlash": { $0.diveFlash },
        "diveHold": { $0.diveHold }, "diveFloor": { $0.diveFloor },
        "diveOpen": { $0.diveOpen }, "diveParallax": { $0.diveParallax },
        "diveCentring": { $0.diveCentring }, "diveSnap": { $0.diveSnap },
        "diveSettle": { $0.diveSettle }, "diveFreezeSize": { $0.diveFreezeSize },
        "diveAutoMin": { $0.diveAutoMin }, "diveAutoMax": { $0.diveAutoMax },
        "diveAutoSlow": { $0.diveAutoSlow }, "diveAutoSlowFrom": { $0.diveAutoSlowFrom },
        "diveAutoSlowTo": { $0.diveAutoSlowTo }, "diveWheelGlide": { $0.diveWheelGlide },
        "diveFrontFadeStart": { $0.diveFrontFadeStart },
        "diveFrontFadeLength": { $0.diveFrontFadeLength },
        "diveFrontLinger": { $0.diveFrontLinger }, "diveInnerAt": { $0.diveInnerAt },
        "diveColourFrom": { $0.diveColourFrom }, "diveColourTo": { $0.diveColourTo },
        "diveGlow": { $0.diveGlow }, "diveGlowFade": { $0.diveGlowFade },
        "madeColumns": { $0.madeColumns }, "madeOwn": { $0.madeOwn },
        "madeSpeed": { $0.madeSpeed }, "madeBright": { $0.madeBright },
        "diveSheetParallax": { $0.diveSheetParallax },
        "diveSheetOpenAt": { $0.diveSheetOpenAt }, "diveSheetColumns": { $0.diveSheetColumns },
        "layer0Columns": { $0.layer0Columns }, "layer0Own": { $0.layer0Own },
        "diveSheetsStop": { $0.diveSheetsStop },
        "sheetResolution": { $0.sheetResolution },
        "sheetResolutionMiddle": { $0.sheetResolutionMiddle ?? $0.sheetResolution },
        "sheetResolutionBack": { $0.sheetResolutionBack ?? $0.sheetResolution },
        "diveWorldResolution": { $0.diveWorldResolution },
        "diveWorldSheetResolution": { $0.diveWorldSheetResolution },
    ]

    private func build() {
        form = FormLayout(width: DiveWindow.width, height: DiveWindow.height,
                          target: self, action: #selector(changed(_:))) { [weak self] key, text in
            self?.sliderChanged(key, text)
        }
        window.contentView = form.content
        let right = form.column(offsetBy: 540)

        func slider(_ column: FormLayout, _ title: String, _ key: String, _ min: Double,
                    _ max: Double, decimals: Int = 2, _ tip: String) {
            let s = column.slider(title, key, min: min, max: max, decimals: decimals)
            s.toolTip = tip
            sliders[key] = s
        }

        // --- the flight ---
        diveCheck = form.heading("The dive", check: "on", "diveCheck")
        diveCheck.toolTip = "Click a glyph to fly into it, out into a rain of its own; the "
            + "scroll wheel or a pinch zooms in and back out. A click never reaches the "
            + "installed screensaver, so there it needs Dives on its own. Not in 3D."
        form.note("From deep-matrix: every glyph is a window onto a rain of its own.")
        autoCheck = form.check("Dives on its own", "diveAutoCheck", width: 260)
        autoCheck.toolTip = "Again and again, into well-lit glyphs near the middle, "
            + "carrying straight on into the next."
        slider(form, "Speed", "diveSpeed", 0.05, 2, "How fast a click flies in, and the "
               + "auto-dive goes. At 1 a dive takes four seconds.")
        slider(form, "Columns inside", "diveColumns", 4, 120, decimals: 0,
               "Columns of the rain behind a glyph across it when the dive begins, and so "
               + "how far behind the glyph that rain lies.")
        slider(form, "Slow time", "diveSlow", 0, 1, "How much the rain dived out of slows "
               + "as its glyphs grow: 0 not at all, 1 to a stop.")
        slider(form, "Flash", "diveFlash", 0, 2, "How brightly the picked glyph lights up, "
               + "for a moment, as the dive starts, so a click is seen to have been caught.")
        slider(form, "Hold glow", "diveHold", 0, 1, "How low the chosen glyph may fade while "
               + "it is flown into, as a share of its brightness when picked: 1 not at all, "
               + "0 as the rain.")
        slider(form, "Floor", "diveFloor", 0, 1, "How dark the rain seen through a glyph's "
               + "strokes may go as the glyph fades.")

        form.gap()
        form.heading("The flight")
        slider(form, "Glyphs open at", "diveOpen", 0, 1, "How far in the glyphs open onto "
               + "the rain inside them, as a share of the way to the glyph filling the "
               + "screen.")
        slider(form, "Parallax", "diveParallax", 0, 1, "How much the rain behind the glyph "
               + "grows with it on the way in: 0 it waits, 1 it grows as fast as it can.")
        slider(form, "Centring", "diveCentring", 0, 1, "How soon a glyph clicked off-centre "
               + "is brought to the middle, as a share of the way in.")
        slider(form, "Snap", "diveSnap", 0, 1, "How soon the camera turns to the deepest "
               + "point of the glyph's strokes, as a share of the way in.")
        slider(form, "Settle", "diveSettle", 0, 1.5, "How long the rain behind takes to "
               + "come to rest after going through: 1 as long as it should, less sooner.")
        freezeCheck = form.check("The chosen glyph stops changing", "diveFreezeCheck",
                                 width: 300)
        freezeCheck.toolTip = "Freeze: once picked, the glyph flown into keeps its shape. "
            + "Off, it slows with the rain to a stop at Freeze at."
        slider(form, "Freeze at", "diveFreezeSize", 0.001, 1, decimals: 3, "Without Freeze, "
               + "how big the glyphs are, as a share of the screen, when the rain dived out "
               + "of has come to a stop.")

        form.gap()
        form.heading("The auto-dive picks glyphs")
        slider(form, "At least", "diveAutoMin", 0, 1, "How bright a glyph the auto-dive "
               + "picks, at least, as a share of the brightest it sees.")
        slider(form, "At most", "diveAutoMax", 0, 1, "And at most.")
        slider(form, "Slows down", "diveAutoSlow", 0, 0.95, "How much the auto-dive slows "
               + "as it goes through a glyph, so the moment can be seen: 0 not at all.")
        slider(form, "Slows from", "diveAutoSlowFrom", 0, 2, "Where it starts slowing, as "
               + "a share of the way in: 1 going through.")
        slider(form, "Back to speed at", "diveAutoSlowTo", 0, 2, "And where it is back to "
               + "speed.")


        form.gap()
        form.heading("What it costs")
        maskCheck = form.check("One-glyph mask", "diveGlyphMaskCheck", width: 130,
                               sameRow: true)
        maskCheck.toolTip = "The world inside the chosen glyph is drawn only where its "
            + "strokes are, and the sheets behind skip what they cover wholly. The same "
            + "picture, for less."
        leanCheck = form.check("Lean shader", "leanShaderCheck", width: 130, offset: 135)
        leanCheck.toolTip = "The rain's fixed settings written into its shader as it's "
            + "made, so the code they switch off is left out: the same picture, about a "
            + "tenth quicker. With or without the dive."
        slider(form, "Stop in a dive (%)", "diveSheetsStop", 0, 20, decimals: 1, "Mid-dive, "
               + "the sheets behind fade out and stop being drawn once less than this share "
               + "of the screen can still show them. 0 draws them till through.")
        slider(form, "Sheets' resolution", "sheetResolution", 0.1, 1, "The sheets behind "
               + "drawn at this share of the picture's resolution: softer, and cheaper.")
        slider(form, "Middle sheet's", "sheetResolutionMiddle", 0.1, 1, "The middle "
               + "sheet's own share.")
        slider(form, "Back sheet's", "sheetResolutionBack", 0.1, 1, "The back sheet's own "
               + "share.")
        slider(form, "World's resolution", "diveWorldResolution", 0.1, 1, "The world inside "
               + "the dive's glyph drawn at this share, eased to full as the glyph fills the "
               + "screen.")
        slider(form, "World's sheets'", "diveWorldSheetResolution", 0.1, 1, "The world's "
               + "own sheets at this share of what they'd otherwise be. Not with the colour "
               + "system on.")

        // --- what is seen on the way ---
        frontCheck = right.heading("The front rain", check: "on", "diveFrontCheck")
        frontCheck.toolTip = "The rain the chosen glyph is made of, glued to it as the camera "
            + "nears, flown through after: the world behind comes in as the glyph loses its "
            + "own colour. Off, the glyph opens straight onto the rain behind."
        slider(right, "Fades from", "diveFrontFadeStart", 0, 6, "How long before going "
               + "through the glyph the front rain starts fading, in seconds of the "
               + "auto-dive's pace.")
        slider(right, "Fades over", "diveFrontFadeLength", 0.05, 8, "How long it takes to "
               + "fade, likewise.")
        slider(right, "Lingers", "diveFrontLinger", 0, 6, "How long it may last over the "
               + "rain arrived at.")
        slider(right, "World comes in", "diveInnerAt", 0.001, 1, decimals: 3, "How much of "
               + "its own colour the chosen glyph has left when the world behind it has "
               + "fully come in.")
        slider(right, "Colour from", "diveColourFrom", 0, 1, "How far in the chosen glyph "
               + "starts losing its own colour: 0 at the start, 1 going through.")
        slider(right, "Colour gone", "diveColourTo", 0, 1.5, "And how far in it has lost "
               + "it all.")
        slider(right, "Glow", "diveGlow", 0, 5, "How bright rain too small to read is shown, "
               + "against its true brightness (1).")
        slider(right, "Slow glow fade", "diveGlowFade", 0, 0.5, decimals: 3, "Stretches the "
               + "chosen glyph's glow past its colour going, as a share of the way in; it "
               + "carries on past arriving as a wash over the new rain.")

        right.gap()
        madeCheck = right.heading("Made of rain", check: "on", "madeOfRainCheck")
        madeCheck.toolTip = "Every glyph of the main rain is a window onto a small rain of "
            + "its own, lit where its drops are and dark where they have gone, over a "
            + "glow of the glyph's own colour. With or without the dive."
        slider(right, "Columns", "madeColumns", 3, 24, decimals: 0, "Columns of the small "
               + "rain across a glyph.")
        slider(right, "Own colour", "madeOwn", 0, 1, "How much of their own colour the "
               + "glyphs keep under the rain in them.")
        slider(right, "Speed", "madeSpeed", 0, 3, "How fast the small rains fall, against "
               + "the main one's.")
        slider(right, "Brightness", "madeBright", 0, 3, "How bright the small rains are.")

        right.gap()
        right.heading("Faux 3D sheets in the dive")
        slider(right, "Sheet parallax", "diveSheetParallax", 0, 1, "How differently the "
               + "sheets grow from the main rain: the middle one slower, the back one "
               + "slower still, the front one faster. 0 all together.")
        sheet1Check = right.check("Middle sheet opens", "diveSheetRain1Check", width: 170,
                                  sameRow: true)
        sheet1Check.toolTip = "The sheet behind's glyphs open onto rain of their own as "
            + "they grow."
        sheet2Check = right.check("Back sheet opens", "diveSheetRain2Check", width: 170,
                                  offset: 175)
        sheet2Check.toolTip = "And the sheet behind that."
        slider(right, "Opens at (px)", "diveSheetOpenAt", 0.01, 10, "How big a cell of the "
               + "rain inside is, in pixels, as a sheet's glyphs start opening.")
        slider(right, "Columns", "diveSheetColumns", 1, 40, decimals: 0, "Columns of the "
               + "rain inside a sheet's glyph.")

        right.gap()
        nearCheck = right.heading("The sheet in front", check: "made of rain", "layer0RainCheck")
        nearCheck.toolTip = "The faux 3D sheet in front: its big glyphs made of rain of "
            + "their own, with or without the dive."
        slider(right, "Columns", "layer0Columns", 1, 24, decimals: 0, "Columns of the rain "
               + "across one of its glyphs.")
        slider(right, "Own colour", "layer0Own", 0, 1, "How much of their own colour its "
               + "glyphs keep under the rain in them.")
        right.gap()
        right.heading("The wheel")
        wheelCheck = right.check("Glides", "diveWheelSmoothCheck", width: 260)
        wheelCheck.toolTip = "A mouse wheel's steps glide in rather than jumping. A "
            + "trackpad's scrolling is smooth already."
        slider(right, "Glide (s)", "diveWheelGlide", 0.02, 1, "How long a step takes to "
               + "glide in.")
    }

    func reload() {
        let config = settings.effectiveConfig
        diveCheck.state = config.dive ? .on : .off
        autoCheck.state = config.diveAuto ? .on : .off
        freezeCheck.state = config.diveFreeze ? .on : .off
        wheelCheck.state = config.diveWheelSmooth ? .on : .off
        frontCheck.state = config.diveFront ? .on : .off
        madeCheck.state = config.madeOfRain ? .on : .off
        sheet1Check.state = config.diveSheetRain1 ? .on : .off
        sheet2Check.state = config.diveSheetRain2 ? .on : .off
        nearCheck.state = config.layer0Rain ? .on : .off
        maskCheck.state = config.diveGlyphMask ? .on : .off
        leanCheck.state = config.leanShader ? .on : .off
        for (key, slider) in sliders {
            if let read = DiveWindow.values[key] { slider.value = read(config) }
        }

        // Dimmed, never disabled — a look is assembled and then revealed.
        let on = config.dive
        let auto = on && config.diveAuto
        let front = on && config.diveFront
        let sheets = on && (config.layer1On || config.layer2On)
        let inUse: [String: Bool] = [
            "diveFreezeSize": on && !config.diveFreeze,
            "diveAutoMin": auto, "diveAutoMax": auto, "diveAutoSlow": auto,
            "diveAutoSlowFrom": auto && config.diveAutoSlow > 0,
            "diveAutoSlowTo": auto && config.diveAutoSlow > 0,
            "diveWheelGlide": on && config.diveWheelSmooth,
            "diveFrontFadeStart": front, "diveFrontFadeLength": front,
            "diveFrontLinger": front, "diveInnerAt": front,
            "madeColumns": config.madeOfRain, "madeOwn": config.madeOfRain,
            "madeSpeed": config.madeOfRain, "madeBright": config.madeOfRain,
            "diveSheetParallax": sheets,
            "diveSheetOpenAt": sheets && (config.diveSheetRain1 || config.diveSheetRain2),
            "diveSheetColumns": sheets && (config.diveSheetRain1 || config.diveSheetRain2),
            "layer0Columns": config.frontLayer && config.layer0Rain,
            "layer0Own": config.frontLayer && config.layer0Rain,
            "diveSheetsStop": sheets,
            "sheetResolution": config.layer1On || config.layer2On,
            "sheetResolutionMiddle": config.layer1On, "sheetResolutionBack": config.layer2On,
            "diveWorldSheetResolution": on && !config.anyLayerTint,
        ]
        for (key, slider) in sliders { slider.isInUse = inUse[key] ?? on }
        form.inUse([autoCheck, freezeCheck, wheelCheck, maskCheck], on)
        form.inUse([leanCheck], true)
        form.inUse([sheet1Check, sheet2Check], sheets)
    }

    private func sliderChanged(_ key: String, _ text: String) {
        settings.set(key, text)
        reload()
    }

    @objc private func changed(_ sender: NSControl) {
        // The defaults are stored as nothing, so only a change is written down.
        func flag(_ key: String, _ button: NSButton, default on: Bool = false) {
            let isOn = button.state == .on
            settings.set(key, isOn == on ? nil : (isOn ? "true" : "false"))
        }
        switch sender {
        case diveCheck: flag("dive", diveCheck)
        case autoCheck: flag("diveAuto", autoCheck)
        case freezeCheck: flag("diveFreeze", freezeCheck, default: true)
        case wheelCheck: flag("diveWheelSmooth", wheelCheck)
        case frontCheck: flag("diveFront", frontCheck, default: true)
        case madeCheck: flag("madeOfRain", madeCheck)
        case sheet1Check: flag("diveSheetRain1", sheet1Check, default: true)
        case sheet2Check: flag("diveSheetRain2", sheet2Check, default: true)
        case nearCheck: flag("layer0Rain", nearCheck, default: true)
        case maskCheck: flag("diveGlyphMask", maskCheck, default: true)
        case leanCheck: flag("leanShader", leanCheck, default: true)
        default: break
        }
        reload()
    }
}
