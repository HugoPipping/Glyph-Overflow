import Foundation
import JavaScriptCore

// Parity test for the config port.
//
// Runs Rezmason's original js/config.js inside JavaScriptCore and compares its
// output, field by field, against our Swift MatrixConfig for a spread of
// parameter sets. Anywhere the two disagree, the Swift is wrong.
//
//   make test-config

// MARK: - JavaScript side

final class ReferenceConfig {
    private let context = JSContext()!

    init?(configJSPath: String) {
        guard var source = try? String(contentsOfFile: configJSPath, encoding: .utf8) else {
            print("could not read \(configJSPath)")
            return nil
        }

        // config.js is an ES module. JavaScriptCore has no module loader, so
        // turn the default export into a plain global.
        source = source.replacingOccurrences(of: "export default", with: "var buildConfig =")

        // Same HSL->RGB conversion as js/colorToRGB.js, plus a dump function
        // that flattens the result into something comparable.
        let harness = """
        function __toRGB(c) {
            if (c == null) return null;
            if (c.space === "rgb") return c.values;
            var hue = c.values[0], saturation = c.values[1], lightness = c.values[2];
            var a = saturation * Math.min(lightness, 1 - lightness);
            var f = function (n) {
                var k = (n + hue * 12) % 12;
                return lightness - a * Math.max(-1, Math.min(Math.min(k - 3, 9 - k), 1));
            };
            return [f(0), f(8), f(4)];
        }
        function __dump(paramsJSON) {
            var cfg = buildConfig(JSON.parse(paramsJSON));
            return JSON.stringify({
                font: cfg.font,
                effect: cfg.effect,
                numColumns: cfg.numColumns,
                density: cfg.density,
                resolution: cfg.resolution,
                animationSpeed: cfg.animationSpeed,
                forwardSpeed: cfg.forwardSpeed,
                fallSpeed: cfg.fallSpeed,
                cycleSpeed: cfg.cycleSpeed,
                cycleFrameSkip: cfg.cycleFrameSkip,
                raindropLength: cfg.raindropLength,
                slant: cfg.slant,
                bloomSize: cfg.bloomSize,
                bloomStrength: cfg.bloomStrength,
                highPassThreshold: cfg.highPassThreshold,
                baseBrightness: cfg.baseBrightness,
                baseContrast: cfg.baseContrast,
                glintBrightness: cfg.glintBrightness,
                glintContrast: cfg.glintContrast,
                brightnessOverride: cfg.brightnessOverride,
                brightnessThreshold: cfg.brightnessThreshold,
                brightnessDecay: cfg.brightnessDecay,
                ditherMagnitude: cfg.ditherMagnitude,
                glyphEdgeCrop: cfg.glyphEdgeCrop,
                glyphHeightToWidth: cfg.glyphHeightToWidth,
                glyphVerticalSpacing: cfg.glyphVerticalSpacing,
                glyphRotation: cfg.glyphRotation,
                cursorIntensity: cfg.cursorIntensity,
                glintIntensity: cfg.glintIntensity,
                fps: cfg.fps,
                rippleThickness: cfg.rippleThickness,
                rippleScale: cfg.rippleScale,
                rippleSpeed: cfg.rippleSpeed,
                volumetric: !!cfg.volumetric,
                isPolar: !!cfg.isPolar,
                isolateCursor: !!cfg.isolateCursor,
                isolateGlint: !!cfg.isolateGlint,
                glyphFlip: !!cfg.glyphFlip,
                hasThunder: !!cfg.hasThunder,
                skipIntro: !!cfg.skipIntro,
                useCamera: !!cfg.useCamera,
                isometric: !!cfg.isometric,
                rippleTypeName: cfg.rippleTypeName == null ? null : cfg.rippleTypeName,
                glyphSequenceLength: cfg.glyphSequenceLength,
                glyphTextureGridSize: cfg.glyphTextureGridSize,
                hasBaseTexture: !!cfg.hasBaseTexture,
                hasGlintTexture: !!cfg.hasGlintTexture,
                backgroundColor: __toRGB(cfg.backgroundColor),
                cursorColor: __toRGB(cfg.cursorColor),
                glintColor: __toRGB(cfg.glintColor),
                palette: cfg.palette.map(function (p) {
                    return { color: __toRGB(p.color), at: p.at };
                }),
                stripeColors: (cfg.stripeColors || []).map(__toRGB)
            });
        }
        """

        context.exceptionHandler = { _, exception in
            print("JS exception: \(exception?.toString() ?? "unknown")")
        }
        context.evaluateScript(source)
        context.evaluateScript(harness)

        if context.objectForKeyedSubscript("__dump")?.isUndefined ?? true {
            print("harness failed to load")
            return nil
        }
    }

