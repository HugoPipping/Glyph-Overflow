import Foundation

// The parameter names, their defaults and their behaviour are Rezmason's,
// ported from config.js — © 2018 Rezmason, MIT license. See LICENSE at the
// root of this repo, and Tests/ConfigParity, which runs their file against
// this one.

/// Builds a `MatrixConfig` from named parameters.
///
/// Port of the `paramMapping` table and default export of `js/config.js`.
/// This is "link fu" re-implemented: the original reads these from a URL
/// query string, and so can we — but they can equally come from the settings
/// panel or a saved preset.
enum ConfigParams {

    // MARK: - JS-compatible scalar parsing
    //
    // JavaScript's parseFloat/parseInt read a leading number and ignore the
    // rest ("1.5abc" -> 1.5), and yield NaN when there is no number at all.
    // Swift's Double(_:) rejects both, so Scanner is the closer match.

    static func jsParseFloat(_ s: String) -> Double? {
        let scanner = Scanner(string: s)
        guard let value = scanner.scanDouble() else { return nil }
        return value.isNaN ? nil : value
    }

    static func jsParseInt(_ s: String) -> Int? {
        let scanner = Scanner(string: s)
        return scanner.scanInt()
    }

    /// The original's `isTrue`: substring test, not equality.
    static func isTrue(_ s: String) -> Bool {
        s.lowercased().contains("true")
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        max(lo, min(hi, v))
    }

    // MARK: - Colour list parsing

    /// "r,g,b" or "h,s,l" -> one colour.
    static func parseColor(_ s: String, isHSL: Bool) -> MatrixColor? {
        let v = s.split(separator: ",").compactMap { jsParseFloat(String($0)) }
        guard v.count >= 3 else { return nil }
        return isHSL ? .hsl(v[0], v[1], v[2]) : .rgb(v[0], v[1], v[2])
    }

    /// Flat triples -> many colours. Trailing partial group is dropped,
    /// matching the original's `Math.floor(values.length / 3)`.
    static func parseColors(_ s: String, isHSL: Bool) -> [MatrixColor]? {
        let v = s.split(separator: ",").compactMap { jsParseFloat(String($0)) }
        let count = v.count / 3
        guard count > 0 else { return nil }
        return (0..<count).map { i in
            let c = Array(v[(i * 3)..<(i * 3 + 3)])
            return isHSL ? .hsl(c[0], c[1], c[2]) : .rgb(c[0], c[1], c[2])
        }
    }

    /// Flat quadruples (r,g,b,position) -> a palette ramp.
    static func parsePalette(_ s: String, isHSL: Bool) -> [PaletteEntry]? {
        let v = s.split(separator: ",").compactMap { jsParseFloat(String($0)) }
        let count = v.count / 4
        guard count > 0 else { return nil }
        return (0..<count).map { i in
            let c = Array(v[(i * 4)..<(i * 4 + 4)])
            let color: MatrixColor = isHSL ? .hsl(c[0], c[1], c[2]) : .rgb(c[0], c[1], c[2])
            return PaletteEntry(color: color, at: c[3])
        }
    }

    // MARK: - Parameter table

    /// `key` is the config field a parameter targets — several parameter
    /// names share one key (e.g. `width` and `numColumns`), which is how the
    /// original's aliases work.
    private struct ParamSpec {
        let key: String
        let apply: (String) -> ((inout MatrixConfig) -> Void)?
    }

    /// How far a number is allowed to go when nothing narrower is stated.
    ///
    /// Most settings name their own range; the rest used to have none at all,
    /// which meant a pasted `fallSpeed=1e309` stored **infinity** and every
    /// frame afterwards multiplied by it. A screensaver takes whatever a link
    /// hands it, from a stranger or from a typo, so "no range" cannot mean "any
    /// number at all". A million is far outside anything meaningful here and
    /// still leaves every honest value untouched.
    static let numberBackstop = 1_000_000.0

    private static func number(_ key: String,
                               lo: Double = -numberBackstop,
                               hi: Double = numberBackstop,
                               _ set: @escaping (inout MatrixConfig, Double) -> Void) -> ParamSpec {
        ParamSpec(key: key) { s in
            guard let v = jsParseFloat(s) else { return nil }
            // The clamp is what stops an infinity, now that the default range
            // is finite: clamp(inf, -backstop, backstop) is the backstop. An
            // explicit `guard v.isFinite` sat here for a while and no test
            // could reach it, so it went.
            let clamped = clamp(v, lo, hi)
            return { c in set(&c, clamped) }
        }
    }

    /// A whole number with a range, for the few settings that size something.
    ///
    /// Kept separate from `number` because these do not describe a look — they
    /// decide how many rows of texture to allocate, and a bad one is not an odd
    /// picture but a dead process.
    private static func count(_ key: String, lo: Int, hi: Int,
                              _ set: @escaping (inout MatrixConfig, Int) -> Void) -> ParamSpec {
        ParamSpec(key: key) { s in
            guard let v = jsParseInt(s) else { return nil }
            let clamped = max(lo, min(hi, v))
            return { c in set(&c, clamped) }
        }
    }

    private static func flag(_ key: String,
                             _ set: @escaping (inout MatrixConfig, Bool) -> Void) -> ParamSpec {
        ParamSpec(key: key) { s in { c in set(&c, isTrue(s)) } }
    }

    private static func text(_ key: String,
                             _ set: @escaping (inout MatrixConfig, String) -> Void) -> ParamSpec {
        ParamSpec(key: key) { s in { c in set(&c, s) } }
    }

