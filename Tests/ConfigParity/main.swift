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

print("")
print("\(checked - failures - deviations)/\(checked) cases match the original exactly")
if deviations > 0 { print("\(deviations) deviate on purpose (listed above)") }
if failures > 0 { print("\(failures) FAILED") }
exit(failures == 0 ? 0 : 1)