    func dump(params: [String: String]) -> [String: Any]? {
        guard let paramsData = try? JSONSerialization.data(withJSONObject: params),
              let paramsJSON = String(data: paramsData, encoding: .utf8) else { return nil }

        guard let fn = context.objectForKeyedSubscript("__dump"),
              let result = fn.call(withArguments: [paramsJSON]),
              let json = result.toString(),
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        return object
    }
}

// MARK: - Swift side

func dumpSwift(_ c: MatrixConfig) -> [String: Any] {
    func rgb(_ color: MatrixColor) -> [Double] { [color.r, color.g, color.b] }
    return [
        "font": c.font,
        "effect": c.effect,
        "numColumns": Double(c.numColumns),
        "density": c.density,
        "resolution": c.resolution,
        "animationSpeed": c.animationSpeed,
        "forwardSpeed": c.forwardSpeed,
        "fallSpeed": c.fallSpeed,
        "cycleSpeed": c.cycleSpeed,
        "cycleFrameSkip": Double(c.cycleFrameSkip),
        "raindropLength": c.raindropLength,
        "slant": c.slant,
        "bloomSize": c.bloomSize,
        "bloomStrength": c.bloomStrength,
        "highPassThreshold": c.highPassThreshold,
        "baseBrightness": c.baseBrightness,
        "baseContrast": c.baseContrast,
        "glintBrightness": c.glintBrightness,
        "glintContrast": c.glintContrast,
        "brightnessOverride": c.brightnessOverride,
        "brightnessThreshold": c.brightnessThreshold,
        "brightnessDecay": c.brightnessDecay,
        "ditherMagnitude": c.ditherMagnitude,
        "glyphEdgeCrop": c.glyphEdgeCrop,
        "glyphHeightToWidth": c.glyphHeightToWidth,
        "glyphVerticalSpacing": c.glyphVerticalSpacing,
        "glyphRotation": c.glyphRotation,
        "cursorIntensity": c.cursorIntensity,
        "glintIntensity": c.glintIntensity,
        "fps": c.fps,
        "rippleThickness": c.rippleThickness,
        "rippleScale": c.rippleScale,
        "rippleSpeed": c.rippleSpeed,
        "volumetric": c.volumetric,
        "isPolar": c.isPolar,
        "isolateCursor": c.isolateCursor,
        "isolateGlint": c.isolateGlint,
        "glyphFlip": c.glyphFlip,
        "hasThunder": c.hasThunder,
        "skipIntro": c.skipIntro,
        "useCamera": c.useCamera,
        "isometric": c.isometric,
        // NSNull, not `as Any` — a nil Optional boxed in Any is not nil.
        "rippleTypeName": c.rippleTypeName ?? NSNull(),
        "glyphSequenceLength": Double(c.glyphSequenceLength),
        "glyphTextureGridSize": [Double(c.glyphTextureGridColumns), Double(c.glyphTextureGridRows)],
        "hasBaseTexture": c.hasBaseTexture,
        "hasGlintTexture": c.hasGlintTexture,
        "backgroundColor": rgb(c.backgroundColor),
        "cursorColor": rgb(c.cursorColor),
        "glintColor": rgb(c.glintColor),
        "palette": c.palette.map { ["color": rgb($0.color), "at": $0.at] as [String: Any] },
        "stripeColors": c.stripeColors.map { rgb($0) },
    ]
}

// MARK: - Comparison

let tolerance = 1e-9

func numeric(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber, !(v is Bool) { return n.doubleValue }
    return nil
}

func describe(_ v: Any?) -> String {
    guard let v, !(v is NSNull) else { return "nil" }
    if let d = numeric(v) { return String(format: "%.6g", d) }
    return "\(v)"
}