    private static let specs: [String: ParamSpec] = {
        var t: [String: ParamSpec] = [:]

        // Handled specially in build(), but must be recognised so they are
        // not reported as unknown.
        t["version"] = text("version") { _, _ in }
        t["font"] = text("font") { _, _ in }
        t["testFix"] = text("testFix") { c, v in c.testFix = v }

        t["effect"] = text("effect") { c, v in c.effect = v }
        t["camera"] = flag("useCamera") { c, v in c.useCamera = v }

        // The grid, and the one setting that could kill the process outright.
        // `numColumns=0` asked Metal for a texture of height zero and
        // `numColumns=-1` for one of height 18,446,744,073,709,551,615; both
        // are assertion failures inside Metal, which does not throw — it aborts.
        // One number in a pasted link took the whole screensaver down with it.
        // The ceiling is the largest grid that still renders comfortably; the
        // renderer clamps again where the number is *used*, because that is
        // where the texture is actually made.
        t["numColumns"] = count("numColumns", lo: 1, hi: 4096) { c, v in c.numColumns = v }
        // Density multiplies the column count in volumetric mode, so it sizes
        // buffers too; resolution scales the whole render target against the
        // drawable, and a large one asks Metal for a texture wider than it
        // will make. Both are ranges the settings panel already offers.
        t["density"] = number("density", lo: 0, hi: 8) { c, v in c.density = v }
        t["resolution"] = number("resolution", lo: 0.05, hi: 2) { c, v in c.resolution = v }
        t["animationSpeed"] = number("animationSpeed") { c, v in c.animationSpeed = v }
        t["forwardSpeed"] = number("forwardSpeed") { c, v in c.forwardSpeed = v }
        t["cycleSpeed"] = number("cycleSpeed") { c, v in c.cycleSpeed = v }
        t["fallSpeed"] = number("fallSpeed") { c, v in c.fallSpeed = v }
        t["raindropLength"] = number("raindropLength") { c, v in c.raindropLength = v }

        // The only parameter that changes units: degrees in, radians stored.
        // Bounded in degrees, before the conversion — a full turn either way is
        // every slant there is, and any number of turns past that is the same
        // picture arrived at more slowly. Built on `number` rather than by hand
        // so it cannot miss the checks the other hundred and seventy-nine get;
        // written by hand it was the one parameter that still accepted an
        // infinity.
        t["slant"] = number("slant", lo: -360, hi: 360) { c, v in c.slant = v * .pi / 180 }

        t["bloomSize"] = number("bloomSize", lo: 0, hi: 1) { c, v in c.bloomSize = v }
        t["bloomStrength"] = number("bloomStrength", lo: 0, hi: 1) { c, v in c.bloomStrength = v }
        t["ditherMagnitude"] = number("ditherMagnitude", lo: 0, hi: 1) { c, v in c.ditherMagnitude = v }
        t["cursorIntensity"] = number("cursorIntensity", lo: 0) { c, v in c.cursorIntensity = v }
        t["glyphIntensity"] = number("glyphIntensity", lo: 0) { c, v in c.glyphIntensity = v }
        t["glyphRotation"] = number("glyphRotation", lo: 0) { c, v in c.glyphRotation = v }
        t["fps"] = number("fps", lo: 0, hi: 60) { c, v in c.fps = v }

        t["volumetric"] = flag("volumetric") { c, v in c.volumetric = v }
        t["glyphFlip"] = flag("glyphFlip") { c, v in c.glyphFlip = v }
        t["skipIntro"] = flag("skipIntro") { c, v in c.skipIntro = v }
        // Not in the original's parameter table; see MatrixConfig.
        t["skipBlankGlyphs"] = flag("skipBlankGlyphs") { c, v in c.skipBlankGlyphs = v }
        t["isometric"] = flag("isometric") { c, v in c.isometric = v }

        // Depth of field. Not in the original; volumetric mode only.
        // Background picture. Not in the original.
        t["background"] = text("background") { c, v in c.background = v }
        t["backgroundDim"] = number("backgroundDim", lo: 0, hi: 1) { c, v in c.backgroundDim = v }
        t["backgroundBlur"] = number("backgroundBlur", lo: 0, hi: 1) { c, v in c.backgroundBlur = v }
        t["paletteFromBackground"] = flag("paletteFromBackground") { c, v in
            c.paletteFromBackground = v
        }
        t["paletteSaturation"] = number("paletteSaturation", lo: 0, hi: 3) { c, v in
            c.paletteSaturation = v
        }

        // Rings and waves, each on its own terms, spelled as on the web. Not
        // in the original. No ranges: nothing here can hurt the renderer,
        // which holds speeds and widths off zero where it uses them.
        t["ripplesOn"] = flag("ripplesOn") { c, v in c.ripplesOn = v }
        t["wavesOn"] = flag("wavesOn") { c, v in c.wavesOn = v }
        t["ringOnClick"] = flag("ringOnClick") { c, v in c.ringOnClick = v }
        t["ringAtPointer"] = flag("ringAtPointer") { c, v in c.ringAtPointer = v }
        t["ringEvery"] = number("ringEvery") { c, v in c.ringEvery = v }
        t["ringShape"] = text("ringShape") { c, v in
            c.ringShape = ["box", "circle"].contains(v) ? v : nil
        }
        t["ringSpeed"] = number("ringSpeed") { c, v in c.ringSpeed = v }
        t["ringWidth"] = number("ringWidth") { c, v in c.ringWidth = v }
        t["waveOnClick"] = flag("waveOnClick") { c, v in c.waveOnClick = v }
        t["waveAtPointer"] = flag("waveAtPointer") { c, v in c.waveAtPointer = v }
        t["waveEvery"] = number("waveEvery") { c, v in c.waveEvery = v }
        t["waveSpeed"] = number("waveSpeed") { c, v in c.waveSpeed = v }
        t["waveStrength"] = number("waveStrength") { c, v in c.waveStrength = v }
        t["waveTravels"] = flag("waveTravels") { c, v in c.waveTravels = v }
        t["waveWidth"] = number("waveWidth") { c, v in c.waveWidth = v }

        // The dive, spelled as on the web (deep-matrix). Only what would break
        // the flight is held: a speed of nothing never arrives, and fewer than
        // two columns behind a glyph leaves no room to fly.
        t["dive"] = flag("dive") { c, v in c.dive = v }
        t["diveAuto"] = flag("diveAuto") { c, v in c.diveAuto = v }
        t["diveAutoMin"] = number("diveAutoMin") { c, v in c.diveAutoMin = v }
        t["diveAutoMax"] = number("diveAutoMax") { c, v in c.diveAutoMax = v }
        t["diveSpeed"] = number("diveSpeed", lo: 0.05) { c, v in c.diveSpeed = v }
        t["diveColumns"] = number("diveColumns", lo: 2) { c, v in c.diveColumns = v }
        t["diveSlow"] = number("diveSlow") { c, v in c.diveSlow = v }
        t["diveFlash"] = number("diveFlash", lo: 0) { c, v in c.diveFlash = v }
        t["diveHold"] = number("diveHold") { c, v in c.diveHold = v }
        t["diveFloor"] = number("diveFloor") { c, v in c.diveFloor = v }
        t["diveOpen"] = number("diveOpen") { c, v in c.diveOpen = v }
        t["diveParallax"] = number("diveParallax") { c, v in c.diveParallax = v }
        t["diveCentring"] = number("diveCentring") { c, v in c.diveCentring = v }
        t["diveSnap"] = number("diveSnap") { c, v in c.diveSnap = v }
        t["diveSettle"] = number("diveSettle") { c, v in c.diveSettle = v }
        t["diveGlow"] = number("diveGlow", lo: 0) { c, v in c.diveGlow = v }
        t["diveSheetParallax"] = number("diveSheetParallax") { c, v in c.diveSheetParallax = v }
        t["diveFreeze"] = flag("diveFreeze") { c, v in c.diveFreeze = v }
        t["diveFreezeSize"] = number("diveFreezeSize", lo: 0.001) { c, v in c.diveFreezeSize = v }
        t["diveFront"] = flag("diveFront") { c, v in c.diveFront = v }
        t["diveFrontFadeStart"] = number("diveFrontFadeStart") { c, v in c.diveFrontFadeStart = v }
        t["diveFrontFadeLength"] = number("diveFrontFadeLength") { c, v in
            c.diveFrontFadeLength = v
        }
        t["diveFrontLinger"] = number("diveFrontLinger") { c, v in c.diveFrontLinger = v }
        t["diveInnerAt"] = number("diveInnerAt") { c, v in c.diveInnerAt = v }
        t["diveColourFrom"] = number("diveColourFrom") { c, v in c.diveColourFrom = v }
        t["diveColourTo"] = number("diveColourTo") { c, v in c.diveColourTo = v }
        t["diveGlowFade"] = number("diveGlowFade") { c, v in c.diveGlowFade = v }
        t["diveAutoSlow"] = number("diveAutoSlow") { c, v in c.diveAutoSlow = v }
        t["diveAutoSlowFrom"] = number("diveAutoSlowFrom") { c, v in c.diveAutoSlowFrom = v }
        t["diveAutoSlowTo"] = number("diveAutoSlowTo") { c, v in c.diveAutoSlowTo = v }
        t["diveWheelSmooth"] = flag("diveWheelSmooth") { c, v in c.diveWheelSmooth = v }
        t["diveWheelGlide"] = number("diveWheelGlide") { c, v in c.diveWheelGlide = v }
        t["leanShader"] = flag("leanShader") { c, v in c.leanShader = v }
        t["spacePauses"] = flag("spacePauses") { c, v in c.spacePauses = v }
        t["diveGlyphMask"] = flag("diveGlyphMask") { c, v in c.diveGlyphMask = v }
        t["diveSheetsStop"] = number("diveSheetsStop", lo: 0) { c, v in c.diveSheetsStop = v }
        t["sheetResolution"] = number("sheetResolution", lo: 0.1, hi: 1) { c, v in c.sheetResolution = v }
        t["sheetResolutionMiddle"] = number("sheetResolutionMiddle", lo: 0.1, hi: 1) { c, v in c.sheetResolutionMiddle = v }
        t["sheetResolutionBack"] = number("sheetResolutionBack", lo: 0.1, hi: 1) { c, v in c.sheetResolutionBack = v }
        t["diveWorldResolution"] = number("diveWorldResolution", lo: 0.1, hi: 1) { c, v in c.diveWorldResolution = v }
        t["diveWorldSheetResolution"] = number("diveWorldSheetResolution", lo: 0.1, hi: 1) { c, v in
            c.diveWorldSheetResolution = v
        }
        t["diveSheetRain1"] = flag("diveSheetRain1") { c, v in c.diveSheetRain1 = v }
        t["diveSheetRain2"] = flag("diveSheetRain2") { c, v in c.diveSheetRain2 = v }
        // A cell of nothing never opens, and a glyph needs at least one column.
        t["diveSheetOpenAt"] = number("diveSheetOpenAt", lo: 0.01) { c, v in c.diveSheetOpenAt = v }
        t["diveSheetColumns"] = number("diveSheetColumns", lo: 1) { c, v in c.diveSheetColumns = v }
        t["madeOfRain"] = flag("madeOfRain") { c, v in c.madeOfRain = v }
        t["madeColumns"] = number("madeColumns", lo: 1) { c, v in c.madeColumns = v }
        t["madeOwn"] = number("madeOwn") { c, v in c.madeOwn = v }
        t["madeSpeed"] = number("madeSpeed") { c, v in c.madeSpeed = v }
        t["madeBright"] = number("madeBright") { c, v in c.madeBright = v }
        t["layer0Rain"] = flag("layer0Rain") { c, v in c.layer0Rain = v }
        t["layer0Columns"] = number("layer0Columns", lo: 1) { c, v in c.layer0Columns = v }
        t["layer0Own"] = number("layer0Own") { c, v in c.layer0Own = v }

        // Faux 3D layers. Not in the original.
        // The old count, kept for every link and preset that carries it: one
        // means the near sheet, two means both. The panel writes the two flags
        // below instead, so nothing new is written in this shape.
        t["layers"] = ParamSpec(key: "layers") { s in
            guard let v = jsParseInt(s) else { return nil }
            return { c in
                c.layer1On = v >= 1
                c.layer2On = v >= 2
            }
        }
        t["layer1"] = flag("layer1") { c, v in c.layer1On = v }
        t["layer2"] = flag("layer2") { c, v in c.layer2On = v }
        t["frontLayer"] = flag("frontLayer") { c, v in c.frontLayer = v }
        for (name, apply) in [
            ("layer1Scale", { (c: inout MatrixConfig, v: Double) in c.layer1Scale = v }),
            ("layer1Brightness", { c, v in c.layer1Brightness = v }),
            ("layer1FallSpeed", { c, v in c.layer1FallSpeed = v }),
            ("layer1Drops", { c, v in c.layer1Drops = v }),
            ("layer1CycleSpeed", { c, v in c.layer1CycleSpeed = v }),
            ("layer2Scale", { c, v in c.layer2Scale = v }),
            ("layer2Brightness", { c, v in c.layer2Brightness = v }),
            ("layer2FallSpeed", { c, v in c.layer2FallSpeed = v }),
            ("layer2Drops", { c, v in c.layer2Drops = v }),
            ("layer2CycleSpeed", { c, v in c.layer2CycleSpeed = v }),
            ("frontScale", { c, v in c.frontScale = v }),
            ("frontBrightness", { c, v in c.frontBrightness = v }),
            ("frontFallSpeed", { c, v in c.frontFallSpeed = v }),
            ("frontDrops", { c, v in c.frontDrops = v }),
            ("frontCycleSpeed", { c, v in c.frontCycleSpeed = v }),
        ] as [(String, (inout MatrixConfig, Double) -> Void)] {
            // A floor rather than nought, because none of these means anything
            // at nought: a sheet of no size, no brightness or no drops is a
            // sheet that is not there, and there is a switch for that.
            t[name] = number(name, lo: 0.02, hi: 8, apply)
        }

        // The three scales get a ceiling of their own. Eight was the same
        // number as its neighbours rather than a measured one, and it is the
        // wrong number here: a sheet's scale is a multiple of the column count,
        // so it is the one knob that buys a genuinely denser backdrop at a
        // modest main grid — and at every layer wide open with a thousand
        // columns neither the card nor the processor is troubled, so there is
        // no reason to stop at eight.
        for (name, apply) in [
            ("layer1Scale", { (c: inout MatrixConfig, v: Double) in c.layer1Scale = v }),
            ("layer2Scale", { c, v in c.layer2Scale = v }),
            ("frontScale", { c, v in c.frontScale = v }),
        ] as [(String, (inout MatrixConfig, Double) -> Void)] {
            t[name] = number(name, lo: 0.02, hi: 24, apply)
        }

        // Blur is the exception, and it was sharing the floor above — so a
        // sheet could be made *nearly* sharp and never sharp, however far left
        // the slider went. Nought is the one value it most obviously needs.
        //
        // The ceiling is the same 8 as its neighbours, while the sliders still
        // stop at 1. One is the most anyone wants by hand; the box takes what
        // is typed into it, so a link or a typed number can go far past the
        // knob without the knob having to offer a range nobody drags into.
        for (name, apply) in [
            ("layer1Blur", { (c: inout MatrixConfig, v: Double) in c.layer1Blur = v }),
            ("layer2Blur", { c, v in c.layer2Blur = v }),
            ("frontBlur", { c, v in c.frontBlur = v }),
        ] as [(String, (inout MatrixConfig, Double) -> Void)] {
            t[name] = number(name, lo: 0, hi: 8, apply)
        }

        // Each layer's own colour, from deep-matrix and spelled as it is there
        // (`layer0` is the sheet in front). No range of their own: nothing here
        // can hurt the renderer, which clamps them where it uses them, to the
        // same 0–1 and 0–360 the web clamps them to as it reads them. So the
        // stored number can differ for a value out of range; the picture cannot.
        for (name, apply) in [
            ("mainTint", { (c: inout MatrixConfig, v: Double) in c.mainTint = v }),
            ("mainTintHue", { c, v in c.mainTintHue = v }),
            ("layer0Tint", { c, v in c.layer0Tint = v }),
            ("layer0TintHue", { c, v in c.layer0TintHue = v }),
            ("layer1Tint", { c, v in c.layer1Tint = v }),
            ("layer1TintHue", { c, v in c.layer1TintHue = v }),
            ("layer2Tint", { c, v in c.layer2Tint = v }),
            ("layer2TintHue", { c, v in c.layer2TintHue = v }),
            // How much glyphs cover what is behind them; clamped to 0–1 where
            // the renderer uses it.
            ("glyphOpacity", { c, v in c.glyphOpacity = v }),
            ("layer0Opacity", { c, v in c.layer0Opacity = v }),
        ] as [(String, (inout MatrixConfig, Double) -> Void)] {
            t[name] = number(name, apply)
        }

        // The style that writes one character per cell was called "letters"
        // until it was called "glyphs" — the panels say glyphs everywhere now,
        // since that is what the rain is made of and what these actually are.
        // Every link and preset already saved says the old word, so it is read
        // as the new one here and nothing downstream needs to know there were
        // ever two spellings. The same courtesy the words → messages rename got.
        func writtenStyle(_ value: String) -> String {
            value == "letters" ? "glyphs" : value
        }

        // Words and a clock in the rain. Not in the original.
        t["clock"] = flag("clock") { c, v in c.clock = v }
        t["clockStyle"] = text("clockStyle") { c, v in c.clockStyle = writtenStyle(v) }
        t["clock24"] = flag("clock24") { c, v in c.clock24 = v }
        t["clockSeconds"] = flag("clockSeconds") { c, v in c.clockSeconds = v }
        t["clockDate"] = flag("clockDate") { c, v in c.clockDate = v }
        t["clockSize"] = number("clockSize", lo: 0.05, hi: 1) { c, v in c.clockSize = v }
        t["clockPosition"] = text("clockPosition") { c, v in c.clockPosition = v }
        t["fpsCounter"] = flag("fpsCounter") { c, v in c.fpsCounter = v }
        t["fpsCorner"] = text("fpsCorner") { c, v in c.fpsCorner = v }
        // Twenty cells in from a corner is already most of a small grid; past
        // that the counter would be hiding behind the rain in the middle.
        t["fpsInset"] = number("fpsInset", lo: 0, hi: 20) { c, v in c.fpsInset = v }
        t["fpsSize"] = number("fpsSize", lo: 0.005, hi: 0.3) { c, v in c.fpsSize = v }
        t["clockOrientation"] = text("clockOrientation") { c, v in c.clockOrientation = v }
        t["clockDateSize"] = number("clockDateSize", lo: 0.1, hi: 1.5) { c, v in
            c.clockDateSize = v
        }
        t["clockDateGap"] = number("clockDateGap", lo: 0, hi: 2) { c, v in c.clockDateGap = v }
        t["clockEvery"] = number("clockEvery", lo: 0, hi: 3600) { c, v in c.clockEvery = v }
        // Nought is a real value here — it means the clock never leaves — so
        // the floor is nought and not the half-second the rest of the timers
        // use. Typing 0 and getting 0.5 back was the parser refusing to hear
        // the one answer the setting most wanted to give.
        t["clockHold"] = number("clockHold", lo: 0, hi: 3600) { c, v in c.clockHold = v }

        t["messages"] = text("messages") { c, v in c.messages = v }
        t["showMessages"] = flag("showMessages") { c, v in c.showMessages = v }
        t["introWritesMessage"] = flag("introWritesMessage") { c, v in
            c.introWritesMessage = v
        }
        t["messageStyle"] = text("messageStyle") { c, v in c.messageStyle = writtenStyle(v) }
        t["messageSize"] = number("messageSize", lo: 0.05, hi: 1) { c, v in c.messageSize = v }
        t["messagePlacement"] = text("messagePlacement") { c, v in c.messagePlacement = v }
        t["messageOrientation"] = text("messageOrientation") { c, v in c.messageOrientation = v }
        t["messageOrder"] = text("messageOrder") { c, v in c.messageOrder = v }
        t["messageReveal"] = text("messageReveal") { c, v in c.messageReveal = v }
        t["messageExit"] = text("messageExit") { c, v in c.messageExit = v }
        t["messageCorrupt"] = number("messageCorrupt", lo: 0, hi: 30) { c, v in c.messageCorrupt = v }
        t["messageWriteDelay"] = number("messageWriteDelay", lo: 0, hi: 8) { c, v in
            c.messageWriteDelay = v
        }
        t["messageEvery"] = number("messageEvery", lo: 0, hi: 3600) { c, v in c.messageEvery = v }
        t["messageHold"] = number("messageHold", lo: 0.5, hi: 3600) { c, v in c.messageHold = v }

        t["clockLegibility"] = number("clockLegibility", lo: 0, hi: 1) { c, v in
            c.clockLegibility = v
        }
        t["clockFade"] = number("clockFade", lo: 0.05, hi: 10) { c, v in c.clockFade = v }
        t["clockFont"] = text("clockFont") { c, v in c.clockFont = v }
        t["clockBold"] = flag("clockBold") { c, v in c.clockBold = v }
        t["clockColor"] = text("clockColorSource") { c, v in c.clockColorSource = v }
        t["clockLetterSize"] = number("clockLetterSize", lo: 0.4, hi: 1.6) { c, v in
            c.clockLetterSize = v
        }

        t["messageLegibility"] = number("messageLegibility", lo: 0, hi: 1) { c, v in
            c.messageLegibility = v
        }
        t["messageFade"] = number("messageFade", lo: 0.05, hi: 10) { c, v in c.messageFade = v }
        t["messageFont"] = text("messageFont") { c, v in c.messageFont = v }
        t["messageBold"] = flag("messageBold") { c, v in c.messageBold = v }
        t["messageColor"] = text("messageColorSource") { c, v in c.messageColorSource = v }
        t["messageLetterSize"] = number("messageLetterSize", lo: 0.4, hi: 1.6) { c, v in
            c.messageLetterSize = v
        }

        // The five names from when words and the clock shared one look. Kept
        // so that links written before the split still work, and they set both
        // sides — which is what they meant when there was only one.
        t["textLegibility"] = number("textLegibility", lo: 0, hi: 1) { c, v in
            c.clockLegibility = v
            c.messageLegibility = v
        }
        t["textFade"] = number("textFade", lo: 0.05, hi: 10) { c, v in
            c.clockFade = v
            c.messageFade = v
        }
        t["textFont"] = text("textFont") { c, v in
            c.clockFont = v
            c.messageFont = v
        }
        t["textBold"] = flag("textBold") { c, v in
            c.clockBold = v
            c.messageBold = v
        }
        t["textLetterSize"] = number("textLetterSize", lo: 0.4, hi: 1.6) { c, v in
            c.clockLetterSize = v
            c.messageLetterSize = v
        }
        t["textColor"] = text("textColorSource") { c, v in
            c.clockColorSource = v
            c.messageColorSource = v
        }

        // Glyphs from an installed font. Not in the original.
        t["fontFamily"] = text("customFontName") { c, v in c.customFontName = v }
        t["fontFile"] = text("customFontName") { c, v in c.customFontName = v }
        t["glyphs"] = text("customGlyphs") { c, v in c.customGlyphs = v }
        t["effectImage"] = text("effectImagePath") { c, v in c.effectImagePath = v }
        t["glyphBold"] = flag("glyphBold") { c, v in c.glyphBold = v }
        t["glyphLetterSize"] = number("glyphLetterSize", lo: 0.4, hi: 1.6) { c, v in
            c.glyphLetterSize = v
        }

        // The screen the rain is being shown on. Not in the original.
        t["crt"] = flag("crt") { c, v in c.crt = v }
        t["crtStrength"] = number("crtStrength", lo: 0, hi: 1) { c, v in c.crtStrength = v }
        t["crtCurvature"] = number("crtCurvature", lo: 0, hi: 1) { c, v in c.crtCurvature = v }
        t["crtFillScreen"] = flag("crtFillScreen") { c, v in c.crtFillScreen = v }
        t["crtCorner"] = number("crtCorner", lo: 0, hi: 1) { c, v in c.crtCorner = v }
        t["crtVignette"] = number("crtVignette", lo: 0, hi: 1) { c, v in c.crtVignette = v }
        t["crtBezel"] = number("crtBezel", lo: 0, hi: 1) { c, v in c.crtBezel = v }
        t["crtScanlineSpacing"] = number("crtScanlineSpacing", lo: 1, hi: 16) { c, v in
            c.crtScanlineSpacing = v
        }
        t["crtRasterDive"] = flag("crtRasterDive") { c, v in c.crtRasterDive = v }
        t["crtScanlineDiveStrength"] = number("crtScanlineDiveStrength") { c, v in
            c.crtScanlineDiveStrength = v
        }
        t["crtScanlineStrength"] = number("crtScanlineStrength", lo: 0, hi: 1) { c, v in
            c.crtScanlineStrength = v
        }
        t["crtBeamBloom"] = number("crtBeamBloom", lo: 0, hi: 1) { c, v in c.crtBeamBloom = v }
        t["crtMask"] = text("crtMask") { c, v in c.crtMask = v }
        t["crtMaskPitch"] = number("crtMaskPitch", lo: 2, hi: 16) { c, v in c.crtMaskPitch = v }
        t["crtMaskStrength"] = number("crtMaskStrength", lo: 0, hi: 1) { c, v in
            c.crtMaskStrength = v
        }
        t["crtBrightness"] = number("crtBrightness", lo: 0.25, hi: 3) { c, v in
            c.crtBrightness = v
        }
        t["crtAfterglow"] = number("crtAfterglow", lo: 0, hi: 5) { c, v in c.crtAfterglow = v }
        t["crtFlicker"] = number("crtFlicker", lo: 0, hi: 1) { c, v in c.crtFlicker = v }
        t["crtRoll"] = number("crtRoll", lo: 0, hi: 1) { c, v in c.crtRoll = v }
        t["crtRollSpeed"] = number("crtRollSpeed", lo: 0.01, hi: 2) { c, v in c.crtRollSpeed = v }
        t["crtTube"] = flag("crtTube") { c, v in c.crtTube = v }
        t["crtRaster"] = flag("crtRaster") { c, v in c.crtRaster = v }
        t["crtPhosphor"] = flag("crtPhosphor") { c, v in c.crtPhosphor = v }
        t["crtFaults"] = flag("crtFaults") { c, v in c.crtFaults = v }
        t["crtFadeIn"] = number("crtFadeIn", lo: 0, hi: 600) { c, v in c.crtFadeIn = v }
        t["crtFadeInAt"] = number("crtFadeInAt", lo: 0, hi: 3600) { c, v in c.crtFadeInAt = v }
        t["crtFadeOut"] = number("crtFadeOut", lo: 0, hi: 600) { c, v in c.crtFadeOut = v }
        t["crtFadeOutAt"] = number("crtFadeOutAt", lo: 0, hi: 3600) { c, v in
            c.crtFadeOutAt = v
        }
        t["crtNoise"] = number("crtNoise", lo: 0, hi: 1) { c, v in c.crtNoise = v }
        t["crtNoiseSize"] = number("crtNoiseSize", lo: 1, hi: 8) { c, v in c.crtNoiseSize = v }
        t["crtJitter"] = number("crtJitter", lo: 0, hi: 1) { c, v in c.crtJitter = v }
        // Below a pixel a band has no height to divide by; nothing else breaks.
        t["crtJitterHeight"] = number("crtJitterHeight", lo: 1) { c, v in c.crtJitterHeight = v }
        t["crtVertical"] = flag("crtVertical") { c, v in c.crtVertical = v }
        t["crtLens"] = number("crtLens", lo: 0) { c, v in c.crtLens = v }
        t["filmGrain"] = number("filmGrain", lo: 0) { c, v in c.filmGrain = v }
        // A grain under half a pixel is finer than the screen can show.
        t["filmGrainSize"] = number("filmGrainSize", lo: 0.5) { c, v in c.filmGrainSize = v }
        t["crtRGBShift"] = number("crtRGBShift", lo: 0, hi: 1) { c, v in c.crtRGBShift = v }
        t["crtAmbient"] = number("crtAmbient", lo: 0, hi: 1) { c, v in c.crtAmbient = v }

        t["volumetricTextDepth"] = number("volumetricTextDepth", lo: 0, hi: 1) { c, v in
            c.volumetricTextDepth = v
        }
        t["volumetricTextDepthSpread"] = number("volumetricTextDepthSpread",
                                                lo: 0.01, hi: 1) { c, v in
            c.volumetricTextDepthSpread = v
        }
        t["volumetricTextOnScreen"] = flag("volumetricTextOnScreen") { c, v in
            c.volumetricTextOnScreen = v
        }
        t["volumetricTextCentreBias"] = number("volumetricTextCentreBias",
                                               lo: 0, hi: 4) { c, v in
            c.volumetricTextCentreBias = v
        }
        t["volumetricTextMinGlyph"] = number("volumetricTextMinGlyph",
                                             lo: 0, hi: 0.04) { c, v in
            c.volumetricTextMinGlyph = v
        }
        // The focal-plane model these replace — dofStrength, focalDepth,
        // focalRange — is gone rather than aliased. They were ours, never the
        // original's, and a link still carrying them now says so out loud
        // instead of quietly doing nothing.
        // Same ceiling as the faux-3D sheets and for the same reason: the
        // slider stops at 1 and the box does not. 1 is a soft, believable
        // amount; a near column is enormous on screen, so smearing one away
        // entirely takes several times that.
        t["nearBlur"] = number("nearBlur", lo: 0, hi: 8) { c, v in c.nearBlur = v }
        t["nearBlurFrom"] = number("nearBlurFrom", lo: 0, hi: 0.99) { c, v in
            c.nearBlurFrom = v
        }
        t["nearBlurCurve"] = number("nearBlurCurve", lo: -1, hi: 1) { c, v in
            c.nearBlurCurve = v
        }
        t["loops"] = flag("loops") { c, v in c.loops = v }

        // In the original this is a remote image URL. Offline, it is a path.
        t["url"] = text("backgroundImagePath") { c, v in c.backgroundImagePath = v }

        // Colours, in RGB and HSL flavours.
        for (name, isHSL) in [("palette", false), ("paletteHSL", true)] {
            t[name] = ParamSpec(key: "palette") { s in
                guard let p = parsePalette(s, isHSL: isHSL) else { return nil }
                return { c in c.palette = p }
            }
        }
        for (name, isHSL) in [("stripeColors", false), ("stripeHSL", true)] {
            t[name] = ParamSpec(key: "stripeColors") { s in
                guard let v = parseColors(s, isHSL: isHSL) else { return nil }
                return { c in c.stripeColors = v }
            }
        }
        for (name, isHSL) in [("backgroundColor", false), ("backgroundHSL", true)] {
            t[name] = ParamSpec(key: "backgroundColor") { s in
                guard let v = parseColor(s, isHSL: isHSL) else { return nil }
                return { c in c.backgroundColor = v }
            }
        }
        for (name, isHSL) in [("cursorColor", false), ("cursorHSL", true)] {
            t[name] = ParamSpec(key: "cursorColor") { s in
                guard let v = parseColor(s, isHSL: isHSL) else { return nil }
                return { c in c.cursorColor = v }
            }
        }
        for (name, isHSL) in [("glintColor", false), ("glintHSL", true)] {
            t[name] = ParamSpec(key: "glintColor") { s in
                guard let v = parseColor(s, isHSL: isHSL) else { return nil }
                return { c in c.glintColor = v }
            }
        }

        // Empty clears it back to "follow the palette", which is the one colour
        // here that has a meaningful absence.
        for (name, isHSL) in [("crtAfterglowColor", false), ("crtAfterglowHSL", true)] {
            t[name] = ParamSpec(key: "crtAfterglowTint") { s in
                if s.isEmpty { return { c in c.crtAfterglowTint = nil } }
                guard let v = parseColor(s, isHSL: isHSL) else { return nil }
                return { c in c.crtAfterglowTint = v }
            }
        }

        // Aliases, from the bottom of the original's paramMapping.
        t["paletteRGB"] = t["palette"]
        t["stripeRGB"] = t["stripeColors"]
        t["backgroundRGB"] = t["backgroundColor"]
        t["cursorRGB"] = t["cursorColor"]
        t["glintRGB"] = t["glintColor"]
        t["width"] = t["numColumns"]
        t["dropLength"] = t["raindropLength"]
        t["angle"] = t["slant"]
        t["colors"] = t["stripeColors"]

        // Recognised by the original but with no effect here.
        t["renderer"] = text("renderer") { _, _ in }
        t["suppressWarnings"] = flag("suppressWarnings") { _, _ in }
        t["once"] = flag("once") { _, _ in }

        // Older names, from when this feature was called "words". Every one of
        // them is the same setting under a different spelling, kept so that
        // links and presets written before the rename still work. Added last,
        // once the names they point at exist.
        for (old, new) in ConfigParams.renamed where t[old] == nil {
            t[old] = t[new]
        }

        return t
    }()

