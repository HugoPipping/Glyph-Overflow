import AppKit
import CoreGraphics

// Renders every version and a few awkward configurations offscreen, then
// checks the pixels are plausible.
//
// This is deliberately crude — it cannot tell you the rain looks *right*. What
// it does catch is the class of failure that is easy to ship and obvious in
// hindsight: a screen that is entirely black, or entirely white.
//
// The white case is not hypothetical. Freshly allocated Metal textures hold
// junk, and the raindrop pass reads an "activated" flag from its own previous
// frame; with garbage there the whole grid activated at once during the intro
// and the screen stayed white for seconds. That shipped in 0.9.0.
//
//   make test-render

_ = NSApplication.shared

var failures = 0
var checks = 0

struct Stats {
    var mean: Double
    var stdDev: Double
    var nearWhite: Double
    var nearBlack: Double
    var lit: Double
}

func stats(_ image: CGImage) -> Stats? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var total = 0.0, totalSquares = 0.0, white = 0.0, black = 0.0, lit = 0.0
    let count = w * h
    for i in 0..<count {
        let o = i * 4
        let l = (0.299 * Double(px[o]) + 0.587 * Double(px[o + 1]) + 0.114 * Double(px[o + 2])) / 255
        total += l
        totalSquares += l * l
        if l > 0.85 { white += 1 }
        if l < 0.02 { black += 1 }
        if l > 0.10 { lit += 1 }
    }
    let mean = total / Double(count)
    let variance = max(0, totalSquares / Double(count) - mean * mean)
    return Stats(mean: mean,
                 stdDev: variance.squareRoot(),
                 nearWhite: white / Double(count),
                 nearBlack: black / Double(count),
                 lit: lit / Double(count))
}

func render(_ label: String, _ link: String, time: Float = 8, warmup: Int = 300,
            _ validate: (Stats) -> String?) {
    checks += 1
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else {
        failures += 1
        print("✗ \(label): renderer failed — \(RainRenderer.lastError ?? "unknown")")
        return
    }
    guard let image = renderer.renderOffscreen(width: 480, height: 300,
                                               time: time, warmupFrames: warmup),
          let s = stats(image) else {
        failures += 1
        print("✗ \(label): produced no image")
        return
    }
    if let problem = validate(s) {
        failures += 1
        print(String(format: "✗ %@: %@  (mean %.3f, sd %.3f, white %.1f%%, black %.1f%%)",
                     label, problem, s.mean, s.stdDev, s.nearWhite * 100, s.nearBlack * 100))
    } else {
        print(String(format: "✓ %-26@ mean %.3f  sd %.3f  lit %5.1f%%",
                     label as NSString, s.mean, s.stdDev, s.lit * 100))
    }
}

/// The failure mode worth catching is a **uniform** screen, not a bright one.
///
/// Brightness alone is a bad signal: `palimpsest` is deliberately dark ink on
/// pale paper and is 84% near-white, while `nightmare` is so dim that almost
/// nothing crosses a "lit" threshold. Both are correct — verified against the
/// live original. What is never correct is a frame with no structure in it,
/// which is exactly what the uninitialised-texture bug produced.
func standard(_ s: Stats) -> String? {
    if s.stdDev < 0.004 {
        return s.mean > 0.5 ? "uniformly blown out" : "uniformly blank"
    }
    return nil
}

print("— versions —")
for version in ["classic", "3d", "megacity", "neomatrixology", "operator", "nightmare",
                "paradise", "resurrections", "trinity", "morpheus", "bugs",
                "palimpsest", "twilight"] {
    render(version, "version=\(version)", standard)
}

print("")
print("— intro sweep (regression: uninitialised state textures) —")
// Early frames are the dangerous ones: that is when a garbage "activated"
// flag would blow the whole screen out.
for (t, warm) in [(Float(1), 60), (Float(3), 150), (Float(6), 300)] {
    render("intro t=\(t)s", "skipIntro=false", time: t, warmup: warm) { s in
        // The bug made these frames near-white and near-uniform. Early frames
        // are legitimately almost empty, so only flag brightness here.
        if s.mean > 0.5 && s.stdDev < 0.05 {
            return "intro is blown out — state textures may be uninitialised"
        }
        return nil
    }
}
render("intro settled", "skipIntro=false", time: 20, warmup: 700, standard)

print("")
print("— effects —")
for effect in ["palette", "plain", "stripes", "pride", "trans", "none"] {
    render("effect=\(effect)", "effect=\(effect)", standard)
}

print("")
print("— awkward configurations —")
render("volumetric dense", "volumetric=true&density=3&numColumns=200", standard)
render("single column", "numColumns=10", standard)
render("no bloom", "bloomStrength=0", standard)
render("blanks not skipped", "skipBlankGlyphs=false", standard)
render("polar", "version=paradise", standard)

print("")
print("— depth of field —")
// Regression: the first attempt widened the distance field's edge, which
// saturates it and collapses each glyph into a filled rectangle. A frame full
// of blocks has *more* structure than one of glyphs, so uniformity will not
// catch it — coverage will. Blurring spreads light, so a defocused frame
// should not be brighter than a sharp one.
let sharp = "version=3d&density=3&numColumns=40&forwardSpeed=0.05&dofStrength=0"
let blurred = "version=3d&density=3&numColumns=40&forwardSpeed=0.05"
             + "&dofStrength=1&focalDepth=0.15&focalRange=0.1"

var sharpMean = 0.0
render("focus everywhere", sharp) { s in sharpMean = s.mean; return standard(s) }
render("focus on the far plane", blurred) { s in
    if let problem = standard(s) { return problem }
    if s.mean > sharpMean * 1.35 {
        return String(format: "defocus brightened the frame (%.3f vs %.3f) — "
                      + "glyphs may be collapsing into filled blocks", s.mean, sharpMean)
    }
    return nil
}
render("defocus with glint", "version=trinity&dofStrength=0.8", standard)

print("")
print("— background picture —")
// The desktop path must degrade gracefully: if there is no wallpaper to read,
// the rain still has to draw rather than the renderer refusing to start.
render("over the desktop picture", "background=desktop", standard)
render("colours taken from it", "background=desktop&paletteFromBackground=true", standard)
render("dimmed to black", "background=desktop&backgroundDim=1", standard)
render("heavily blurred", "background=desktop&backgroundBlur=1", standard)
render("source set but file missing",
       "background=file&url=/no/such/picture.png", standard)

print("")
print("— glyphs from an installed font —")
// Helvetica is on every Mac, so this is not a test of what happens to be
// installed here.
render("an alphabet from a font", "font=custom&fontFamily=Helvetica", standard)
render("a chosen set of characters",
       "font=custom&fontFamily=Helvetica&glyphs=01", standard)
// A font that does not exist must fall back to the bundled atlas and keep
// raining, rather than leaving a black screen.
render("a font that is not installed", "font=custom&fontFamily=Nonesuch Font", standard)
render("custom asked for with no font named", "font=custom", standard)

print("")
print("\(checks - failures)/\(checks) render checks passed")
exit(failures == 0 ? 0 : 1)