func compare(_ path: String, _ js: Any?, _ swift: Any?, into diffs: inout [String]) {
    let jsNil = js == nil || js is NSNull
    let swiftNil = swift == nil || swift is NSNull
    if jsNil && swiftNil { return }
    if jsNil != swiftNil {
        diffs.append("\(path): js=\(describe(js)) swift=\(describe(swift))")
        return
    }

    // Bool before numeric — NSNumber bridges both ways.
    if let a = js as? Bool, let b = swift as? Bool,
       (js is Bool || (js as? NSNumber)?.objCType.pointee == 99) {
        if a != b { diffs.append("\(path): js=\(a) swift=\(b)") }
        return
    }
    if let a = numeric(js), let b = numeric(swift) {
        if abs(a - b) > tolerance { diffs.append("\(path): js=\(describe(a)) swift=\(describe(b))") }
        return
    }
    if let a = js as? String, let b = swift as? String {
        if a != b { diffs.append("\(path): js=\"\(a)\" swift=\"\(b)\"") }
        return
    }
    if let a = js as? [Any], let b = swift as? [Any] {
        if a.count != b.count {
            diffs.append("\(path): length js=\(a.count) swift=\(b.count)")
            return
        }
        for i in 0..<a.count { compare("\(path)[\(i)]", a[i], b[i], into: &diffs) }
        return
    }
    if let a = js as? [String: Any], let b = swift as? [String: Any] {
        for key in Set(a.keys).union(b.keys) {
            compare("\(path).\(key)", a[key], b[key], into: &diffs)
        }
        return
    }
    if let a = js as? Bool, let b = swift as? Bool {
        if a != b { diffs.append("\(path): js=\(a) swift=\(b)") }
        return
    }
    diffs.append("\(path): type mismatch js=\(type(of: js)) swift=\(type(of: swift))")
}

// MARK: - Cases

let cases: [(String, String)] = [
    ("defaults", ""),
    ("hugo's reference URL",
     "?version=updated&width=400&fallSpeed=0.1&cycleSpeed=0.01&forwardSpeed=0.003"
     + "&raindropLength=2&volumetric=true&density=3&skipIntro=true&bloomStrength=1"),
    ("version=classic", "version=classic"),
    ("version=megacity", "version=megacity"),
    ("version=neomatrixology", "version=neomatrixology"),
    ("version=operator", "version=operator"),
    ("version=nightmare", "version=nightmare"),
    ("version=paradise", "version=paradise"),
    ("version=resurrections", "version=resurrections"),
    ("version=trinity", "version=trinity"),
    ("version=morpheus", "version=morpheus"),
    ("version=bugs", "version=bugs"),
    ("version=palimpsest", "version=palimpsest"),
    ("version=twilight", "version=twilight"),
    ("version=holoplay", "version=holoplay"),
    ("version=3d", "version=3d"),
    ("alias version=throwback", "version=throwback"),
    ("alias version=1999", "version=1999"),
    ("alias version=2003", "version=2003"),
    ("alias version=2021", "version=2021"),
    ("unknown version falls back", "version=notathing"),
    ("font override", "font=gothic"),
    ("invalid font falls back to version", "version=nightmare&font=notafont"),
    ("font over version", "version=nightmare&font=coptic"),
    ("slant degrees to radians", "slant=45"),
    ("alias angle", "angle=30"),
    ("alias width", "width=123"),
    ("alias dropLength", "dropLength=1.75"),
    ("clamp fps high", "fps=120"),
    ("clamp bloomStrength high", "bloomStrength=5"),
    ("clamp density low", "density=-4"),
    ("bloomSize zero kills bloom", "bloomSize=0&bloomStrength=1"),
    ("effect resets colours", "effect=stripes"),
    ("effect with explicit cursor", "effect=stripes&cursorRGB=1,0,0"),
    ("stripe colours", "effect=stripes&stripeColors=1,0,0,1,1,0,0,1,0"),
    ("alias colors", "effect=stripes&colors=1,0,0,0,0,1"),
    ("palette rgb", "palette=0.1,0,0.2,0,0.2,0.5,0,0.5,1,0.7,0,1"),
    ("palette hsl", "paletteHSL=0.3,0.9,0.1,0,0.3,0.9,0.8,1"),
    ("background hsl", "backgroundHSL=0.5,1,0.25"),
    ("cursor hsl over version", "version=operator&cursorHSL=0.9,1,0.5"),
    ("glyph flags", "glyphFlip=true&glyphRotation=180"),
    ("volumetric with density", "volumetric=true&density=3"),
    ("partial palette group dropped", "palette=1,0,0,0,1,1"),
    ("garbage numeric ignored", "fallSpeed=abc"),
    ("js parseFloat leniency", "fallSpeed=0.42xyz"),
    ("truthy substring", "volumetric=itstrue"),
    ("camera flag", "camera=true"),
    ("resurrections family glint", "version=trinity&cycleSpeed=0.5"),
]

// MARK: - Intentional deviations
//
// Places where we knowingly differ from the original, with the reason.
// Anything not listed here is a bug in the port.