    /// What each old name now means. Also the list the documentation check
    /// skips: the reference says what a setting does, and saying it twice
    /// under two spellings would make the list longer without making it
    /// clearer.
    /// Older names that set more than one of today's settings at once, from
    /// when the clock and the messages shared their look.
    static let sharedTextNames: [String: [String]] = [
        "textLegibility": ["clockLegibility", "messageLegibility"],
        "textFade": ["clockFade", "messageFade"],
        "textFont": ["clockFont", "messageFont"],
        "textBold": ["clockBold", "messageBold"],
        "textColor": ["clockColor", "messageColor"],
    ]

    /// Every name that is a spelling of something with a newer name.
    static var legacyNames: Set<String> {
        Set(renamed.keys).union(sharedTextNames.keys).union(sharedRippleNames)
    }

    /// Rings and waves once shared one switch, one timer and one speed, with a
    /// style saying which of them played.
    static let sharedRippleNames: Set<String> = [
        "clickRipples", "clickRipplesAtPointer", "clickRippleStyle", "clickRippleSpeed",
        "autoRippleEvery", "clickWaveStrength", "clickWaveTravels", "clickWaveWidth",
    ]

    /// Reads those older settings into the rings' and waves' own, as the web
    /// does (`migrateParams`): each goes to whichever of the two it worked, as
    /// `clickRippleStyle` said, unless the newer name is there already.
    static func upgradeRipples(_ params: [String: String]) -> [String: String] {
        guard params.keys.contains(where: sharedRippleNames.contains) else { return params }
        var next = params
        let style = ["ring", "wave", "both"].contains(params["clickRippleStyle"] ?? "")
            ? params["clickRippleStyle"]! : "ring"
        func carry(_ from: String, _ to: String) {
            if let value = params[from], next[to] == nil { next[to] = value }
        }
        for side in ["ring", "wave"] where style == "both" || style == side {
            carry("clickRipples", side + "OnClick")
            carry("clickRipplesAtPointer", side + "AtPointer")
            carry("autoRippleEvery", side + "Every")
            carry("clickRippleSpeed", side + "Speed")
        }
        carry("clickWaveStrength", "waveStrength")
        carry("clickWaveTravels", "waveTravels")
        carry("clickWaveWidth", "waveWidth")
        for name in sharedRippleNames { next.removeValue(forKey: name) }
        return next
    }