let intentionalDeviations: [String: (field: String, why: String)] = [
    "invalid font falls back to version": (
        field: "font",
        why: "the original leaves config.font set to the invalid name while "
           + "rendering the fallback atlas; we store the atlas actually in use, "
           + "so the settings panel can show a truthful value"
    ),
]

// MARK: - Run

let referencePath = FileManager.default.currentDirectoryPath + "/reference/js/config.js"

// The reference is a checkout of Rezmason's repo beside this one, and it is
// gitignored — so in a fresh clone it simply is not there. That is not a
// failure, it is a test that cannot be run, and `make test` should not go red
// over a missing optional dependency. Missing checkout skips; a checkout that
// is present and unreadable still fails, because then something is wrong.
guard FileManager.default.fileExists(atPath: referencePath) else {
    print("SKIPPED: no reference checkout at ./reference — "
          + "git clone https://github.com/Rezmason/matrix reference")
    exit(0)
}
guard let reference = ReferenceConfig(configJSPath: referencePath) else {
    print("FAILED: could not load reference config.js")
    exit(1)
}

var failures = 0
var checked = 0
var deviations = 0

for (label, link) in cases {
    let params = ConfigParams.parameters(from: link)
    guard let jsDump = reference.dump(params: params) else {
        print("✗ \(label): reference config threw")
        failures += 1
        continue
    }
    let swiftDump = dumpSwift(ConfigParams.build(params).config)

    var diffs: [String] = []
    for key in Set(jsDump.keys).union(swiftDump.keys) {
        compare(key, jsDump[key], swiftDump[key], into: &diffs)
    }
    checked += 1

    // Split off differences we have deliberately chosen.
    var declared: [String] = []
    if let deviation = intentionalDeviations[label] {
        let matching = diffs.filter { $0.hasPrefix(deviation.field + ":") }
        if !matching.isEmpty {
            declared = matching
            diffs.removeAll { matching.contains($0) }
        }
    }

    if diffs.isEmpty && declared.isEmpty {
        print("✓ \(label)")
    } else if diffs.isEmpty {
        deviations += 1
        print("≈ \(label)  — deviates on purpose")
        for d in declared { print("      \(d)") }
        if let why = intentionalDeviations[label]?.why { print("      reason: \(why)") }
    } else {
        failures += 1
        print("✗ \(label)  [\(link.isEmpty ? "(no params)" : link)]")
        for d in diffs.sorted() { print("      \(d)") }
    }
}

// MARK: - Every parameter, given something it should never be given
//
// A link arrives from wherever links arrive from — a friend, a browser's
// address bar, a typo, a preset saved by an older version. The rule is that
// nothing in one can leave the config in a state the renderer cannot survive:
// a bad value falls back or is clamped, and the rain keeps falling.
//
// It did not hold. `numColumns=0` asked Metal for a texture of height zero and
// `numColumns=-1` for one of height 18,446,744,073,709,551,615 — both assertion
// failures inside Metal, which does not throw. It aborts. One number in a
// pasted link killed the process outright. Softer but everywhere: any setting
// without a stated range accepted `1e309` and stored **infinity**, which then
// multiplied into every frame after it.
//
// Driven by reflection over the whole config rather than by a list of fields,
// so a setting added next year is covered the day it is added and nobody has
// to remember this file exists.

print("")
print("— nothing in a link may leave the config unusable —")

let hostile = [
    "", " ", "abc", "NaN", "nan", "inf", "-inf", "Infinity", "-Infinity",
    "1e309", "-1e309", "1e-400", "0/0", "1,5", "1.2.3", "  7  ",
    "true", "TRUE", "yes", "-1", "-0", "-999999", "999999999", "0x10",
    "١٢٣", "1_000", "null", "undefined", "<script>", "%%", "٣.٥",
    String(repeating: "9", count: 400), String(repeating: "a", count: 4096),
]

/// Every Double and Int in a config, with the name it is stored under.
func numbers(in config: MatrixConfig) -> [(String, Double)] {
    Mirror(reflecting: config).children.compactMap { child in
        guard let name = child.label else { return nil }
        if let d = child.value as? Double { return (name, d) }
        if let i = child.value as? Int { return (name, Double(i)) }
        return nil
    }
}

let backstop = ConfigParams.numberBackstop
var wildValues: [String] = []
for name in ConfigParams.knownParameterNames {
    for value in hostile {
        let encoded = value.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics) ?? value
        let config = ConfigParams.build(link: "\(name)=\(encoded)").config
        for (field, number) in numbers(in: config) where
            !number.isFinite || abs(number) > backstop {
            wildValues.append("\(name)=\(value) left \(field) at \(number)")
        }
    }
}

var robustness = 1
if wildValues.isEmpty {
    print("✓ \(ConfigParams.knownParameterNames.count) parameters × \(hostile.count) "
          + "hostile values leave every number finite and in bounds")
} else {
    failures += 1
    print("✗ \(wildValues.count) parameters accept a value the renderer cannot use")
    for line in wildValues.prefix(12) { print("      \(line)") }
    if wildValues.count > 12 { print("      … and \(wildValues.count - 12) more") }
}

// The grid separately and by name, because it is the one that aborts rather
// than merely looking wrong, and because its ceiling is lower than the
// backstop the others share.
robustness += 1
var badGrids: [String] = []
for value in hostile + ["0", "1", "99999999999999999999"] {
    let columns = ConfigParams.build(link: "numColumns=\(value)").config.numColumns
    if columns < 1 || columns > MatrixConfig.gridLimit {
        badGrids.append("numColumns=\(value) → \(columns)")
    }
}
if badGrids.isEmpty {
    print("✓ and the grid always lands between 1 and \(MatrixConfig.gridLimit)")
} else {
    failures += 1
    print("✗ the grid escapes its bounds")
    for line in badGrids.prefix(8) { print("      \(line)") }
}

// MARK: - deep-matrix's settings
//
// The settings ported from Hugo's web fork (HugoPipping/Rezmason-Matrix,
// branch deep-matrix) are spelled as they are there, so a link from it gives
// the same look. Their parity is against *its* config.js, not Rezmason's,
// which has never heard of them. Read from ./reference-deep-matrix, or the
// path in DEEP_MATRIX_REFERENCE, or a clone beside this one; skipped without.

print("")
print("— deep-matrix's own settings, against its config.js —")