    /// Rewrites any older name into the modern one it means, and drops it.
    ///
    /// Applied whenever a setting is changed, so a configuration written before
    /// a rename upgrades itself the first time it is touched rather than
    /// carrying two spellings of the same thing around for ever. A modern name
    /// already present wins — it is the more specific statement of intent.
    static func upgrade(_ params: [String: String]) -> [String: String] {
        var upgraded = upgradeRipples(params)

        // Names this build once understood and no longer does. They are swept
        // out rather than left sitting in the configuration: a stored name
        // nothing recognises comes back as a complaint the moment the settings
        // are next edited, which is how a focal plane retired long ago was
        // still being reported as "not a setting". A link someone else sends
        // is a different matter — that is still reported, because there the
        // name came from outside and saying nothing would be a lie.
        for name in retiredNames { upgraded.removeValue(forKey: name) }

        // `intro=true` is the old spelling of `skipIntro=false`. The value
        // inverts, which no entry in `renamed` can express, so it is by hand.
        if let intro = upgraded.removeValue(forKey: "intro"), upgraded["skipIntro"] == nil {
            upgraded["skipIntro"] = isTrue(intro) ? "false" : "true"
        }

        for (old, new) in renamed {
            guard let value = upgraded.removeValue(forKey: old) else { continue }
            if upgraded[new] == nil { upgraded[new] = value }
        }
        for (old, targets) in sharedTextNames {
            guard let value = upgraded.removeValue(forKey: old) else { continue }
            for target in targets where upgraded[target] == nil {
                upgraded[target] = value
            }
        }
        return upgraded
    }