/// The settings compared, and where each lives in the Swift config.
let deepMatrixFields: [(String, (MatrixConfig) -> Double?)] = [
    ("mainTint", { $0.mainTint }), ("mainTintHue", { $0.mainTintHue }),
    ("layer0Tint", { $0.layer0Tint }), ("layer0TintHue", { $0.layer0TintHue }),
    ("layer1Tint", { $0.layer1Tint }), ("layer1TintHue", { $0.layer1TintHue }),
    ("layer2Tint", { $0.layer2Tint }), ("layer2TintHue", { $0.layer2TintHue }),
    ("glyphOpacity", { $0.glyphOpacity }), ("layer0Opacity", { $0.layer0Opacity }),
    // The sheets' defaults, which are deep-matrix's now (30 Oct)
    ("layer1Scale", { $0.layer1Scale }), ("layer1Brightness", { $0.layer1Brightness }),
    ("layer1FallSpeed", { $0.layer1FallSpeed }), ("layer1Drops", { $0.layer1Drops }),
    ("layer1CycleSpeed", { $0.layer1CycleSpeed }),
    ("layer2Scale", { $0.layer2Scale }), ("layer2Brightness", { $0.layer2Brightness }),
    ("layer2FallSpeed", { $0.layer2FallSpeed }), ("layer2Drops", { $0.layer2Drops }),
    ("layer2CycleSpeed", { $0.layer2CycleSpeed }),
    // The old screen's additions, and film grain
    ("crtJitterHeight", { $0.crtJitterHeight }), ("crtVertical", { $0.crtVertical ? 1 : 0 }),
    ("crtLens", { $0.crtLens }),
    ("filmGrain", { $0.filmGrain }), ("filmGrainSize", { $0.filmGrainSize }),
    // Rings and waves, each on its own terms (a790004); the shape as a number,
    // 0 for the version's own
    ("ripplesOn", { $0.ripplesOn ? 1 : 0 }), ("wavesOn", { $0.wavesOn ? 1 : 0 }),
    ("ringOnClick", { $0.ringOnClick ? 1 : 0 }), ("ringAtPointer", { $0.ringAtPointer ? 1 : 0 }),
    ("ringEvery", { $0.ringEvery }),
    ("ringShape", { ["circle": 1.0, "box": 2.0][$0.ringShape ?? ""] ?? 0 }),
    ("ringSpeed", { $0.ringSpeed }), ("ringWidth", { $0.ringWidth }),
    ("waveOnClick", { $0.waveOnClick ? 1 : 0 }), ("waveAtPointer", { $0.waveAtPointer ? 1 : 0 }),
    ("waveEvery", { $0.waveEvery }), ("waveSpeed", { $0.waveSpeed }),
    ("waveStrength", { $0.waveStrength }), ("waveTravels", { $0.waveTravels ? 1 : 0 }),
    ("waveWidth", { $0.waveWidth }),
    // The dive (Phase 3)
    ("dive", { $0.dive ? 1 : 0 }), ("diveAuto", { $0.diveAuto ? 1 : 0 }),
    ("diveAutoMin", { $0.diveAutoMin }), ("diveAutoMax", { $0.diveAutoMax }),
    ("diveSpeed", { $0.diveSpeed }), ("diveColumns", { $0.diveColumns }),
    ("diveSlow", { $0.diveSlow }), ("diveFlash", { $0.diveFlash }),
    ("diveHold", { $0.diveHold }), ("diveFloor", { $0.diveFloor }),
    // The rest of the dive (Phase 3b)
    ("diveOpen", { $0.diveOpen }), ("diveParallax", { $0.diveParallax }),
    ("diveCentring", { $0.diveCentring }), ("diveSnap", { $0.diveSnap }),
    ("diveSettle", { $0.diveSettle }), ("diveGlow", { $0.diveGlow }),
    ("diveSheetParallax", { $0.diveSheetParallax }),
    ("diveFreeze", { $0.diveFreeze ? 1 : 0 }), ("diveFreezeSize", { $0.diveFreezeSize }),
    ("diveFront", { $0.diveFront ? 1 : 0 }),
    ("diveFrontFadeStart", { $0.diveFrontFadeStart }),
    ("diveFrontFadeLength", { $0.diveFrontFadeLength }),
    ("diveFrontLinger", { $0.diveFrontLinger }), ("diveInnerAt", { $0.diveInnerAt }),
    ("diveColourFrom", { $0.diveColourFrom }), ("diveColourTo", { $0.diveColourTo }),
    ("diveGlowFade", { $0.diveGlowFade }), ("diveAutoSlow", { $0.diveAutoSlow }),
    ("diveAutoSlowFrom", { $0.diveAutoSlowFrom }), ("diveAutoSlowTo", { $0.diveAutoSlowTo }),
    ("diveWheelSmooth", { $0.diveWheelSmooth ? 1 : 0 }),
    ("diveWheelGlide", { $0.diveWheelGlide }),
    ("spacePauses", { $0.spacePauses ? 1 : 0 }), ("leanShader", { $0.leanShader ? 1 : 0 }),
    ("diveGlyphMask", { $0.diveGlyphMask ? 1 : 0 }), ("diveSheetsStop", { $0.diveSheetsStop }),
    ("sheetResolution", { $0.sheetResolution }),
    ("sheetResolutionMiddle", { $0.sheetResolutionMiddle }),
    ("sheetResolutionBack", { $0.sheetResolutionBack }),
    ("diveWorldResolution", { $0.diveWorldResolution }),
    ("diveWorldSheetResolution", { $0.diveWorldSheetResolution }),
    ("diveSheetRain1", { $0.diveSheetRain1 ? 1 : 0 }),
    ("diveSheetRain2", { $0.diveSheetRain2 ? 1 : 0 }),
    ("diveSheetOpenAt", { $0.diveSheetOpenAt }), ("diveSheetColumns", { $0.diveSheetColumns }),
    ("madeOfRain", { $0.madeOfRain ? 1 : 0 }), ("madeColumns", { $0.madeColumns }),
    ("madeOwn", { $0.madeOwn }), ("madeSpeed", { $0.madeSpeed }),
    ("madeBright", { $0.madeBright }),
    ("layer0Rain", { $0.layer0Rain ? 1 : 0 }), ("layer0Columns", { $0.layer0Columns }),
    ("layer0Own", { $0.layer0Own }),
    ("crtRasterDive", { $0.crtRasterDive ? 1 : 0 }),
    ("crtScanlineDiveStrength", { $0.crtScanlineDiveStrength }),
]

let deepMatrixCases: [(String, String)] = [
    ("defaults", ""),
    ("main rain coloured", "mainTint=0.8&mainTintHue=30"),
    ("every sheet coloured", "layer0=true&layer1=true&layer2=true&layer0Tint=0.5"
        + "&layer0TintHue=300&layer1Tint=1&layer1TintHue=240&layer2Tint=0.25&layer2TintHue=0"),
    ("garbage ignored", "mainTint=abc&mainTintHue=xyz"),
    ("sheets that add their light", "layer1=true&glyphOpacity=0&layer0Opacity=0.25"),
    ("sheets of their own size", "layer1=true&layer2=true&layer1Scale=2&layer2Scale=9"
        + "&layer1Brightness=0.3&layer2FallSpeed=0.2&layer1Drops=2"),
    ("an old screen on its side", "crt=true&crtVertical=true&crtLens=0.7&crtJitter=0.2"
        + "&crtJitterHeight=6"),
    ("film grain", "filmGrain=0.4&filmGrainSize=3"),
    ("rings of their own", "ringOnClick=true&ringAtPointer=false&ringEvery=7&ringShape=box"
        + "&ringSpeed=0.4&ringWidth=0.5&ripplesOn=false"),
    ("waves of their own", "waveOnClick=true&waveEvery=3&waveSpeed=2&waveStrength=1.5"
        + "&waveTravels=false&waveWidth=0.3&wavesOn=false"),
    // Older links, read into today's names the way the web reads them
    ("an old link's rings", "clickRipples=true&clickRippleSpeed=0.5&autoRippleEvery=9"),
    ("an old link's waves", "clickRipples=true&clickRippleStyle=wave&clickWaveStrength=2"
        + "&clickWaveTravels=false&clickRipplesAtPointer=false"),
    ("an old link's both", "clickRippleStyle=both&autoRippleEvery=4&clickRippleSpeed=2"),
    ("an old link beside a new name", "clickRipples=true&clickRippleStyle=both"
        + "&waveOnClick=false"),
    ("a dive", "dive=true&diveSpeed=0.5&diveColumns=12&diveSlow=0.3&diveFlash=0.5"
        + "&diveHold=0.4&diveFloor=0.1"),
    ("an auto-dive", "dive=true&diveAuto=true&diveAutoMin=0.5&diveAutoMax=0.9"),
    ("a dive's flight", "dive=true&diveOpen=0.3&diveParallax=0.2&diveCentring=0.6"
        + "&diveSnap=0.4&diveSettle=0.5&diveGlow=2&diveSheetParallax=0.8&diveFreeze=false"
        + "&diveFreezeSize=0.3&diveWheelSmooth=true&diveWheelGlide=0.5"),
    ("a dive's front rain", "dive=true&diveFront=false&diveFrontFadeStart=1"
        + "&diveFrontFadeLength=2&diveFrontLinger=0.5&diveInnerAt=0.3&diveColourFrom=0.2"
        + "&diveColourTo=0.8&diveGlowFade=0.3"),
    ("space doesn't pause", "spacePauses=false&leanShader=false"),
    ("a dive's cost", "dive=true&diveGlyphMask=false&diveSheetsStop=7&sheetResolution=0.5"
        + "&sheetResolutionBack=0.25&diveWorldResolution=0.4&diveWorldSheetResolution=0.6"),
    ("resolutions out of range", "sheetResolution=0&sheetResolutionMiddle=5"
        + "&diveWorldResolution=-1&diveSheetsStop=-3"),
    ("an auto-dive that slows", "dive=true&diveAuto=true&diveAutoSlow=0.8"
        + "&diveAutoSlowFrom=0.5&diveAutoSlowTo=1.5"),
    ("sheets in a dive", "dive=true&layer1=true&layer2=true&diveSheetRain1=false"
        + "&diveSheetRain2=false&diveSheetOpenAt=4&diveSheetColumns=6"),
    ("made of rain", "madeOfRain=true&madeColumns=5&madeOwn=0.5&madeSpeed=2&madeBright=1.5"),
    ("the sheet in front made of rain", "frontLayer=true&layer0Rain=false&layer0Columns=9"
        + "&layer0Own=0.7"),
    ("an old screen's raster in a dive", "crt=true&dive=true&crtRasterDive=true"
        + "&crtScanlineDiveStrength=0.6"),
    ("out of range", "mainTint=3&mainTintHue=400"),
]

/// Hugo's rule: the boxes take anything, and only what would break the engine
/// is capped. The web clamps these as it reads them; here the renderer clamps
/// the amount where it uses it and a hue goes round again, so the picture is
/// the same and only the stored number differs.
let deepMatrixDeviations: [String: Set<String>] = [
    "out of range": ["mainTint", "mainTintHue"],
    "rings of their own": ["ringOnClick", "ringEvery"],
    "waves of their own": ["waveOnClick", "waveEvery"],
]

/// Why each of those deviates.
let deepMatrixReasons: [String: String] = [
    "out of range": "the box takes anything; the renderer clamps where it uses the value, "
        + "so the picture matches",
    "rings of their own": "the web switches a section off by zeroing what sets one off as "
        + "it builds; here the settings stay as written (the window shows them) and the "
        + "renderer checks the switch, so no ring plays either way",
    "waves of their own": "as for rings: the switch is checked where waves are set off, "
        + "not by zeroing the settings",
]