    /// Settings this build used to have and has since dropped.
    ///
    /// The focal-plane trio was ours, never the original's, and `nearBlur`
    /// replaced it. `intro` is not here because it still means something —
    /// see `upgrade`.
    static let retiredNames: Set<String> = ["dofStrength", "focalDepth", "focalRange"]

    static let renamed: [String: String] = [
        "words": "messages",
        "showWords": "showMessages",
        "wordStyle": "messageStyle",
        "wordSize": "messageSize",
        "wordPlacement": "messagePlacement",
        "wordOrientation": "messageOrientation",
        "wordOrder": "messageOrder",
        "wordReveal": "messageReveal",
        "wordExit": "messageExit",
        "wordCorrupt": "messageCorrupt",
        "wordEvery": "messageEvery",
        "wordHold": "messageHold",
        "wordLegibility": "messageLegibility",
        "wordFade": "messageFade",
        "wordFont": "messageFont",
        "wordBold": "messageBold",
        "wordColor": "messageColor",
    ]

    static var knownParameterNames: [String] { specs.keys.sorted() }

    // MARK: - Sharing

    /// Parameters this build adds that the web original knows nothing about.
    /// They are dropped when building a shareable link rather than sent along
    /// to be silently ignored.
    static let localOnlyParameterNames: Set<String> = [
        "skipBlankGlyphs", "nearBlur", "nearBlurFrom", "nearBlurCurve",
        "volumetricTextDepth", "volumetricTextDepthSpread",
        "background", "backgroundDim", "backgroundBlur",
        "paletteFromBackground", "paletteSaturation",
        "fontFamily", "fontFile", "glyphs", "glyphBold", "glyphLetterSize",
        "effectImage",
        "ripplesOn", "wavesOn",
        "ringOnClick", "ringAtPointer", "ringEvery", "ringShape", "ringSpeed", "ringWidth",
        "waveOnClick", "waveAtPointer", "waveEvery", "waveSpeed", "waveStrength",
        "waveTravels", "waveWidth",
        "dive", "diveAuto", "diveAutoMin", "diveAutoMax", "diveSpeed", "diveColumns",
        "diveSlow", "diveFlash", "diveHold", "diveFloor",
        "diveOpen", "diveParallax", "diveCentring", "diveSnap", "diveSettle", "diveGlow",
        "diveSheetParallax", "diveFreeze", "diveFreezeSize", "diveFront", "diveFrontFadeStart",
        "diveFrontFadeLength", "diveFrontLinger", "diveInnerAt", "diveColourFrom", "diveColourTo",
        "diveGlowFade", "diveAutoSlow", "diveAutoSlowFrom", "diveAutoSlowTo", "diveWheelSmooth",
        "diveWheelGlide", "diveGlyphMask", "diveSheetsStop", "spacePauses", "leanShader", "sheetResolution", "sheetResolutionMiddle",
        "sheetResolutionBack", "diveWorldResolution", "diveWorldSheetResolution", "diveSheetRain1", "diveSheetRain2", "diveSheetOpenAt", "diveSheetColumns",
        "madeOfRain", "madeColumns", "madeOwn", "madeSpeed", "madeBright",
        "layer0Rain", "layer0Columns", "layer0Own", "crtRasterDive", "crtScanlineDiveStrength",
        "introWritesMessage",
        "fpsCounter", "fpsCorner", "fpsInset", "fpsSize",
        "clock", "clockStyle", "clock24", "clockSeconds", "clockDate", "clockSize",
        "clockPosition", "clockOrientation", "clockDateSize", "clockDateGap",
        "clockEvery", "clockHold",
        "messages", "showMessages", "messageStyle", "messageSize", "messagePlacement",
        "messageWriteDelay",
        "messageOrientation", "messageOrder", "messageReveal", "messageExit", "messageCorrupt",
        "messageEvery", "messageHold",
        "clockLegibility", "clockFade", "clockFont", "clockBold", "clockColor",
        "messageLegibility", "messageFade", "messageFont", "messageBold", "messageColor",
        "textLegibility", "textFade", "textFont", "textBold", "textColor",
        "clockLetterSize", "messageLetterSize", "textLetterSize",
        "layers", "layer1", "layer2", "frontLayer",
        "layer1Scale", "layer1Brightness", "layer1FallSpeed", "layer1Drops",
        "layer1CycleSpeed", "layer1Blur",
        "layer2Scale", "layer2Brightness", "layer2FallSpeed", "layer2Drops",
        "layer2CycleSpeed", "layer2Blur",
        "frontScale", "frontBrightness", "frontFallSpeed", "frontDrops",
        "frontCycleSpeed", "frontBlur",
        // deep-matrix's, which rezmason.github.io does not know
        "mainTint", "mainTintHue", "layer0Tint", "layer0TintHue",
        "layer1Tint", "layer1TintHue", "layer2Tint", "layer2TintHue",
        "glyphOpacity", "layer0Opacity",
        "crt", "crtStrength", "crtCurvature", "crtFillScreen", "crtCorner",
        "crtVignette", "crtBezel",
        "crtScanlineSpacing", "crtScanlineStrength", "crtBeamBloom",
        "crtMask", "crtMaskPitch", "crtMaskStrength", "crtBrightness",
        "crtAfterglow", "crtAfterglowColor", "crtAfterglowHSL",
        "crtFlicker", "crtRoll", "crtRollSpeed",
        "crtNoise", "crtNoiseSize", "crtJitter", "crtRGBShift", "crtAmbient",
        "crtJitterHeight", "crtVertical", "crtLens", "filmGrain", "filmGrainSize",
        "crtTube", "crtRaster", "crtPhosphor", "crtFaults",
        "crtFadeIn", "crtFadeInAt", "crtFadeOut", "crtFadeOutAt",
    ]