let deepMatrixRoots = [
    ProcessInfo.processInfo.environment["DEEP_MATRIX_REFERENCE"],
    FileManager.default.currentDirectoryPath + "/reference-deep-matrix",
    FileManager.default.currentDirectoryPath + "/../deep-matrix-reference",
].compactMap { $0 }
if let root = deepMatrixRoots.first(where: {
    FileManager.default.fileExists(atPath: $0 + "/js/config.js")
}),
   var source = try? String(contentsOfFile: root + "/js/config.js", encoding: .utf8) {
    // An ES module with one import: christmas/settings.js, inlined as an
    // object, since JavaScriptCore has no module loader.
    var christmas = (try? String(contentsOfFile: root + "/js/christmas/settings.js",
                                 encoding: .utf8)) ?? ""
    christmas = christmas.replacingOccurrences(of: "export const ", with: "const ")
    source = source
        .replacingOccurrences(of: #"import \* as christmas from "./christmas/settings.js";"#,
                              with: "var christmas = (function () {\n\(christmas)\n"
                                  + "return { font: font, defaults: defaults, params: params };\n})();",
                              options: .regularExpression)
        .replacingOccurrences(of: "export default", with: "var buildConfig =")
        .replacingOccurrences(of: "export const ", with: "const ")
        .replacingOccurrences(of: #"export \{[^}]*\};"#, with: "", options: .regularExpression)
    let context = JSContext()!
    var jsError: String?
    context.exceptionHandler = { _, exception in jsError = exception?.toString() }
    context.evaluateScript(source)
    let keys = deepMatrixFields.map { "\"\($0.0)\"" }.joined(separator: ",")
    context.evaluateScript("""
        function __dumpDeep(paramsJSON) {
            var params = JSON.parse(paramsJSON);
            // Older ripple names are read on the page as its address is,
            // before the config is built.
            if (typeof migrateParams === "function") params = migrateParams(params);
            var cfg = buildConfig(params);
            var out = {};
            [\(keys)].forEach(function (k) { out[k] = cfg[k]; });
            out.ringShape = ({ circle: 1, box: 2 })[cfg.ringShape] || 0;
            return JSON.stringify(out);
        }
        """)
    if let jsError {
        failures += 1
        print("✗ deep-matrix's config.js did not load: \(jsError)")
    } else {
        for (label, link) in deepMatrixCases {
            let params = ConfigParams.parameters(from: link)
            guard let json = try? JSONSerialization.data(withJSONObject: params),
                  let text = String(data: json, encoding: .utf8),
                  let dumped = context.objectForKeyedSubscript("__dumpDeep")?
                    .call(withArguments: [text])?.toString(),
                  let data = dumped.data(using: .utf8),
                  let js = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                failures += 1
                print("✗ deep-matrix \(label): its config threw")
                continue
            }
            let config = ConfigParams.build(params).config
            var diffs: [String] = []
            for (name, read) in deepMatrixFields {
                compare(name, js[name], read(config), into: &diffs)
            }
            checked += 1
            let allowed = deepMatrixDeviations[label] ?? []
            let declared = diffs.filter { d in allowed.contains { d.hasPrefix($0 + ":") } }
            diffs.removeAll { declared.contains($0) }
            if diffs.isEmpty && declared.isEmpty {
                print("✓ deep-matrix \(label)")
            } else if diffs.isEmpty {
                deviations += 1
                print("≈ deep-matrix \(label)  — deviates on purpose")
                for d in declared { print("      \(d)") }
                print("      reason: \(deepMatrixReasons[label] ?? "declared above")")
            } else {
                failures += 1
                print("✗ deep-matrix \(label)  [\(link)]")
                for d in diffs.sorted() { print("      \(d)") }
            }
        }
    }
} else {
    print("SKIPPED: no deep-matrix checkout — git clone -b deep-matrix "
          + "https://github.com/HugoPipping/Rezmason-Matrix reference-deep-matrix")
}

print("")
print("\(robustness) robustness checks over \(ConfigParams.knownParameterNames.count) parameters")
print("\(checked - deviations)/\(checked) cases match the original exactly")
if deviations > 0 { print("\(deviations) deviate on purpose (listed above)") }
if failures > 0 { print("\(failures) FAILED") }
exit(failures == 0 ? 0 : 1)