    static let webBaseURL = "https://rezmason.github.io/matrix/"

    /// Turns the current settings into a link that opens the same look in a
    /// browser — the exact inverse of the paste box.
    ///
    /// Two kinds of parameter are left out: the ones only this build
    /// understands, and `url`, whose value here is a path on this Mac and so
    /// means nothing to anyone else.
    static func webLink(from params: [String: String]) -> String {
        let shareable = params.filter { name, value in
            guard specs[name] != nil else { return false }
            guard !localOnlyParameterNames.contains(name) else { return false }
            if name == "url" { return false }
            // A generated glyph set exists only on this Mac. Sending
            // `font=custom` would land on a name the original does not know
            // and quietly give the recipient the default atlas instead.
            if name == "font", value == Fonts.customName { return false }
            return true
        }
        guard !shareable.isEmpty else { return webBaseURL }

        var components = URLComponents(string: webBaseURL)
        components?.queryItems = shareable
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return components?.url?.absoluteString ?? webBaseURL
    }

    /// What `webLink` had to leave behind, so the user can be told rather than
    /// quietly handed a link that does less than their settings do.
    static func omittedFromWebLink(_ params: [String: String]) -> [String] {
        params.filter { name, value in
            localOnlyParameterNames.contains(name) || name == "url"
                || (name == "font" && value == Fonts.customName)
        }.keys.sorted()
    }

    // MARK: - Building

    struct BuildResult {
        var config: MatrixConfig
        /// Parameter names that are not recognised at all.
        var unknown: [String] = []
        /// Recognised names whose value could not be parsed, and so were
        /// ignored — the original silently drops these.
        var unparsed: [String] = []
        /// The version actually used, after alias resolution and fallback.
        var resolvedVersion: String = "classic"
    }

    static func build(_ params: [String: String]) -> BuildResult {
        var result = BuildResult(config: MatrixConfig())
        // Older ripple settings, under the names they have now.
        let params = upgradeRipples(params)

        // 1. Sort the incoming parameters.
        var appliers: [(inout MatrixConfig) -> Void] = []
        var setKeys = Set<String>()

        // Older spellings first, so a modern name always has the last word.
        //
        // This was a real bug, and a quiet one. The sort used to be by name
        // alone, which put messageCorrupt before wordCorrupt and
        // messageLegibility before textLegibility — so a setting saved under
        // its old name overwrote the new one every time, and the slider for it
        // snapped back to the old value on every drag. It looked like a frozen
        // control, not like a link disagreeing with itself.
        let byPrecedence = { (a: (key: String, value: String), b: (key: String, value: String)) -> Bool in
            let oldA = ConfigParams.legacyNames.contains(a.key)
            let oldB = ConfigParams.legacyNames.contains(b.key)
            return oldA == oldB ? a.key < b.key : oldA
        }
        for (name, raw) in params.sorted(by: byPrecedence) {
            guard let spec = specs[name] else {
                result.unknown.append(name)
                continue
            }
            guard let apply = spec.apply(raw) else {
                result.unparsed.append(name)
                continue
            }
            appliers.append(apply)
            setKeys.insert(spec.key)
        }

        var c = MatrixConfig()

        // 2. Version preset over defaults.
        let (versionName, applyVersion) = Versions.preset(named: params["version"])
        applyVersion(&c)
        result.resolvedVersion = versionName
        let versionFont = c.font

        // 3. Resolve the glyph set: parameter, then version, then default —
        //    skipping any name that isn't a real font.
        if params["font"] == Fonts.customName {
            // A generated glyph set. The atlas does not exist yet, so the
            // fields below keep the default atlas's values until the renderer
            // has built one — anything reading the config in between still
            // gets a coherent answer rather than zeroes.
            c.font = Fonts.customName
        } else {
            let fontName = [params["font"], versionFont, "matrixcode"]
                .compactMap { $0 }
                .first { Fonts.all[$0] != nil } ?? "matrixcode"
            let font = Fonts.all[fontName]!
            c.font = fontName
            c.glyphMSDF = font.glyphMSDF
            c.glintMSDF = font.glintMSDF
            c.glyphSequenceLength = font.glyphSequenceLength
            c.glyphTextureGridColumns = font.glyphTextureGridSize.0
            c.glyphTextureGridRows = font.glyphTextureGridSize.1
        }

        // 4. Parameters last, so they beat both defaults and the version.
        for apply in appliers { apply(&c) }

        // 4b. Faux 3D and the volumetric mode are alternatives, not a stack:
        //     one is flat sheets at different distances, the other a corridor
        //     of glyphs coming at you, and running both would be expensive and
        //     incoherent. Asking for layers switches volumetric off.
        if c.hasExtraLayers { c.volumetric = false }

        // 4b-ii. A glint can only be isolated where something says which part
        //     of a glyph glints, and only one glyph set carries that: the
        //     resurrections atlas ships a second, `resurrections_glint_msdf`.
        //     Isolating it is a property of the *version* — trinity, morpheus
        //     and bugs all ask for it — so any of those three set against any
        //     other glyph set asks for a glint atlas that does not exist. The
        //     original has the same two tables and the same absence of a
        //     guard; there it is a runtime error, here the missing texture
        //     resolved to a 1×1 placeholder that reads as full coverage
        //     everywhere, and the screen filled with blown-out streaks.
        //
        //     Switching it off is the honest degradation. The alternative —
        //     glinting off the glyph atlas, so the whole glyph glints — was
        //     tried and washed the picture out at these versions' glint
        //     intensities of two and three. Without the atlas there is simply
        //     no answer to which part of a glyph is the shiny part, and a
        //     version's palette and rain are worth more than a guess at it.
        if c.isolateGlint, c.glintMSDF == nil { c.isolateGlint = false }

        // 4c. Volumetric mode can only carry one kind of written text, and the
        //     geometry decides which. A column's distance and its vertical
        //     offset are both functions of the column alone — see the two
        //     `rand(vec2(aPosition.x, …))` lines in `rainVertex` — so anything
        //     spanning columns is scattered across depths and offsets. A
        //     horizontal phrase comes out with its letters at different
        //     distances, which reads as doubled and missing characters, and a
        //     shape's outline runs off to infinity instead of converging.
        //
        //     A phrase down one column shares one depth and one offset, and
        //     holds together. So volumetric folds text to vertical letters
        //     rather than drawing something nobody could read.
        //
        //     Folded here rather than at each use so a pasted link behaves like
        //     the panel, and the panel — which shows the effective config —
        //     says what will actually happen. The stored settings are untouched,
        //     so turning volumetric off gives them back.
        if c.volumetric {
            c.clockStyle = "glyphs"
            c.messageStyle = "glyphs"
            c.clockOrientation = "vertical"
            c.messageOrientation = "vertical"
        }

        // 5. Choosing an effect resets the colours it would otherwise
        //    inherit from the version, unless they were given explicitly.
        if setKeys.contains("effect") {
            if !setKeys.contains("cursorColor") { c.cursorColor = .hsl(0, 0, 1) }
            if !setKeys.contains("cursorIntensity") { c.cursorIntensity = 2 }
            if !setKeys.contains("glintColor") { c.glintColor = .hsl(0, 0, 1) }
            if !setKeys.contains("glyphIntensity") { c.glyphIntensity = 1 }
        }

        // 6. Surface textures named by the version.
        c.baseTextureName = c.baseTexture.flatMap { Fonts.textures[$0] }
        c.glintTextureName = c.glintTexture.flatMap { Fonts.textures[$0] }

        // 7. Zero bloom size means no bloom at all.
        if c.bloomSize <= 0 { c.bloomStrength = 0 }

        result.config = c
        return result
    }

    // MARK: - Link fu
    //
    // Accepts a full Rezmason URL, a bare query string, or the fragment after
    // "?" — so a config can be moved from the browser by copy and paste.

    static func parameters(from input: String) -> [String: String] {
        var query = input.trimmingCharacters(in: .whitespacesAndNewlines)

        if let questionMark = query.firstIndex(of: "?") {
            query = String(query[query.index(after: questionMark)...])
        }
        if let hash = query.firstIndex(of: "#") {
            query = String(query[..<hash])
        }

        var out: [String: String] = [:]
        for pair in query.split(separator: "&") {
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<equals])
            let value = String(pair[pair.index(after: equals)...])
                .replacingOccurrences(of: "+", with: " ")
            guard !name.isEmpty else { continue }
            out[name] = value.removingPercentEncoding ?? value
        }
        return out
    }

    static func build(link: String) -> BuildResult {
        build(parameters(from: link))
    }
}
