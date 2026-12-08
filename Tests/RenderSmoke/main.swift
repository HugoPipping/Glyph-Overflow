import AppKit
import CoreGraphics
import ImageIO
import simd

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
print("— what counts as a cursor —")
//
// The rule the text director is fed. G is the cursor flag, B says the column
// has been switched on; both are needed, because during the intro sweep the
// raindrop pass computes cursors for columns that are still black. A phrase
// anchored to one of those is written by a drop nobody can see — the first
// message appearing with no rain falling through it.
//
// This is checked as a rule rather than through a rendered frame because it
// was got wrong in a way a frame check would not catch: it was fixed in the
// debug readback and left broken in the live one, the two having written the
// same rule down twice.
do {
    let high: UInt16 = 0x3C00   // 1.0
    let low: UInt16 = 0x0000    // 0.0
    func pixel(g: UInt16, b: UInt16) -> [UInt16] { [low, g, b, low] }

    checks += 1
    if RainRenderer.isCursor(pixel(g: high, b: low), at: 0) {
        failures += 1
        print("✗ a cursor in a column that is still dark counts as a cursor")
    } else {
        print("✓ a cursor in a column that is still dark is not one")
    }

    checks += 1
    if RainRenderer.isCursor(pixel(g: high, b: high), at: 0) {
        print("✓ and a cursor in a column that is lit is")
    } else {
        failures += 1
        print("✗ a real cursor was not recognised")
    }

    checks += 1
    if RainRenderer.isCursor(pixel(g: low, b: high), at: 0) {
        failures += 1
        print("✗ a lit column with no cursor counts as one")
    } else {
        print("✓ and a lit column with no cursor is not one")
    }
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
let sharp = "version=3d&density=3&numColumns=40&forwardSpeed=0.05&nearBlur=0"
let blurred = "version=3d&density=3&numColumns=40&forwardSpeed=0.05"
             + "&nearBlur=1&nearBlurFrom=0.3"

var sharpMean = 0.0
render("nothing blurred", sharp) { s in sharpMean = s.mean; return standard(s) }
render("the near columns blurred", blurred) { s in
    if let problem = standard(s) { return problem }
    if s.mean > sharpMean * 1.35 {
        return String(format: "defocus brightened the frame (%.3f vs %.3f) — "
                      + "glyphs may be collapsing into filled blocks", s.mean, sharpMean)
    }
    return nil
}
render("near blur with glint", "version=trinity&nearBlur=0.8", standard)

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
print("— a picture fills the screen without being stretched —")

/// A picture the rain cannot be confused with: the palette, cursor, glint and
/// dither are all turned off, so the frame is the picture and nothing else.
///
/// Declared here because this file is top-level code, where a global is only
/// initialised when execution reaches it — a check further up that used this
/// read uninitialised memory and took the whole process down.
let pictureOnly = "&palette=0,0,0,0,0,0,0,1&cursorColor=0,0,0&glintColor=0,0,0"
    + "&ditherMagnitude=0&backgroundDim=0"
//
// The arithmetic first, then the pixels. Checking the numbers alone would not
// notice the scale never reaching the shader, and checking the pixels alone
// would not say which way it was wrong.

func checkScale(_ label: String, _ scale: SIMD2<Float>, _ expected: SIMD2<Float>) {
    checks += 1
    let close = abs(scale.x - expected.x) < 0.001 && abs(scale.y - expected.y) < 0.001
    if close {
        print("✓ \(label)")
    } else {
        failures += 1
        print("✗ \(label) — got (\(scale.x), \(scale.y)), expected (\(expected.x), \(expected.y))")
    }
}

// A picture wider than the screen keeps all of its height and loses width.
checkScale("a wide picture is cropped at the sides",
           pictureCoverScale(pictureWidth: 3200, pictureHeight: 1000, screenAspect: 1.6),
           SIMD2(0.5, 1))
checkScale("a tall picture is cropped top and bottom",
           pictureCoverScale(pictureWidth: 1000, pictureHeight: 1250, screenAspect: 1.6),
           SIMD2(1, 0.5))
checkScale("a picture the shape of the screen is not cropped at all",
           pictureCoverScale(pictureWidth: 1600, pictureHeight: 1000, screenAspect: 1.6),
           SIMD2(1, 1))
// Nothing sane produces these, but a zero would scale the whole picture into a
// single texel rather than failing visibly.
checkScale("a degenerate picture is left alone",
           pictureCoverScale(pictureWidth: 0, pictureHeight: 0, screenAspect: 1.6),
           SIMD2(1, 1))

/// A blue disc on a red field, at a deliberately awkward shape.
///
/// Blue against red because the rain is green: adding green never flips which
/// of the two is larger, and even a white cursor adds to both equally. So the
/// disc stays findable however hard it is raining.
func writeTestPicture(width: Int, height: Int, to url: URL) -> Bool {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return false
    }
    ctx.setFillColor(CGColor(red: 0.8, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let radius = CGFloat(min(width, height)) * 0.25
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0.9, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: CGFloat(width) / 2 - radius, y: CGFloat(height) / 2 - radius,
                               width: radius * 2, height: radius * 2))
    guard let image = ctx.makeImage() else { return false }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: url)) != nil
}

/// How wide and tall the disc comes out on screen, in pixels.
///
/// Measured from row and column counts rather than a bounding box, so a stray
/// bright pixel from the rain cannot stretch the answer.
func discSize(_ image: CGImage) -> (width: Int, height: Int)? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var rowCounts = [Int](repeating: 0, count: h)
    var columnCounts = [Int](repeating: 0, count: w)
    for y in 0..<h {
        for x in 0..<w {
            let o = (y * w + x) * 4
            if Int(px[o + 2]) > Int(px[o]) + 20 {
                rowCounts[y] += 1
                columnCounts[x] += 1
            }
        }
    }
    func span(_ counts: [Int]) -> Int {
        guard let peak = counts.max(), peak > 0 else { return 0 }
        return counts.filter { $0 > peak / 5 }.count
    }
    return (span(columnCounts), span(rowCounts))
}

func checkFill(_ label: String, pictureWidth: Int, pictureHeight: Int) {
    checks += 1
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("glyphoverflow-fill-\(pictureWidth)x\(pictureHeight).png")
    defer { try? FileManager.default.removeItem(at: url) }

    guard writeTestPicture(width: pictureWidth, height: pictureHeight, to: url) else {
        failures += 1
        print("✗ \(label): could not write the test picture")
        return
    }

    let link = "background=file&url=\(url.path)&backgroundDim=0&backgroundBlur=0"
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config),
          let image = renderer.renderOffscreen(width: 480, height: 300, time: 4, warmupFrames: 120),
          let disc = discSize(image) else {
        failures += 1
        print("✗ \(label): produced no image")
        return
    }

    // A circle stays a circle only if both axes were scaled the same. Stretched
    // to a 480×300 screen, a 3.2:1 picture would make it twice as wide as tall.
    let ratio = Double(disc.width) / Double(max(1, disc.height))
    if disc.height > 4, ratio > 0.9, ratio < 1.1 {
        print(String(format: "✓ %-26@ disc %d×%d on screen", label as NSString,
                     disc.width, disc.height))
    } else {
        failures += 1
        print("✗ \(label): the disc came out \(disc.width)×\(disc.height) — "
              + "the picture was distorted")
    }
}

// Turning the background off has to actually turn it off. It used not to:
// "none" fell through to "use whatever url still points at", so the picture
// stayed on screen after being switched off.
checks += 1
let leftoverURL = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyphoverflow-leftover.png")
if writeTestPicture(width: 800, height: 600, to: leftoverURL),
   let off = renderPicture("background=none&url=\(leftoverURL.path)" + pictureOnly),
   let row = middleRow(off) {
    // The test picture is a bright disc on red; with the background off the
    // frame is the rain alone, which at this palette is nothing at all.
    let brightest = row.max() ?? 0
    if brightest < 12 {
        print("✓ turning the background off leaves no picture behind")
    } else {
        failures += 1
        print(String(format: "✗ the background was off but something was still drawn "
                     + "(brightest %.0f of 255)", brightest))
    }
} else {
    failures += 1
    print("✗ background off: produced no image")
}
try? FileManager.default.removeItem(at: leftoverURL)

checkFill("a wide picture", pictureWidth: 1600, pictureHeight: 500)
checkFill("a tall picture", pictureWidth: 500, pictureHeight: 1400)
checkFill("a picture already the right shape", pictureWidth: 960, pictureHeight: 600)

// The image effect crops its picture the same way, but is deliberately *not*
// measured here. That effect shows the picture multiplied by the rain, so
// wherever it has not rained the picture is black — what this measurement
// would see is the shape of the rain, not the shape of the picture. It reads
// a 1600×500 disc as 77×130 whether the picture is cropped or stretched, so
// as a check it would be worse than nothing. The arithmetic above covers the
// scale both paths use; the effect itself was confirmed by eye.

print("")
print("— words and a clock —")
//
// The grid tests check that the right cells are marked; these check that the
// marking reaches the screen, and that legibility does what it says. A clock
// rendered at full legibility should light up its own part of the frame and
// leave the rest alone, so the test compares brightness inside the middle
// against the same frame without a clock.

/// Mean brightness of a box, given as fractions of the frame.
func meanBrightness(_ image: CGImage, x: ClosedRange<Double>,
                    y: ClosedRange<Double>) -> Double? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var total = 0.0
    var counted = 0
    for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
        for column in Int(x.lowerBound * Double(w))..<Int(x.upperBound * Double(w)) {
            let o = (row * w + column) * 4
            total += (0.299 * Double(px[o]) + 0.587 * Double(px[o + 1])
                      + 0.114 * Double(px[o + 2])) / 255
            counted += 1
        }
    }
    return counted == 0 ? nil : total / Double(counted)
}

func renderFrame(_ link: String, width: Int = 480, height: Int = 300) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    return renderer.renderOffscreen(width: width, height: height, time: 6, warmupFrames: 200)
}

/// Where an image differs most from a plain-rain baseline, as a band of the
/// screen with a little margin either side.
///
/// Every check below used to name the band it expected text to appear in, and
/// that was wrong twice — once measuring rain against rain and calling it a
/// pass, once after placement moved and the band did not. It is easier to find
/// text than to predict it.
///
/// By how much it differs, not by how much brighter it is. Written text takes
/// its cells *over*, so where the rain was already bright the text is darker
/// than what it replaced — and looking only for extra light finds a clock at
/// the top of the screen and misses the same clock at the bottom.
func extraBand(_ image: CGImage, against baseline: CGImage,
               bands: Int = 40) -> ClosedRange<Double>? {
    var best: (lower: Double, upper: Double, delta: Int)?
    for i in 0..<bands {
        let lo = Double(i) / Double(bands), hi = Double(i + 1) / Double(bands)
        let lit = brightPixels(image, x: 0.0...1.0, y: lo...hi) ?? 0
        let bare = brightPixels(baseline, x: 0.0...1.0, y: lo...hi) ?? 0
        if best == nil || abs(lit - bare) > best!.delta { best = (lo, hi, abs(lit - bare)) }
    }
    guard let best, best.delta > 20 else { return nil }
    return max(0, best.lower - 0.04)...min(1, best.upper + 0.04)
}

let plainRain = "numColumns=60&skipIntro=true"
let middle = 0.3...0.7

checks += 1
if let without = renderFrame(plainRain),
   // Small enough to be a thing in the middle of the screen rather than a
   // thing across it: the clock's default alphabet is the rain's own code,
   // whose glyphs are square, so the same size covers far more width than a
   // typeface would. How big is the size slider's business.
   let with = renderFrame(plainRain + "&clock=true&textLegibility=1&clockSize=0.18"),
   let quietMiddle = meanBrightness(without, x: middle, y: middle),
   let clockMiddle = meanBrightness(with, x: middle, y: middle),
   let quietEdge = meanBrightness(without, x: 0.0...0.12, y: middle),
   let clockEdge = meanBrightness(with, x: 0.0...0.12, y: middle) {

    // Brighter where the clock is, and left alone where it is not.
    let litUp = clockMiddle > quietMiddle * 1.25
    let edgeUntouched = abs(clockEdge - quietEdge) < max(0.02, quietEdge * 0.35)
    if litUp && edgeUntouched {
        print(String(format: "✓ %-26@ middle %.3f against %.3f, edges unchanged",
                     "a clock lights its own area" as NSString, clockMiddle, quietMiddle))
    } else {
        failures += 1
        print(String(format: "✗ the clock %@ (middle %.3f vs %.3f, edge %.3f vs %.3f)",
                     litUp ? "spilled outside its own area" : "did not brighten the middle",
                     clockMiddle, quietMiddle, clockEdge, quietEdge))
    }
} else {
    failures += 1
    print("✗ a clock: produced no image")
}

// Legibility is the dial between "only where rain falls" and "held up
// regardless", so more of it must mean more light in the clock's area.
checks += 1
if let shy = renderFrame(plainRain + "&clock=true&textLegibility=0&clockSize=0.18"),
   let loud = renderFrame(plainRain + "&clock=true&textLegibility=1&clockSize=0.18"),
   let shyMiddle = meanBrightness(shy, x: middle, y: middle),
   let loudMiddle = meanBrightness(loud, x: middle, y: middle) {
    if loudMiddle > shyMiddle * 1.2 {
        print(String(format: "✓ %-26@ %.3f at zero, %.3f at full",
                     "legibility does something" as NSString, shyMiddle, loudMiddle))
    } else {
        failures += 1
        print(String(format: "✗ legibility barely changed anything: %.3f against %.3f",
                     shyMiddle, loudMiddle))
    }
} else {
    failures += 1
    print("✗ legibility: produced no image")
}

// Words in letters style draw from a second atlas, one character per cell.
// A mean is the wrong measure for that — a single row of cells barely moves
// the average of a band — so this counts lit pixels along the row the word
// sits on instead.
func brightPixels(_ image: CGImage, x: ClosedRange<Double>,
                  y: ClosedRange<Double>, above: Double = 0.45) -> Int? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var counted = 0
    for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
        for column in Int(x.lowerBound * Double(w))..<Int(x.upperBound * Double(w)) {
            let o = (row * w + column) * 4
            let luminance = (0.299 * Double(px[o]) + 0.587 * Double(px[o + 1])
                             + 0.114 * Double(px[o + 2])) / 255
            if luminance > above { counted += 1 }
        }
    }
    return counted
}

// Rendered larger than the other checks: one character per cell at 480 pixels
// wide is five pixels tall, which is too little to measure anything against.
let wordRain = "numColumns=40&skipIntro=true"
checks += 1
if let without = renderFrame(wordRain, width: 960, height: 600),
   let with = renderFrame(wordRain + "&words=WAKE UP&messageStyle=letters"
                          + "&messagePlacement=centre&messageEvery=0&messageHold=30"
                          + "&textLegibility=1", width: 960, height: 600),
   let band = extraBand(with, against: without),
   let quiet = brightPixels(without, x: middle, y: band),
   let worded = brightPixels(with, x: middle, y: band) {
    if worded > quiet + 200 {
        print("✓ \("a word reaches the screen".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "\(worded) lit pixels against \(quiet)")
    } else {
        failures += 1
        print("✗ a word barely changed the frame: \(worded) lit pixels against \(quiet)")
    }
} else {
    failures += 1
    print("✗ a word: produced no image")
}

// The clock and the phrases each keep their own look, which means every cell
// has to carry which of the two put it there — a flag in the written-text
// texture's spare channel. Get that wrong and both are drawn with whichever
// setting happens to be first.
//
// Legibility is what this asks about, because it is the one that shows: at 1 a
// cell is lit whether or not rain is falling through it, at 0 it only surfaces
// where the rain already is. Turn it up for one and down for the other, then
// swap, and each region has to follow its own setting rather than both moving
// together.
let bothRain = "numColumns=40&skipIntro=true&messageEvery=0&messageHold=30"
    + "&words=WAKE UP&messageStyle=letters&messagePlacement=centre&messageReveal=fade"
    + "&clock=true&clockStyle=letters&clockPosition=top&clockSize=0.3"
let bareRain = renderFrame("numColumns=40&skipIntro=true", width: 960, height: 600)
let clockOnly = renderFrame("numColumns=40&skipIntro=true&clock=true&clockStyle=letters"
                            + "&clockPosition=top&clockSize=0.3&clockLegibility=1",
                            width: 960, height: 600)
let wordsOnly = renderFrame("numColumns=40&skipIntro=true&messageEvery=0&messageHold=30"
                            + "&words=WAKE UP&messageStyle=letters&messagePlacement=centre"
                            + "&messageReveal=fade&messageLegibility=1",
                            width: 960, height: 600)
func bandOf(_ image: CGImage?) -> ClosedRange<Double>? {
    guard let image, let bare = bareRain else { return nil }
    return extraBand(image, against: bare)
}
let clockBand = bandOf(clockOnly) ?? 0.04...0.16
let wordBand = bandOf(wordsOnly) ?? 0.44...0.58
checks += 1
if let clockLoud = renderFrame(bothRain + "&clockLegibility=1&messageLegibility=0",
                               width: 960, height: 600),
   let wordsLoud = renderFrame(bothRain + "&clockLegibility=0&messageLegibility=1",
                               width: 960, height: 600),
   let clockWhenLoud = brightPixels(clockLoud, x: middle, y: clockBand),
   let clockWhenQuiet = brightPixels(wordsLoud, x: middle, y: clockBand),
   let wordsWhenLoud = brightPixels(wordsLoud, x: middle, y: wordBand),
   let wordsWhenQuiet = brightPixels(clockLoud, x: middle, y: wordBand) {
    let clockFollows = clockWhenLoud > clockWhenQuiet + 100
    let wordsFollow = wordsWhenLoud > wordsWhenQuiet + 100
    if clockFollows && wordsFollow {
        print("✓ \("each keeps its own look".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "clock \(clockWhenQuiet)→\(clockWhenLoud), "
              + "phrases \(wordsWhenQuiet)→\(wordsWhenLoud)")
    } else {
        failures += 1
        print("✗ the two share a look: clock \(clockWhenQuiet)→\(clockWhenLoud), "
              + "phrases \(wordsWhenQuiet)→\(wordsWhenLoud)")
    }
} else {
    failures += 1
    print("✗ two looks at once: produced no image")
}

// And their typefaces. Two faces mean two atlases, since an atlas is built for
// one face at one scale. Changing the clock's must change the clock and leave
// the phrases exactly as they were — if both were drawn from one atlas the two
// frames would be identical.
let legible = "&clockLegibility=1&messageLegibility=1&messageFont=Helvetica"
checks += 1
if let heavy = renderFrame(bothRain + legible + "&clockFont=Impact",
                           width: 960, height: 600),
   let light = renderFrame(bothRain + legible + "&clockFont=Times New Roman",
                           width: 960, height: 600),
   let heavyClock = brightPixels(heavy, x: middle, y: clockBand),
   let lightClock = brightPixels(light, x: middle, y: clockBand),
   let heavyWords = brightPixels(heavy, x: middle, y: wordBand),
   let lightWords = brightPixels(light, x: middle, y: wordBand) {
    if heavyClock > lightClock + 100, heavyWords == lightWords, heavyWords > 200 {
        print("✓ \("and its own typeface".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "clock \(lightClock) → \(heavyClock) lit, phrases unmoved at \(heavyWords)")
    } else {
        failures += 1
        print("✗ the two share an atlas: clock \(lightClock) vs \(heavyClock), "
              + "phrases \(lightWords) vs \(heavyWords)")
    }
} else {
    failures += 1
    print("✗ two typefaces: produced no image")
}

// Everywhere text can be put has to be somewhere the screen shows.
//
// This is the check that was missing. The rain is drawn on a quad scaled by the
// aspect ratio, so most of the grid falls outside the viewport — and the part
// that is left is *centred*, so the top of the grid is as invisible as the
// bottom. A clock asked for the bottom of the screen was being written into
// cells nobody could see, and simply never appeared.
// Where each should land, measured down the screen. Asked with a tolerance
// rather than merely "somewhere visible": before this was understood, the top
// and the bottom of the grid still grazed the edges of the viewport, so a
// check that only asked whether the clock appeared at all would have passed
// while the clock sat jammed against the rim.
for (position, expected) in [("top", 0.24), ("centre", 0.52), ("bottom", 0.80)] {
    checks += 1
    let link = "numColumns=40&skipIntro=true&clock=true&clockStyle=letters"
        + "&clockLegibility=1&clockPosition=" + position
    if let bare = bareRain, let shown = renderFrame(link, width: 960, height: 600),
       let band = extraBand(shown, against: bare) {
        let at = (band.lowerBound + band.upperBound) / 2
        if abs(at - expected) < 0.12 {
            print("✓ \("a clock at the \(position)".padding(toLength: 26, withPad: " ", startingAt: 0))"
                  + "at y \(String(format: "%.2f", at)), wanted \(expected)")
        } else {
            failures += 1
            print("✗ a clock at the \(position) landed at y "
                  + "\(String(format: "%.2f", at)), wanted \(expected)")
        }
    } else {
        failures += 1
        print("✗ a clock at the \(position) never reaches the screen")
    }
}

// The clock's default is not a typeface: it is the rain's own code, cut down to
// the twelve marks a clock needs. Asking for a typeface instead has to change
// what reaches the screen, or the atlas is not being used.
checks += 1
let codeClock = "numColumns=40&skipIntro=true&clock=true&clockStyle=letters"
    + "&clockLegibility=1&clockPosition=centre&clockSeconds=true"
if let bare = bareRain,
   let inCode = renderFrame(codeClock, width: 960, height: 600),
   let inType = renderFrame(codeClock + "&clockFont=Helvetica", width: 960, height: 600),
   let codeBand = extraBand(inCode, against: bare),
   let codeLit = brightPixels(inCode, x: middle, y: codeBand),
   let typeLit = brightPixels(inType, x: middle, y: codeBand) {
    if codeLit > 100, typeLit > 100, codeLit != typeLit {
        print("✓ \("the clock in code".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "\(codeLit) lit, against \(typeLit) in a typeface")
    } else {
        failures += 1
        print("✗ the clock's own alphabet: \(codeLit) lit, typeface \(typeLit)")
    }
} else {
    failures += 1
    print("✗ the clock's own alphabet: produced no image")
}

// Legibility has to reach a shape clock as well as a written one. They take
// different routes into the grid — one is drawn large and picked out of the
// rain, the other written cell by cell — and only the written one was ever
// checked.
checks += 1
let shapeClock = "numColumns=60&skipIntro=true&clock=true&clockStyle=shape&clockSize=0.4"
if let shy = renderFrame(shapeClock + "&clockLegibility=0"),
   let loud = renderFrame(shapeClock + "&clockLegibility=1"),
   let shyLit = meanBrightness(shy, x: middle, y: middle),
   let loudLit = meanBrightness(loud, x: middle, y: middle) {
    if loudLit > shyLit * 1.25 {
        print("✓ \("a shape hears legibility".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + String(format: "%.3f against %.3f", loudLit, shyLit))
    } else {
        failures += 1
        print(String(format: "✗ legibility does nothing to a shape clock: %.3f against %.3f",
                     loudLit, shyLit))
    }
} else {
    failures += 1
    print("✗ legibility on a shape clock: produced no image")
}

// The date under a shape clock has a size and a distance of its own.
checks += 1
let datedClock = "numColumns=60&skipIntro=true&clock=true&clockStyle=shape"
    + "&clockSize=0.25&clockDate=true&clockLegibility=1"
if let small = renderFrame(datedClock + "&clockDateSize=0.2&clockDateGap=0.1"),
   let large = renderFrame(datedClock + "&clockDateSize=1&clockDateGap=0.1"),
   let far = renderFrame(datedClock + "&clockDateSize=0.2&clockDateGap=1.8"),
   let smallLit = brightPixels(small, x: middle, y: 0.0...1.0),
   let largeLit = brightPixels(large, x: middle, y: 0.0...1.0),
   let nearBand = extraBand(small, against: renderFrame("numColumns=60&skipIntro=true")
                            ?? small),
   let farBand = extraBand(far, against: renderFrame("numColumns=60&skipIntro=true") ?? far) {
    let grew = largeLit > smallLit + 200
    let moved = abs((farBand.lowerBound + farBand.upperBound)
                    - (nearBand.lowerBound + nearBand.upperBound)) > 0.02
    if grew && moved {
        print("✓ \("the date has its own size".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "\(smallLit) lit small, \(largeLit) large; and it moves down")
    } else {
        failures += 1
        print("✗ the date's size or distance does nothing: "
              + "\(smallLit) vs \(largeLit) lit, bands \(nearBand) and \(farBand)")
    }
} else {
    failures += 1
    print("✗ the date's size: produced no image")
}

// A shape can be made of the rain's own code too. Shape style asks, of each
// cell, whether it falls inside a letterform; it used to be able to answer only
// from a typeface's outlines, so a shape clock had to borrow a face even when
// the clock was otherwise set in the code. It samples the field now.
checks += 1
let bigClock = "numColumns=60&skipIntro=true&clock=true&clockStyle=shape"
    + "&clockSize=0.35&clockLegibility=1&clockSeconds=true"
if let inCode = renderFrame(bigClock),
   let inType = renderFrame(bigClock + "&clockFont=Helvetica"),
   let codeLit = brightPixels(inCode, x: middle, y: 0.0...1.0),
   let typeLit = brightPixels(inType, x: middle, y: 0.0...1.0) {
    if codeLit > 500, typeLit > 500, abs(codeLit - typeLit) > 100 {
        print("✓ \("a shape made of code".padding(toLength: 26, withPad: " ", startingAt: 0))"
              + "\(codeLit) lit, against \(typeLit) in a typeface")
    } else {
        failures += 1
        print("✗ a shape clock ignores the code: \(codeLit) against \(typeLit)")
    }
} else {
    failures += 1
    print("✗ a shape made of code: produced no image")
}

// Nothing configured must cost nothing and change nothing.
render("no text asked for", plainRain, standard)

print("")
print("— faux 3D sheets —")
//
// Each sheet is a whole simulation of its own, so the checks are that they
// reach the screen, that they are drawn at different scales, and that a sheet
// nobody asked for costs nothing.

render("one sheet behind", "layers=1&numColumns=50", standard)
render("two sheets behind", "layers=2&numColumns=50", standard)
render("a sheet in front", "frontLayer=true&numColumns=50", standard)
render("all of them", "layers=2&frontLayer=true&numColumns=50", standard)

// More sheets means more rain on screen. Not a strong claim, but it is the one
// that fails if a layer's textures never get drawn.
checks += 1
if let bare = renderFrame("numColumns=50&skipIntro=true"),
   let stacked = renderFrame("numColumns=50&skipIntro=true&layers=2&frontLayer=true"),
   let bareLit = brightPixels(bare, x: 0.0...1.0, y: 0.0...1.0, above: 0.12),
   let stackedLit = brightPixels(stacked, x: 0.0...1.0, y: 0.0...1.0, above: 0.12) {
    if stackedLit > bareLit + 2000 {
        print("✓ sheets add rain to the screen: \(stackedLit) lit pixels against \(bareLit)")
    } else {
        failures += 1
        print("✗ the extra sheets barely changed the frame: "
              + "\(stackedLit) lit pixels against \(bareLit)")
    }
} else {
    failures += 1
    print("✗ faux 3D: produced no image")
}

// Asking for sheets and volumetric at once has to settle on the sheets, not
// try to do both.
checks += 1
let bothConfig = ConfigParams.build(link: "volumetric=true&layers=2&frontLayer=true").config
if !bothConfig.volumetric && bothConfig.layer1On && bothConfig.layer2On {
    print("✓ sheets and volumetric do not both happen")
} else {
    failures += 1
    print("✗ volumetric survived alongside the faux 3D sheets")
}

print("")
print("— ripples from a click —")
//
// The ring has to appear where it was clicked, so the test looks at *where*
// the frame changed, not merely that it did. Two renderers on identical
// timelines, one of them clicked: the difference between them is the ripple.

/// Middle of the pixels that changed between two frames, in 0…1 with y
/// measured from the bottom, to match the space clicks are given in.
func changeCentre(_ a: CGImage, _ b: CGImage) -> (x: Double, y: Double, pixels: Int)? {
    let w = a.width, h = a.height
    guard b.width == w, b.height == h else { return nil }

    func bytes(_ image: CGImage) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                    | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return px
    }
    guard let first = bytes(a), let second = bytes(b) else { return nil }

    var sumX = 0.0, sumY = 0.0, weight = 0.0, counted = 0
    for y in 0..<h {
        for x in 0..<w {
            let o = (y * w + x) * 4
            let difference = abs(Int(first[o]) - Int(second[o]))
                + abs(Int(first[o + 1]) - Int(second[o + 1]))
                + abs(Int(first[o + 2]) - Int(second[o + 2]))
            guard difference > 24 else { continue }
            let value = Double(difference)
            sumX += Double(x) * value
            sumY += Double(y) * value
            weight += value
            counted += 1
        }
    }
    guard weight > 0 else { return nil }
    // Image rows run top-down; clicks are given bottom-up.
    return (sumX / weight / Double(w), 1 - (sumY / weight / Double(h)), counted)
}

/// Renders the same moment twice, clicking once in between.
func rippleCentre(_ link: String, clickAt click: SIMD2<Float>?) -> (x: Double, y: Double,
                                                                   pixels: Int)? {
    let config = ConfigParams.build(link: link).config
    guard let quiet = RainRenderer(layer: nil, config: config),
          let noisy = RainRenderer(layer: nil, config: config) else { return nil }

    // Warm both to the same moment, so the rain itself is identical and the
    // only difference left is the ripple.
    _ = quiet.renderOffscreen(width: 400, height: 400, time: 4, warmupFrames: 120)
    _ = noisy.renderOffscreen(width: 400, height: 400, time: 4, warmupFrames: 120)

    if let click { noisy.addClickRipple(at: click) }

    // A ripple crosses the screen in well under a second, so the ring is only
    // a short way out at this point — near enough the click to place it.
    guard let before = quiet.renderOffscreen(width: 400, height: 400, time: 4.1),
          let after = noisy.renderOffscreen(width: 400, height: 400, time: 4.1) else { return nil }
    return changeCentre(before, after)
}

// Ripples off: a click must change nothing at all.
checks += 1
if rippleCentre("ringOnClick=false", clickAt: SIMD2(0.25, 0.75)) == nil {
    print("✓ a click does nothing when ripples are off")
} else {
    failures += 1
    print("✗ a click changed the frame with ripples switched off")
}

checks += 1
if let centre = rippleCentre("ringOnClick=true", clickAt: SIMD2(0.25, 0.75)) {
    let close = abs(centre.x - 0.25) < 0.12 && abs(centre.y - 0.75) < 0.12
    if close {
        print(String(format: "✓ %-26@ centred on (%.2f, %.2f)",
                     "the ripple starts at the click" as NSString, centre.x, centre.y))
    } else {
        failures += 1
        print(String(format: "✗ the ripple came up at (%.2f, %.2f), not the click at (0.25, 0.75)",
                     centre.x, centre.y))
    }
} else {
    failures += 1
    print("✗ clicking with ripples on changed nothing")
}

// With the pointer ignored, each click lands somewhere new — always the same
// spot would stop being interesting on the second click. So this asks for
// several and checks they are neither identical nor off in a corner.
checks += 1
let scattered = (0..<4).compactMap { _ in
    rippleCentre("ringOnClick=true&ringAtPointer=false", clickAt: SIMD2(0.25, 0.75))
}
if scattered.count == 4 {
    let onScreen = scattered.allSatisfy { $0.x > 0.02 && $0.x < 0.98
                                          && $0.y > 0.02 && $0.y < 0.98 }
    let moved = scattered.dropFirst().contains { abs($0.x - scattered[0].x) > 0.05
                                                 || abs($0.y - scattered[0].y) > 0.05 }
    if onScreen && moved {
        let where4 = scattered.map { String(format: "(%.2f, %.2f)", $0.x, $0.y) }
        print("✓ ignoring the pointer puts each ripple somewhere new: "
              + where4.joined(separator: " "))
    } else {
        failures += 1
        print("✗ ripples that ignore the pointer "
              + (moved ? "landed off screen" : "all came up in the same place"))
    }
} else {
    failures += 1
    print("✗ some ripples that ignore the pointer changed nothing")
}

// A faster ring is further out at the same moment. This is the check that
// would notice the speed setting never reaching the shader.
checks += 1
func ringRadius(_ speed: String) -> Double? {
    let config = ConfigParams.build(
        link: "ringOnClick=true&ringSpeed=\(speed)").config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    _ = renderer.renderOffscreen(width: 400, height: 400, time: 4, warmupFrames: 120)
    renderer.addClickRipple(at: SIMD2(0.5, 0.5))
    guard let quiet = RainRenderer(layer: nil, config: config) else { return nil }
    _ = quiet.renderOffscreen(width: 400, height: 400, time: 4, warmupFrames: 120)
    guard let before = quiet.renderOffscreen(width: 400, height: 400, time: 4.1),
          let after = renderer.renderOffscreen(width: 400, height: 400, time: 4.1),
          let centre = changeCentre(before, after) else { return nil }
    // Centred on the middle, so the changed area's *extent* is the radius —
    // the centroid alone says nothing, a ring being symmetric about its own
    // centre. Area of a thin ring grows with its radius.
    return Double(centre.pixels)
}
if let slow = ringRadius("0.5"), let fast = ringRadius("2") {
    if fast > slow * 1.4 {
        print("✓ a faster ripple has travelled further: "
              + "\(Int(slow)) pixels changed at ×0.5, \(Int(fast)) at ×2")
    } else {
        failures += 1
        print("✗ ripple speed made little difference — \(Int(slow)) pixels at ×0.5 "
              + "against \(Int(fast)) at ×2")
    }
} else {
    failures += 1
    print("✗ could not measure ripple speed")
}

print("")
print("— the picture is blurred in linear light —")
//
// sRGB values are roughly the square root of light. Average them as though
// they were light and the result comes out too dark — the average of two
// square roots is less than the square root of the average — which is what
// muddies blurred edges.
//
// Blur a black-and-white striped picture until it is flat grey and the two
// answers are far apart and unmistakable: mid grey in *light* encodes to about
// 188, while averaging the encoded values gives 128.

func writeStripes(width: Int, height: Int, to url: URL) -> Bool {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return false
    }
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    for x in stride(from: 0, to: width, by: 2) {
        ctx.fill(CGRect(x: x, y: 0, width: 1, height: height))
    }
    guard let image = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { return false }
    return (try? data.write(to: url)) != nil
}

/// A single bright dot on black — the classic way to see what a blur really
/// does, because the result *is* the kernel.
func writeDot(width: Int, height: Int, to url: URL) -> Bool {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return false
    }
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    let radius = CGFloat(min(width, height)) / 32
    ctx.fillEllipse(in: CGRect(x: CGFloat(width) / 2 - radius, y: CGFloat(height) / 2 - radius,
                               width: radius * 2, height: radius * 2))
    guard let image = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { return false }
    return (try? data.write(to: url)) != nil
}

/// One row of the rendered frame, as 0…255 greys.
func middleRow(_ image: CGImage) -> [Double]? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let y = h / 2
    return (0..<w).map { x in
        let o = (y * w + x) * 4
        return (Double(px[o]) + Double(px[o + 1]) + Double(px[o + 2])) / 3
    }
}

func renderPicture(_ link: String) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    return renderer.renderOffscreen(width: 480, height: 300, time: 4, warmupFrames: 60)
}

let stripesURL = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyphoverflow-stripes.png")
checks += 1
if writeStripes(width: 512, height: 512, to: stripesURL),
   let image = renderPicture("background=file&url=\(stripesURL.path)&backgroundBlur=1"
                             + pictureOnly),
   let row = middleRow(image) {
    // Away from the edges, where the crop and the clamped blur meet.
    let middle = Array(row[(row.count / 4)..<(row.count * 3 / 4)])
    let mean = middle.reduce(0, +) / Double(middle.count)
    if mean > 170, mean < 205 {
        print(String(format: "✓ %-26@ black and white average to %.0f, not 128",
                     "blurred to flat grey" as NSString, mean))
    } else {
        failures += 1
        print(String(format: "✗ blurred stripes came out at %.0f — %@", mean,
                     mean < 170 ? "averaged as sRGB, not as light" : "unexpectedly bright"))
    }
} else {
    failures += 1
    print("✗ blurred stripes: produced no image")
}
try? FileManager.default.removeItem(at: stripesURL)

// Blur a single dot and the result is the kernel itself. A Gaussian falls away
// from its centre and never climbs again; the blur this replaced was 17 taps
// on two rings, so a dot came back as a dot surrounded by rings of copies —
// which is what "choppy" looked like. Counting the times the profile turns
// back upwards tells the two apart.
let dotURL = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyphoverflow-dot.png")
checks += 1
if writeDot(width: 512, height: 512, to: dotURL),
   let image = renderPicture("background=file&url=\(dotURL.path)&backgroundBlur=1"
                             + pictureOnly),
   let row = middleRow(image) {
    // Outwards from the centre. A difference of one grey level is quantisation,
    // not a ridge.
    let outward = Array(row[(row.count / 2)...])
    var climbs = 0
    var previous = outward.first ?? 0
    var falling = true
    for value in outward.dropFirst() {
        if value > previous + 1 {
            if falling { climbs += 1 }
            falling = false
            previous = value
        } else if value < previous - 1 {
            falling = true
            previous = value
        }
    }
    if climbs == 0 {
        print(String(format: "✓ %-26@ falls away smoothly from the centre",
                     "a blurred dot" as NSString))
    } else {
        failures += 1
        print("✗ the blurred dot brightens again \(climbs) time(s) on the way out — "
              + "that is a ring of tap copies, not a blur")
    }
} else {
    failures += 1
    print("✗ blurred dot: produced no image")
}
try? FileManager.default.removeItem(at: dotURL)

// MARK: - The screen itself
//
// The CRT pass is the one effect here whose whole job is a pattern too fine to
// see in a screenshot, which makes it exactly the sort of thing to measure
// rather than look at. Each of these asks for a consequence that could only
// come from the pass doing what it says.

/// Mean brightness of every row, across the middle of the frame.
///
/// The middle, because the vignette and the curve both eat the edges, and a
/// scanline measured through them is measuring those instead.
func rowMeans(_ image: CGImage) -> [Double]? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    let from = w / 4, to = w * 3 / 4
    return (0..<h).map { row in
        var total = 0.0
        for column in from..<to {
            let o = (row * w + column) * 4
            total += (0.299 * Double(px[o]) + 0.587 * Double(px[o + 1])
                      + 0.114 * Double(px[o + 2])) / 255
        }
        return total / Double(to - from)
    }
}

/// How strongly the rows repeat at a given period.
///
/// Rows are put into `period` buckets by their position, and the answer is the
/// spread between the brightest bucket and the dimmest. A raster at that exact
/// period puts every dark row in one bucket and every bright row in another, so
/// the spread is wide; at any period that does not divide it the dark and
/// bright rows mix evenly into every bucket and the spread collapses.
func periodicity(_ rows: [Double], period: Int) -> Double {
    guard period > 1, rows.count > period * 4 else { return 0 }
    var totals = [Double](repeating: 0, count: period)
    var counts = [Double](repeating: 0, count: period)
    for (index, value) in rows.enumerated() {
        totals[index % period] += value
        counts[index % period] += 1
    }
    let means = zip(totals, counts).map { $0 / max(1, $1) }
    let overall = rows.reduce(0, +) / Double(rows.count)
    guard overall > 0.0001 else { return 0 }
    return ((means.max() ?? 0) - (means.min() ?? 0)) / overall
}

// A tube with nothing on it but scanlines: no curve to bend the rows out of
// true, no mask, no vignette, no flicker to move the brightness between frames.
let bareTube = "numColumns=60&skipIntro=true&crt=true&crtCurvature=0&crtVignette=0"
    + "&crtMask=none&crtFlicker=0&crtAfterglow=0&crtScanlineStrength=1&crtBeamBloom=0"

/// The shortest period the rows really repeat at.
///
/// Not the strongest, which is a different question and the wrong one: a raster
/// every three rows also repeats every six and every nine, so asking which
/// period scores highest can be answered by any multiple of the truth. A first
/// version of this compared six against four and passed happily while the
/// shader was drawing stripes at three — the bug was drawing a harmonic of what
/// was asked for, and the test was looking straight at it.
///
/// So: find the best score across the range, then take the *shortest* period
/// that comes close to it. That is the fundamental, and it is the only one that
/// cannot be reached by a raster at some other spacing.
func dominantPeriod(_ rows: [Double], within range: ClosedRange<Int> = 2...16) -> Int? {
    let scores = range.map { (period: $0, score: periodicity(rows, period: $0)) }
    guard let best = scores.map({ $0.score }).max(), best > 0.15 else { return nil }
    return scores.first { $0.score > best * 0.75 }?.period
}

// Measured against the same rain with the raster switched off, row for row.
//
// The rain is not flat, and its own light lands where it likes: a row that
// happens to hold a bright drop reads bright whatever the raster does. Dividing
// the two frames cancels all of that, because the capture is deterministic and
// both frames hold exactly the same rain — what is left is the raster alone.
//
// Which is not a nicety. Scoring the lit frame directly, longer periods win by
// having fewer rows in each bucket to average the rain's noise away, and the
// first version of this reported a raster every eight rows when it was every
// four.
let unlit = renderFrame(bareTube + "&crtScanlineStrength=0", width: 480, height: 300)
    .flatMap(rowMeans)

for spacing in [4, 6] {
    checks += 1
    if let frame = renderFrame(bareTube + "&crtScanlineSpacing=\(spacing)",
                               width: 480, height: 300),
       let lit = rowMeans(frame), let unlit, unlit.count == lit.count {
        let profile = zip(lit, unlit).map { ($0 + 0.002) / ($1 + 0.002) }
        let found = dominantPeriod(profile)
        if found == spacing {
            print(String(format: "✓ %-26@ every %d rows, as asked",
                         "the raster keeps its pitch" as NSString, spacing))
        } else {
            failures += 1
            print("✗ the raster is at \(found.map(String.init) ?? "no") rows, "
                  + "not the \(spacing) it was given")
        }
    } else {
        failures += 1
        print("✗ scanline pitch at \(spacing): produced no image")
    }
}

/// Mean brightness of a box in **linear light**.
///
/// The mask's compensation is a promise about light, not about pixel values,
/// and sRGB is not proportional to light. Averaging the encoded values instead
/// says an exactly compensated mask lost nearly half of it: two channels go to
/// nothing and the third is multiplied by three, and encoding turns that triple
/// into about 1.57 rather than 3. The arithmetic is right; measuring it in the
/// wrong space is what makes it look wrong.
func meanLinear(_ image: CGImage, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Double? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    func linear(_ byte: UInt8) -> Double {
        let c = Double(byte) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    var total = 0.0
    var counted = 0
    for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
        for column in Int(x.lowerBound * Double(w))..<Int(x.upperBound * Double(w)) {
            let o = (row * w + column) * 4
            total += 0.2126 * linear(px[o]) + 0.7152 * linear(px[o + 1])
                   + 0.0722 * linear(px[o + 2])
            counted += 1
        }
    }
    return counted == 0 ? nil : total / Double(counted)
}

// The mask throws away two channels in three at every pixel. Compensation gives
// that light back at the mask's own mean, so the picture should come out with
// much the same light in it as it went in — not two thirds of it.
checks += 1
// Half strength, not full: at full strength two channels go to zero and the
// third is tripled, and anything already above a third of full clips on the way
// out. Clipping is a real loss and no amount of gain gets it back, so measuring
// compensation there measures clipping instead.
let maskable = "numColumns=60&skipIntro=true&crt=true&crtCurvature=0&crtVignette=0"
    + "&crtFlicker=0&crtAfterglow=0&crtScanlineStrength=0&crtMaskStrength=0.5&crtMaskPitch=3"
if let plain = renderFrame(maskable + "&crtMask=none", width: 480, height: 300),
   let masked = renderFrame(maskable + "&crtMask=aperture", width: 480, height: 300),
   let before = meanLinear(plain, x: 0.2...0.8, y: 0.2...0.8),
   let after = meanLinear(masked, x: 0.2...0.8, y: 0.2...0.8), before > 0.001 {
    let kept = after / before
    // Without the gain this lands near 0.67: a third of the light thrown away
    // at half strength, and nothing given back.
    if kept > 0.85, kept < 1.2 {
        print(String(format: "✓ %-26@ %.0f%% of the light kept",
                     "the mask pays its light back" as NSString, kept * 100))
    } else {
        failures += 1
        print(String(format: "✗ the mask lost or gained light it should not have "
                     + "(%.3f against %.3f, %.0f%%)", after, before, kept * 100))
    }
} else {
    failures += 1
    print("✗ mask compensation: produced no image")
}

// A curved face that is not being stretched to fill the screen has to leave the
// corners behind. Measured against the same frame with no curve, so this is
// about the geometry and not about the vignette.
checks += 1
let curveTest = "numColumns=60&skipIntro=true&crt=true&crtVignette=0&crtMask=none"
    + "&crtFlicker=0&crtAfterglow=0&crtScanlineStrength=0&crtFillScreen=false"
if let flat = renderFrame(curveTest + "&crtCurvature=0", width: 480, height: 300),
   let curved = renderFrame(curveTest + "&crtCurvature=1", width: 480, height: 300),
   let flatCorner = meanBrightness(flat, x: 0.0...0.06, y: 0.0...0.08),
   let curvedCorner = meanBrightness(curved, x: 0.0...0.06, y: 0.0...0.08),
   let curvedMiddle = meanBrightness(curved, x: 0.4...0.6, y: 0.4...0.6) {
    let cornerWentDark = curvedCorner < flatCorner * 0.5
    let middleSurvived = curvedMiddle > 0.01
    if cornerWentDark && middleSurvived {
        print(String(format: "✓ %-26@ corner %.3f from %.3f, middle %.3f",
                     "the curve leaves the corners" as NSString,
                     curvedCorner, flatCorner, curvedMiddle))
    } else {
        failures += 1
        print(String(format: "✗ curvature %@ (corner %.3f from %.3f, middle %.3f)",
                     cornerWentDark ? "took the middle with it" : "did not reach the corners",
                     curvedCorner, flatCorner, curvedMiddle))
    }
} else {
    failures += 1
    print("✗ curvature: produced no image")
}

// Filling the screen means the corners are *not* left behind, at the same
// curvature. The pair of them is the setting doing its job in both directions.
checks += 1
if let cropped = renderFrame(curveTest + "&crtCurvature=1", width: 480, height: 300),
   let filled = renderFrame("numColumns=60&skipIntro=true&crt=true&crtVignette=0"
                            + "&crtMask=none&crtFlicker=0&crtAfterglow=0"
                            + "&crtScanlineStrength=0&crtCurvature=1&crtFillScreen=true",
                            width: 480, height: 300),
   let croppedCorner = meanBrightness(cropped, x: 0.0...0.06, y: 0.0...0.08),
   let filledCorner = meanBrightness(filled, x: 0.0...0.06, y: 0.0...0.08) {
    if filledCorner > croppedCorner * 3 {
        print(String(format: "✓ %-26@ corner %.3f against %.3f cropped",
                     "filling reaches them again" as NSString, filledCorner, croppedCorner))
    } else {
        failures += 1
        print(String(format: "✗ filling the screen left the corners empty "
                     + "(%.3f against %.3f)", filledCorner, croppedCorner))
    }
} else {
    failures += 1
    print("✗ fill the screen: produced no image")
}

// Phosphor persistence keeps light from frames that have already gone, so a
// tube with a long afterglow is brighter than the same tube without one. There
// is no other way for that light to be there.
checks += 1
let glowTest = "numColumns=60&skipIntro=true&crt=true&crtCurvature=0&crtVignette=0"
    + "&crtMask=none&crtFlicker=0&crtScanlineStrength=0"
if let dark = renderFrame(glowTest + "&crtAfterglow=0", width: 480, height: 300),
   let lit = renderFrame(glowTest + "&crtAfterglow=3", width: 480, height: 300),
   let without = meanBrightness(dark, x: 0.1...0.9, y: 0.1...0.9),
   let with = meanBrightness(lit, x: 0.1...0.9, y: 0.1...0.9), without > 0.001 {
    if with > without * 1.15 {
        print(String(format: "✓ %-26@ %.3f against %.3f",
                     "the phosphor keeps glowing" as NSString, with, without))
    } else {
        failures += 1
        print(String(format: "✗ the afterglow added no light (%.3f against %.3f)",
                     with, without))
    }
} else {
    failures += 1
    print("✗ afterglow: produced no image")
}

// And with the tube off, nothing above it runs at all.
checks += 1
if let off = renderFrame("numColumns=60&skipIntro=true", width: 480, height: 300),
   let on = renderFrame("numColumns=60&skipIntro=true&crt=true", width: 480, height: 300),
   let plain = meanBrightness(off, x: 0.0...1.0, y: 0.0...1.0),
   let tube = meanBrightness(on, x: 0.0...1.0, y: 0.0...1.0),
   let changed = rms(off, on) {
    // Something, but not everything: a tube that came out black, or one that
    // changed nothing, are both failures and they look different from here.
    // Changed is measured pixel by pixel, not as the mean: the scanlines take
    // light and the afterglow and the mask's pay-back give it again, so a tube
    // that plainly reshapes the picture can leave its mean nearly where it was.
    if tube > 0.005, changed > 0.02 {
        print(String(format: "✓ %-26@ rms %.3f; mean %.3f against %.3f with it off",
                     "the tube changes the image" as NSString, changed, tube, plain))
    } else {
        failures += 1
        print(String(format: "✗ the tube %@ (rms %.3f; mean %.3f against %.3f)",
                     tube <= 0.005 ? "blacked the screen out" : "did nothing at all",
                     changed, tube, plain))
    }
} else {
    failures += 1
    print("✗ tube on and off: produced no image")
}

// MARK: - Faults in the signal
//
// Four effects that are off unless asked for, each with a signature nothing
// else here produces. The point of testing them by signature rather than by
// "the frame changed" is that any one of the four changes the frame; only one
// of them changes it in its own particular way.

/// Every pixel of a box, as bytes.
func pixels(_ image: CGImage) -> [UInt8]? {
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return px
}

/// How much neighbouring pixels differ, across a box. Grain raises it; nothing
/// else in the tube does, because everything else varies smoothly.
func roughness(_ image: CGImage, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Double? {
    guard let px = pixels(image) else { return nil }
    let w = image.width, h = image.height
    var total = 0.0
    var counted = 0
    for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
        for column in Int(x.lowerBound * Double(w))..<(Int(x.upperBound * Double(w)) - 1) {
            let o = (row * w + column) * 4
            total += abs(Double(px[o + 1]) - Double(px[o + 5])) / 255
            counted += 1
        }
    }
    return counted == 0 ? nil : total / Double(counted)
}

/// Mean of each channel separately, over the whole frame.
func channelMeans(_ image: CGImage) -> SIMD3<Double>? {
    guard let px = pixels(image) else { return nil }
    var total = SIMD3<Double>(0, 0, 0)
    let count = image.width * image.height
    for i in 0..<count {
        total += SIMD3(Double(px[i * 4]), Double(px[i * 4 + 1]), Double(px[i * 4 + 2]))
    }
    return total / Double(count) / 255
}

/// How far two frames differ per channel, pixel for pixel.
func channelDelta(_ a: CGImage, _ b: CGImage) -> SIMD3<Double>? {
    guard let pa = pixels(a), let pb = pixels(b), pa.count == pb.count else { return nil }
    var total = SIMD3<Double>(0, 0, 0)
    let count = a.width * a.height
    for i in 0..<count {
        total += SIMD3(abs(Double(pa[i * 4]) - Double(pb[i * 4])),
                       abs(Double(pa[i * 4 + 1]) - Double(pb[i * 4 + 1])),
                       abs(Double(pa[i * 4 + 2]) - Double(pb[i * 4 + 2])))
    }
    return total / Double(count) / 255
}

// A tube with its picture pulled away from the corners, so there is a patch of
// plain surround to measure the two effects that sit on the glass rather than
// on the picture.
let glassTube = "numColumns=60&skipIntro=true&crt=true&crtCurvature=1&crtFillScreen=false"
    + "&crtMask=none&crtFlicker=0&crtAfterglow=0&crtScanlineStrength=0&crtVignette=0"
let corner = 0.0...0.06
let cornerRows = 0.0...0.08

checks += 1
if let quiet = renderFrame(glassTube, width: 480, height: 300),
   let grainy = renderFrame(glassTube + "&crtNoise=1", width: 480, height: 300),
   let smooth = roughness(quiet, x: corner, y: cornerRows),
   let rough = roughness(grainy, x: corner, y: cornerRows) {
    // The surround is flat, so any roughness in it arrived with the grain.
    if rough > smooth + 0.02 {
        print(String(format: "✓ %-26@ %.4f against %.4f on plain glass",
                     "static sits on the glass" as NSString, rough, smooth))
    } else {
        failures += 1
        print(String(format: "✗ static did not grain the picture (%.4f against %.4f)",
                     rough, smooth))
    }
} else {
    failures += 1
    print("✗ static: produced no image")
}

checks += 1
if let dark = renderFrame(glassTube, width: 480, height: 300),
   let lit = renderFrame(glassTube + "&crtAmbient=1", width: 480, height: 300),
   let black = meanBrightness(dark, x: corner, y: cornerRows),
   let raised = meanBrightness(lit, x: corner, y: cornerRows) {
    // Light in the room falls on the whole face, switched off parts included,
    // so it shows up exactly where the picture is not.
    if raised > black + 0.03 {
        print(String(format: "✓ %-26@ %.3f against %.3f",
                     "room light lifts the black" as NSString, raised, black))
    } else {
        failures += 1
        print(String(format: "✗ room light did not reach the glass (%.3f against %.3f)",
                     raised, black))
    }
} else {
    failures += 1
    print("✗ room light: produced no image")
}

// Sync jitter moves whole scanlines sideways. Which means the frame changes a
// great deal pixel for pixel while each row keeps very nearly the light it had
// — a signature no other control here produces, and the reason this is not
// simply "the frame changed".
checks += 1
let flatTube = "numColumns=60&skipIntro=true&crt=true&crtCurvature=0&crtVignette=0"
    + "&crtMask=none&crtFlicker=0&crtAfterglow=0&crtScanlineStrength=0"
if let steady = renderFrame(flatTube, width: 480, height: 300),
   let torn = renderFrame(flatTube + "&crtJitter=1", width: 480, height: 300),
   let steadyRows = rowMeans(steady), let tornRows = rowMeans(torn),
   let delta = channelDelta(steady, torn) {
    let perPixel = (delta.x + delta.y + delta.z) / 3
    let perRow = zip(steadyRows, tornRows).map { abs($0 - $1) }.reduce(0, +)
        / Double(steadyRows.count)
    // A fifteenth, not a half. Made to wander vertically as well the row light
    // moves too, but only about a third as much as the pixels do — half was
    // loose enough to let that through, and a sideways shift really does leave
    // the rows almost exactly as they were.
    if perPixel > 0.02, perRow < perPixel * 0.15 {
        print(String(format: "✓ %-26@ %.3f per pixel, %.3f per row",
                     "jitter moves lines sideways" as NSString, perPixel, perRow))
    } else {
        failures += 1
        print(String(format: "✗ jitter %@ (%.3f per pixel, %.3f per row)",
                     perPixel <= 0.02 ? "did nothing" : "changed rows, not just their offsets",
                     perPixel, perRow))
    }
} else {
    failures += 1
    print("✗ sync jitter: produced no image")
}

// Colour fringing moves red and blue and leaves green where it is, which is
// what makes it fringing rather than a blur.
checks += 1
if let aligned = renderFrame(flatTube, width: 480, height: 300),
   let fringed = renderFrame(flatTube + "&crtRGBShift=1", width: 480, height: 300),
   let delta = channelDelta(aligned, fringed) {
    if delta.x > delta.y * 2, delta.z > delta.y * 2, delta.x > 0.002 {
        print(String(format: "✓ %-26@ red %.4f, green %.4f, blue %.4f",
                     "fringing moves red and blue" as NSString, delta.x, delta.y, delta.z))
    } else {
        failures += 1
        print(String(format: "✗ colour fringing moved the wrong channels "
                     + "(red %.4f, green %.4f, blue %.4f)", delta.x, delta.y, delta.z))
    }
} else {
    failures += 1
    print("✗ colour fringing: produced no image")
}

// MARK: - Loud enough to see
//
// Both of these shipped too weak to notice and had to be found by eye, which is
// the sort of thing a test should have caught first. So these do not ask
// whether the effect happens — they ask whether, at full, it is big enough to
// be worth having a control for.

checks += 1
if let still = renderFrame(flatTube + "&crtRoll=0", width: 480, height: 300),
   let rolling = renderFrame(flatTube + "&crtRoll=1&crtRollSpeed=0.2",
                             width: 480, height: 300),
   let flat = rowMeans(still), let barred = rowMeans(rolling), flat.count == barred.count {
    let profile = zip(barred, flat).map { ($0 + 0.002) / ($1 + 0.002) }
    let brightest = profile.max() ?? 1
    let darkest = profile.min() ?? 1
    if brightest > 1.3, darkest < 0.75 {
        print(String(format: "✓ %-26@ ×%.2f in the bar, ×%.2f ahead of it",
                     "the rolling bar is plain" as NSString, brightest, darkest))
    } else {
        failures += 1
        print(String(format: "✗ the rolling bar is too faint to see at full "
                     + "(×%.2f brightest, ×%.2f darkest)", brightest, darkest))
    }
} else {
    failures += 1
    print("✗ rolling bar: produced no image")
}

// Flicker is a change over time, so it takes two moments to see. Both are
// divided by the same moment with flicker off, which cancels the rain and
// leaves the flicker's own gain — and it has to have moved between them.
checks += 1
func meanAt(_ link: String, warmup: Int) -> Double? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config),
          let frame = renderer.renderOffscreen(width: 480, height: 300, time: 6,
                                               warmupFrames: warmup)
    else { return nil }
    return meanBrightness(frame, x: 0.1...0.9, y: 0.1...0.9)
}
// Several moments rather than two: the wobble is quick and irregular, so any
// one pair of frames can happen to catch it at the same height and say nothing
// about how far it swings. What matters is the spread across a run of them.
let moments = [200, 201, 202, 203, 204]
let gains = moments.compactMap { warmup -> Double? in
    guard let lit = meanAt(flatTube + "&crtFlicker=1", warmup: warmup),
          let plain = meanAt(flatTube + "&crtFlicker=0", warmup: warmup), plain > 0.001
    else { return nil }
    return lit / plain
}
if gains.count == moments.count, let high = gains.max(), let low = gains.min() {
    let swing = high - low
    if swing > 0.15 {
        print(String(format: "✓ %-26@ ×%.2f to ×%.2f across five frames",
                     "flicker is plain to see" as NSString, low, high))
    } else {
        failures += 1
        print(String(format: "✗ flicker is too small to notice at full "
                     + "(×%.2f to ×%.2f, a swing of %.0f%%)", low, high, swing * 100))
    }
} else {
    failures += 1
    print("✗ flicker: produced no image")
}

// MARK: - Switching a group off, and fading the lot
//
// A group switch has to silence its own group and leave the others working,
// which is a different claim from "the frame changed" and the only one worth
// testing: a switch that turned everything off would pass the weaker one.

// Curve and raster both on, so each can be looked for while the other is
// switched off underneath it.
let twoGroups = "numColumns=60&skipIntro=true&crt=true&crtCurvature=1&crtFillScreen=false"
    + "&crtVignette=0&crtMask=none&crtFlicker=0&crtAfterglow=0&crtNoise=0&crtAmbient=0"
    + "&crtScanlineSpacing=4&crtScanlineStrength=1&crtBeamBloom=0"

checks += 1
if let everything = renderFrame(twoGroups, width: 480, height: 300),
   let noRaster = renderFrame(twoGroups + "&crtRaster=false", width: 480, height: 300),
   let unlit = renderFrame(twoGroups + "&crtScanlineStrength=0", width: 480, height: 300),
   let litRows = rowMeans(everything), let hushedRows = rowMeans(noRaster),
   let flatRows = rowMeans(unlit) {
    let withRaster = dominantPeriod(zip(litRows, flatRows).map { ($0 + 0.002) / ($1 + 0.002) })
    let withoutRaster = dominantPeriod(
        zip(hushedRows, flatRows).map { ($0 + 0.002) / ($1 + 0.002) })
    // The curve is in the other group, so it has to survive the raster going.
    let corner = meanBrightness(noRaster, x: 0.0...0.06, y: 0.0...0.08) ?? 1
    if withRaster == 4, withoutRaster == nil, corner < 0.05 {
        print(String(format: "✓ %-26@ raster gone, curve still there (corner %.3f)",
                     "a group switch is its own" as NSString, corner))
    } else {
        failures += 1
        print("✗ switching the raster off \(withoutRaster == nil ? "took the curve with it" : "left the scanlines")"
              + " (period \(withRaster.map(String.init) ?? "none") → "
              + "\(withoutRaster.map(String.init) ?? "none"), corner \(corner))")
    }
} else {
    failures += 1
    print("✗ group switches: produced no image")
}

checks += 1
if let curved = renderFrame(twoGroups, width: 480, height: 300),
   let flat = renderFrame(twoGroups + "&crtTube=false", width: 480, height: 300),
   let curvedCorner = meanBrightness(curved, x: 0.0...0.06, y: 0.0...0.08),
   let flatCorner = meanBrightness(flat, x: 0.0...0.06, y: 0.0...0.08),
   let flatRows = rowMeans(flat),
   let unlitRows = rowMeans(renderFrame(twoGroups + "&crtTube=false&crtScanlineStrength=0",
                                        width: 480, height: 300) ?? flat) {
    // The mirror of the check above: the curve goes, the raster stays.
    let stillRastered =
        dominantPeriod(zip(flatRows, unlitRows).map { ($0 + 0.002) / ($1 + 0.002) })
    if flatCorner > curvedCorner * 3, stillRastered == 4 {
        print(String(format: "✓ %-26@ curve gone, raster still there (%.3f from %.3f)",
                     "and so is the other" as NSString, flatCorner, curvedCorner))
    } else {
        failures += 1
        print("✗ switching the tube off \(stillRastered == 4 ? "did not flatten it" : "took the raster with it")"
              + " (corner \(flatCorner) from \(curvedCorner))")
    }
} else {
    failures += 1
    print("✗ the tube switch: produced no image")
}

// The fade is arithmetic, and checked moment by moment in the panel tests. What
// is checked here is that it reaches the screen at all: the same tube at three
// moments of one departure, which has to be a tube, then part of one, then not
// there — and "not there" has to mean identical to no tube at all, since that
// is the point at which the pass stops being drawn.
checks += 1
//
// Faded on the raster rather than on the curve, because distance from the plain
// frame saturates against geometry: half a warp still carries a glyph clear of
// where it was, so a half-faded curve is very nearly as far from the plain rain
// as a whole one. Scanline strength is the one part of this that a half of
// means half of.
let departing = "numColumns=60&skipIntro=true&crt=true&crtCurvature=0&crtVignette=0"
    + "&crtMask=none&crtScanlineSpacing=4&crtScanlineStrength=1&crtBeamBloom=0"
    + "&crtFadeOutAt=4&crtFadeOut=4&crtFlicker=0&crtAfterglow=0"
func frameAt(_ link: String, seconds: Float) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    return renderer.renderOffscreen(width: 480, height: 300, time: seconds, warmupFrames: 200)
}
// Measured as distance from the same rain with no tube at all, at each moment.
//
// Not by brightness at the corner, which was the first attempt and is not
// monotonic: the lit surround of a tube is *brighter* than the plain rain
// behind it there, so the corner goes down as the tube leaves in some places
// and up in others. How far the frame is from having no tube is the thing that
// only ever falls.
let plainAgain = "numColumns=60&skipIntro=true"
let distances = [Float(3), 6, 9].map { moment -> Double? in
    guard let lit = frameAt(departing, seconds: moment),
          let bare = frameAt(plainAgain, seconds: moment),
          let d = channelDelta(lit, bare) else { return nil }
    return (d.x + d.y + d.z) / 3
}
if let full = distances[0], let half = distances[1], let none = distances[2] {
    // Falls the whole way, and "gone" means the frame is the untouched one —
    // which it can only be because the pass stops being drawn at all.
    if full > half + 0.005, half > none + 0.005, none < 0.0005 {
        print(String(format: "✓ %-26@ %.3f → %.3f → %.4f from the plain rain",
                     "the tube fades away" as NSString, full, half, none))
    } else {
        failures += 1
        print(String(format: "✗ the departure %@ (%.3f → %.3f → %.4f)",
                     none >= 0.0005 ? "left something behind" : "did not go in order",
                     full, half, none))
    }
} else {
    failures += 1
    print("✗ fading out: produced no image")
}

// Text in the corridor is checked in Tests/GridText, which can see where a
// phrase lands rather than only whether the frame changed. A render check was
// tried here and reported nothing drawn at 640×400 with sixty columns, while a
// full-size capture at ninety columns plainly showed the phrase — so the check
// was measuring something about the harness, not about the feature, and a test
// nobody can explain is worse than none.

// MARK: - Every quad reads its own cell

// Volumetric mode reads each cell's state once in the vertex shader and hands
// it down, so the one coordinate it asks for decides which cell a whole quad
// draws. Get it wrong by a hair and the quad draws its neighbour: rows of the
// rain came out doubled, and "WAKE UP NEO" came out "WAKK UP NEO", each wrong
// letter a copy of the one above it.
//
// The arithmetic below is what the GPU does for a nearest sample — the texel is
// floor(uv × size) — with `quadSize` the rounded Float the renderer sends. It
// is here rather than in a comment because the failure is invisible at the
// default eighty rows and only appears at sizes like 100, 200 and 400, which is
// exactly why it survived so long.
func mistakenCells(gridSize n: Int, aimingAt offset: Float) -> Int {
    let quadSize = Float(1) / Float(n)
    var wrong = 0
    for cell in 0..<n {
        let uv = (Float(cell) + offset) * quadSize
        if Int((uv * Float(n)).rounded(.down)) != cell { wrong += 1 }
    }
    return wrong
}

checks += 1
let sizes = 1...4096
let centreMisses = sizes.reduce(0) { $0 + mistakenCells(gridSize: $1, aimingAt: 0.5) }
let cornerSizes = sizes.filter { mistakenCells(gridSize: $0, aimingAt: 0.0) > 0 }
if centreMisses == 0, cornerSizes.count > 1000 {
    print("✓ each quad reads its own cell  centre of the cell never misses, "
          + "its corner misses at \(cornerSizes.count) of \(sizes.count) grid sizes")
} else {
    failures += 1
    print("✗ cell sampling: \(centreMisses) cells missed aiming at the centre, "
          + "and the corner missed at only \(cornerSizes.count) sizes")
}

// And that `rainVertex` still aims there. Reading the source is blunt, but the
// arithmetic above cannot see the shader, and a render check cannot either: the
// bug moves glyphs between cells without changing how much light is on screen.
checks += 1
let shaderPath = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"]
    .map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
    .map { $0.appendingPathComponent("Shaders/Rain.metal").path }
    ?? "Shaders/Rain.metal"
if let source = try? String(contentsOfFile: shaderPath, encoding: .utf8) {
    if source.contains("float2 stateUV = (aPosition + 0.5) * u.quadSize;") {
        print("✓ the shader aims at the centre  rainVertex samples cell centres")
    } else {
        failures += 1
        print("✗ rainVertex no longer samples cell centres — quads will read the cell above")
    }
} else {
    failures += 1
    print("✗ could not read \(shaderPath)")
}

// MARK: - The near columns blur, and blur smoothly
//
// Depth belongs to the **column** in this renderer: one hash of the column
// index decides it, so a column slides forward as a body. That is what lets a
// band of depth be drawn into a target of its own and blurred as a picture,
// exactly as a faux-3D sheet is — and it is why the blur no longer happens
// inside the glyph, where light could never cross a cell boundary.
//
// Four bands cover the near range, overlapping by half their width so a column
// is always shared between two of them, with shares that sum to one. The three
// things that can go wrong are all checked below: it might not blur, it might
// lose or gain light on the way between bands, and it might step.

/// How much the picture *bends*, over its lit parts.
///
/// The second difference, not the first. A blur and a stack of copies both have
/// gradients everywhere, so `roughness` above cannot tell them apart — it reads
/// 0.0019 against 0.0018 on the two kernels, which is noise. What separates
/// them is curvature: a smooth blur has almost none, and every ghosted copy
/// puts a crease at its own edge. Same frames, 0.0089 against 0.0076.
func curvature(_ image: CGImage, threshold: Double) -> Double? {
    guard let px = pixels(image) else { return nil }
    let w = image.width, h = image.height
    func lit(_ x: Int, _ y: Int) -> Double {
        let o = (y * w + x) * 4
        return (0.2126 * Double(px[o]) + 0.7152 * Double(px[o + 1])
                + 0.0722 * Double(px[o + 2])) / 255
    }
    var total = 0.0
    var counted = 0
    for y in 1..<(h - 1) {
        for x in 1..<(w - 1) {
            let here = lit(x, y)
            guard here > threshold else { continue }
            total += abs(lit(x - 1, y) + lit(x + 1, y) - 2 * here)
                + abs(lit(x, y - 1) + lit(x, y + 1) - 2 * here)
            counted += 1
        }
    }
    return counted == 0 ? nil : total / Double(counted)
}

// A scene with columns spread through the corridor, so both halves are
// represented: near ones to blur, far ones that must not change.
let nearScene = "version=classic&font=matrixcode&volumetric=true&numColumns=16"
    + "&forwardSpeed=0.12&density=1&fallSpeed=0.3&ditherMagnitude=0&bloomStrength=0"
    + "&nearBlurFrom=0.3&nearBlur="
let plainFrame = renderFrame(nearScene + "0", width: 800, height: 600)
let softFrame = renderFrame(nearScene + "1", width: 800, height: 600)

checks += 1
if let plain = plainFrame, let soft = softFrame,
   let plainBend = curvature(plain, threshold: 0.05),
   let softBend = curvature(soft, threshold: 0.05) {
    // Most of the corridor is left sharp, so this is nowhere near a fully
    // blurred frame — the near columns are simply the big ones, and they carry
    // most of the picture's detail.
    //
    // The bar is set where it is because a band drawn and *not* blurred is not
    // fully sharp either: it is rendered at half size and scaled back up, which
    // softens it on its own. This scene reads 0.65 of the sharp frame's
    // curvature when it works, 0.75 with the Gaussian taken out, and 0.77 with
    // the bands tiling instead of handing over.
    if softBend < plainBend * 0.70 {
        print(String(format: "✓ the near columns blur  bends %.4f against %.4f sharp",
                     softBend, plainBend))
    } else {
        failures += 1
        print(String(format: "✗ blurring the near columns barely changed anything  "
                     + "%.4f against %.4f", softBend, plainBend))
    }
} else {
    failures += 1
    print("✗ could not render the near-blur frames")
}

// And the cross-fade hands light over rather than dropping it. Every band edge
// but the last has a neighbour ramping up as it ramps down, so the shares add
// to one; the last edge is at the lens, where nothing takes over, and a column
// deliberately fades out over that final stretch — about a quarter of it. That
// is the loss this check is prepared to accept and no more. A ramp that is
// wrong anywhere else loses or doubles far more than a quarter, which is what
// it is really watching for.
checks += 1
if let plain = plainFrame, let soft = softFrame,
   let before = meanBrightness(plain, x: 0...1, y: 0...1),
   let after = meanBrightness(soft, x: 0...1, y: 0...1), before > 0 {
    let kept = after / before
    if kept > 0.65 && kept < 1.1 {
        print(String(format: "✓ and hand their light over  %.1f%% of it kept", kept * 100))
    } else {
        failures += 1
        print(String(format: "✗ blurring the near columns changes the light  %.1f%%",
                     kept * 100))
    }
} else {
    failures += 1
    print("✗ could not weigh the near-blur frames")
}

// Nothing steps. A column crossing from one band to the next without the
// cross-fade changes blur width in one go, and the picture jumps.
//
// **The scene is held completely still and the bands are moved instead.** With
// nothing falling, nothing cycling and nothing advancing, every column sits at
// a fixed depth, and nudging where the blur starts slides the band edges under
// them. Consecutive frames then differ *only* by the blur, which is the whole
// point: measured the obvious way — letting the rain move and watching the
// frame-to-frame change — a column's step is a pixel or two against the
// enormous smooth change of columns growing as they approach, and bands that
// tile measure the same as bands that hand over. Three sizes and speeds were
// tried before it was the confound, not the sensitivity, that had to give.
func blurJumpiness(_ link: (Double) -> String) -> Double? {
    var frames: [[UInt8]] = []
    for step in 0..<14 {
        let from = 0.30 + Double(step) * 0.01
        guard let frame = renderFrame(link(from), width: 480, height: 360),
              let px = pixels(frame) else { continue }
        frames.append(px)
    }
    guard frames.count >= 10 else { return nil }
    var changes: [Double] = []
    for i in 1..<frames.count {
        let a = frames[i - 1], b = frames[i]
        var total = 0.0
        for j in stride(from: 0, to: min(a.count, b.count), by: 4) {
            total += abs(Double(a[j]) - Double(b[j]))
        }
        changes.append(total / Double(a.count / 4) / 255)
    }
    // Against the *mean*, not the median. Bands that tile leave most nudges
    // changing nothing at all — no column crossed an edge — and a few changing
    // a great deal, so the median is zero and the ratio is undefined. That
    // shape is itself the failure, and a mean sees it.
    let mean = changes.reduce(0, +) / Double(changes.count)
    guard mean > 0 else { return nil }
    return (changes.max() ?? 0) / mean
}

let stillScene = "version=classic&font=matrixcode&volumetric=true&numColumns=24"
    + "&fallSpeed=0&cycleSpeed=0&forwardSpeed=0&density=1&ditherMagnitude=0"
    + "&bloomStrength=0&skipIntro=true"

checks += 1
if let jumpiness = blurJumpiness({ "\(stillScene)&nearBlur=1&nearBlurFrom=\($0)" }) {
    // Under a hand-over the picture slides: the largest nudge stays close to
    // the typical one. Bands that tile put a whole column's change of blur into
    // a single nudge.
    if jumpiness < 2.5 {
        print(String(format: "✓ and do not step  the worst nudge moves %.2f× the typical one",
                     jumpiness))
    } else {
        failures += 1
        print(String(format: "✗ the blur jumps between bands  worst nudge %.2f× the typical",
                     jumpiness))
    }
} else {
    failures += 1
    print("✗ could not render the still sequence")
}

// Off is off: with the threshold at the lens there is nothing nearer than it,
// so the frame has to match one rendered with the blur switched off outright.
checks += 1
if let off = renderFrame(nearScene + "0", width: 400, height: 300),
   let none = renderFrame("version=classic&font=matrixcode&volumetric=true&numColumns=16"
                          + "&forwardSpeed=0.12&density=1&fallSpeed=0.3&ditherMagnitude=0"
                          + "&bloomStrength=0&nearBlurFrom=0.99&nearBlur=1",
                          width: 400, height: 300),
   let a = meanBrightness(off, x: 0...1, y: 0...1),
   let b = meanBrightness(none, x: 0...1, y: 0...1), a > 0 {
    if abs(a - b) / a < 0.02 {
        print("✓ and cost nothing when switched off")
    } else {
        failures += 1
        print(String(format: "✗ the blur is doing something when it should not  %.4f vs %.4f",
                     a, b))
    }
} else {
    failures += 1
    print("✗ could not render the switched-off frames")
}

// The curve bends the ramp between the two ends without moving either of them.
// A band's radius is its distance along the near range raised to a power of 3
// — a cube root at -1, a cube at +1 — so at -1 the blur has arrived by the time
// a column is halfway in and at +1 it is still gathering. Every band but the
// nearest is therefore softer at -1 than at +1, and the frame bends less.
checks += 1
if let early = renderFrame(nearScene + "1&nearBlurCurve=-1", width: 800, height: 600),
   let late = renderFrame(nearScene + "1&nearBlurCurve=1", width: 800, height: 600),
   let earlyBend = curvature(early, threshold: 0.05),
   let lateBend = curvature(late, threshold: 0.05) {
    if earlyBend < lateBend * 0.95 {
        print(String(format: "✓ and the curve bends the ramp  %.4f early against %.4f late",
                     earlyBend, lateBend))
    } else {
        failures += 1
        print(String(format: "✗ nearBlurCurve changed little or nothing  %.4f against %.4f",
                     earlyBend, lateBend))
    }
} else {
    failures += 1
    print("✗ could not render the curved-ramp frames")
}

// Past the slider's end. The knob stops at 1 because 1 is the most anyone wants
// by hand; the box takes up to 8, and the point of the headroom is that a near
// column can be smeared away rather than merely softened. The kernel's tap
// count is capped, but its spacing is always the radius over that cap and its
// width is the radius over three — so the Gaussian is sampled just as finely at
// 8 as at 1, and this is checking that the picture survives the trip.
checks += 1
if let soft = softFrame, let smear = renderFrame(nearScene + "6", width: 800, height: 600),
   let softBend = curvature(soft, threshold: 0.05),
   let smearBend = curvature(smear, threshold: 0.05),
   let light = meanBrightness(smear, x: 0...1, y: 0...1) {
    // A tenth, not a half. Everything further off than the threshold is left
    // sharp however hard the near columns are smeared, and once the near ones
    // have gone soft the frame's remaining curvature is theirs — so this
    // measure has a floor it approaches rather than a zero it reaches. It
    // reads 0.65 of the sharp frame at a blur of 1 and 0.53 at 6.
    if smearBend < softBend * 0.9 && light > 0.005 {
        print(String(format: "✓ and goes on past the slider  bends %.4f at 6 against "
                     + "%.4f at 1, still lit", smearBend, softBend))
    } else {
        failures += 1
        print(String(format: "✗ a blur of 6 did not smear, or smeared the frame away  "
                     + "%.4f against %.4f, light %.4f", smearBend, softBend, light))
    }
} else {
    failures += 1
    print("✗ could not render the heavily blurred frame")
}

// MARK: - A blurred sheet keeps its light, and so crosses its cells
//
// The rain draws one glyph per cell, and a blur inside the cell could not leave
// it: the neighbouring cell of the atlas holds an unrelated character, so a tap
// landing there had to return nothing. Every blurred glyph was therefore
// clipped to its own square and, at any real blur, the squares tiled the
// screen. That is what the sheet blur was written to end.
//
// The seam is the symptom; the mechanism is that light which should have
// crossed a boundary was thrown away instead. So the measurement is of the
// **light**, which is unambiguous: a blur that spreads a sheet without losing
// any of it has to be spreading it past the cells. Clipping a disc and then
// dividing by the full weight is precisely how the light went missing.
//
// Measured through the palette, which is a curve — so the number is not the
// light itself, only a monotone function of it. That is enough: light that
// never arrives cannot be brought back by a curve. The obvious dodge, asking
// for `effect=none` to see the rain raw, is a trap — that setting does not show
// the rain, it shows the *debug view*, and every measurement taken through it
// is of something else entirely.
let sheetScene = "layers=0&frontLayer=true&frontScale=0.15&frontBrightness=1.4"
    + "&numColumns=60&ditherMagnitude=0&bloomStrength=0&frontBlur="

checks += 1
if let plain = renderFrame(sheetScene + "0", width: 900, height: 560),
   let blurred = renderFrame(sheetScene + "1", width: 900, height: 560),
   let before = meanBrightness(plain, x: 0...1, y: 0...1),
   let after = meanBrightness(blurred, x: 0...1, y: 0...1), before > 0 {
    let kept = after / before
    // Over 100%, again because of the curve: a blurred sheet lights pixels that
    // were dark, where the palette is steepest. Clipping the blur to the cells
    // costs about eleven points of that and lands under one.
    if kept > 1.0 {
        print(String(format: "✓ a blurred sheet keeps its light  %.1f%% of it", kept * 100))
    } else {
        failures += 1
        print(String(format: "✗ blurring a sheet loses light at the cell edges  %.1f%% kept",
                     kept * 100))
    }
} else {
    failures += 1
    print("✗ could not render the blurred sheet")
}

// MARK: - A version that isolates its glint, set against a glyph set with none
//
// Only the resurrections glyph set carries a second atlas saying which part of
// each glyph is the shiny part. Isolating the glint belongs to the version —
// trinity, morpheus and bugs all ask for it — so any of those three against
// any other glyph set asks for an atlas that does not exist. The missing
// texture used to resolve to a 1×1 placeholder, which reads as full coverage
// in every cell, and the screen filled with blown-out streaks. Measured as
// brightness, because that is what "blown out" means.

for version in ["trinity", "morpheus", "bugs"] {
    checks += 1
    let link = "version=\(version)&font=matrixcode&volumetric=false"
    guard let frame = renderFrame(link),
          let mean = meanBrightness(frame, x: 0.05...0.95, y: 0.05...0.95) else {
        failures += 1
        print("✗ \(version) with another glyph set would not render")
        continue
    }
    // Rain is mostly dark: a plain frame sits well under a fifth. The streaked
    // version measured over half, and looked it.
    if mean < 0.30 {
        print(String(format: "✓ %@ survives another glyph set  mean %.3f", version, mean))
    } else {
        failures += 1
        print(String(format: "✗ %@ blows out with another glyph set  mean %.3f", version, mean))
    }
}

// And the glyph set it was made for is untouched — the guard must not have
// simply switched the effect off everywhere.
checks += 1
if ConfigParams.build(link: "version=trinity").config.isolateGlint,
   !ConfigParams.build(link: "version=trinity&font=matrixcode").config.isolateGlint {
    print("✓ and keeps its glint on the glyph set that has one")
} else {
    failures += 1
    print("✗ the glint guard fires on the wrong glyph sets")
}

print("")
print("— a second picture replaces the first —")
//
// A chosen picture is copied next to the settings under the single name
// `background.<kind>`, so choosing a second picture of the same kind leaves
// the path unchanged. Decoded textures were cached by path alone, so the
// second choice handed back the first picture's texture: the panel accepted
// the new picture, stored it, and went on showing the old one.
//
// Written to one path on purpose — that is the case that broke.

func writePicture(_ url: URL, grey: Double) -> Bool {
    guard let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return false }
    context.setFillColor(red: CGFloat(grey), green: CGFloat(grey),
                         blue: CGFloat(grey), alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(
            url as CFURL, "public.png" as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

let onePath = FileManager.default.temporaryDirectory
    .appendingPathComponent("glyph-render-background.png")
let pictureLink = "background=file&numColumns=20&bloomStrength=0"
    + "&backgroundDim=0&url=" + onePath.path

checks += 1
if writePicture(onePath, grey: 0.05),
   let dark = renderFrame(pictureLink).flatMap({ meanBrightness($0, x: 0...1, y: 0...1) }),
   writePicture(onePath, grey: 0.95),
   let pale = renderFrame(pictureLink).flatMap({ meanBrightness($0, x: 0...1, y: 0...1) }) {
    // Near-black against near-white at the same path. Anything short of a
    // wholesale change means the first picture was served again.
    if pale - dark > 0.25 {
        print(String(format: "✓ a second picture at the same path is shown  %.3f → %.3f",
                     dark, pale))
    } else {
        failures += 1
        print(String(format: "✗ the picture is stuck on the first choice  %.3f → %.3f",
                     dark, pale))
    }
} else {
    failures += 1
    print("✗ could not render over a picture")
}

// And the cache still holds one texture for that picture, not one per
// picture ever chosen — the reason it was keyed by path in the first place.
// Counted within one colour space: the same file is legitimately decoded
// twice, once for the blurred backdrop and once for the effects that sample
// it without mixing texels.
checks += 1
let held = TextureLoader.cachedTextureCount(startingWith: "file:\(onePath.path)/true/")
if held == 1 {
    print("✓ and only the current one is kept")
} else {
    failures += 1
    print("✗ the picture cache is hoarding \(held) textures for one path")
}
try? FileManager.default.removeItem(at: onePath)

print("")
print("— a hostile link still renders —")
//
// The config tests prove the numbers come out sane. These prove the sane
// numbers are the ones that reach Metal, which is a different claim: a config
// built in code does not pass through the parameter table at all, and Metal
// does not throw when a texture descriptor is impossible — it asserts, and the
// process dies. So a failure here is not a red line in this list; it is the
// whole test binary going down, which is its own unmistakable signal.

for link in ["numColumns=0", "numColumns=-1", "numColumns=99999999",
             "resolution=0", "resolution=1e9", "density=1e9&volumetric=true",
             "numColumns=-1&volumetric=true&nearBlur=1",
             "layers=99&frontLayer=true&frontScale=1e9",
             "fps=-5", "bloomSize=1e9", "glyphHeightToWidth=0"] {
    checks += 1
    if renderFrame(link, width: 320, height: 200) != nil {
        print("✓ survives \(link)")
    } else {
        failures += 1
        print("✗ \(link) produced no frame")
    }
}

// And a config that never went near the parameter table. Presets, defaults and
// anything assembled in code reach the renderer directly, so the guard has to
// be at the point of use as well as at the door — this is the check that says
// so, and the only one that would notice if the second guard were removed.
for columns in [0, -1, 99_999_999] {
    checks += 1
    var handMade = MatrixConfig()
    handMade.numColumns = columns
    if let renderer = RainRenderer(layer: nil, config: handMade),
       renderer.renderOffscreen(width: 320, height: 200, time: 2, warmupFrames: 10) != nil {
        print("✓ survives a config built in code with numColumns \(columns)")
    } else {
        failures += 1
        print("✗ a config with numColumns \(columns) would not render")
    }
}

// MARK: - The tube's static
//
// Four things had to change together to make the old grey fizz look like snow:
// a blue-noise tile in place of a sin-hash, a grain bigger than one screen
// pixel, a cell wider than it is tall, and a distribution that goes sparse as
// the slider rises. Each is checked here against the thing it fixed.

print("")
print("— the tile the static is made of —")

/// Reads the committed blue-noise tile as one value per texel.
func noiseTile() -> [Double]? {
    let path = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"]
        .map { "\($0)/textures/bluenoise64.png" } ?? "Resources/textures/bluenoise64.png"
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let px = pixels(image), image.width == 64, image.height == 64 else { return nil }
    return (0..<(64 * 64)).map { Double(px[$0 * 4]) }
}

checks += 1
if let tile = noiseTile() {
    // Void and cluster ranks every texel exactly once, and sixteen ranks go to
    // a byte, so a correct tile is a permutation: all 256 values, 16 of each.
    // A subtly wrong implementation still makes a plausible grey square, and
    // this is the cheapest thing that says it is not one.
    var counts = [Int](repeating: 0, count: 256)
    for value in tile { counts[Int(value)] += 1 }
    if counts.allSatisfy({ $0 == 16 }) {
        print("✓ the tile is a permutation  all 256 values, 16 of each")
    } else {
        failures += 1
        print("✗ the tile is not a permutation  \(counts.filter { $0 != 16 }.count) "
              + "values appear other than 16 times")
    }
} else {
    failures += 1
    print("✗ could not read the blue-noise tile")
}

checks += 1
if let tile = noiseTile() {
    // And that it is *blue*: almost nothing in the lowest eighth of the
    // spectrum, which is the whole reason for going to the trouble. White
    // noise of this size puts about 1.2% of its energy there — the share of
    // the plane that circle covers — so a tenth of that is a wide margin and
    // still nowhere near what a hash would produce.
    let n = 64
    let mean = tile.reduce(0, +) / Double(n * n)
    var lowEnergy = 0.0, totalEnergy = 0.0
    for v in 0..<n {
        for u in 0..<n where !(u == 0 && v == 0) {
            var real = 0.0, imaginary = 0.0
            for y in 0..<n {
                for x in 0..<n {
                    let angle = -2 * Double.pi
                        * (Double(u * x) / Double(n) + Double(v * y) / Double(n))
                    let value = tile[y * n + x] - mean
                    real += value * cos(angle)
                    imaginary += value * sin(angle)
                }
            }
            let power = real * real + imaginary * imaginary
            let fu = Double(min(u, n - u)), fv = Double(min(v, n - v))
            totalEnergy += power
            if (fu * fu + fv * fv).squareRoot() / Double(n / 2) < 0.125 { lowEnergy += power }
        }
    }
    let share = totalEnergy > 0 ? lowEnergy / totalEnergy : 1
    if share < 0.0012 {
        print(String(format: "✓ and it is blue  %.4f%% of its energy is low, against "
                     + "1.2%% for white noise", share * 100))
    } else {
        failures += 1
        print(String(format: "✗ the tile is not blue noise  %.3f%% of its energy is low",
                     share * 100))
    }
} else {
    failures += 1
    print("✗ could not read the blue-noise tile")
}

print("")
print("— and the static made out of it —")

// The tube with nothing behind it. The palette is black at both ends and the
// cursor and glint are black too, so the frame is the static and nothing else
// — which is the only way to measure the grain rather than the rain.
let darkTube = "crt=true&crtFaults=true&crtScanlineStrength=0&crtMaskStrength=0"
    + "&crtCurvature=0&crtVignette=0&crtBezel=0&crtAmbient=0&crtFlicker=0&crtRoll=0"
    + "&palette=0,0,0,0,0,0,0,1&cursorColor=0,0,0&glintColor=0,0,0"
    + "&ditherMagnitude=0&bloomStrength=0&backgroundDim=0&crtNoise="

/// How much a pixel resembles its neighbour, one step away. 1 is identical,
/// 0 is unrelated. Bigger grains correlate further; a cell wider than it is
/// tall correlates further across than down.
func correlation(_ image: CGImage, dx: Int, dy: Int) -> Double? {
    guard let px = pixels(image) else { return nil }
    let w = image.width, h = image.height
    func lit(_ x: Int, _ y: Int) -> Double {
        let o = (y * w + x) * 4
        return (0.2126 * Double(px[o]) + 0.7152 * Double(px[o + 1])
                + 0.0722 * Double(px[o + 2])) / 255
    }
    var sum = 0.0, count = 0
    for y in 0..<(h - dy) {
        for x in 0..<(w - dx) { sum += lit(x, y); count += 1 }
    }
    guard count > 0 else { return nil }
    let mean = sum / Double(count)
    var covariance = 0.0, variance = 0.0
    for y in 0..<(h - dy) {
        for x in 0..<(w - dx) {
            let a = lit(x, y) - mean, b = lit(x + dx, y + dy) - mean
            covariance += a * b
            variance += a * a
        }
    }
    return variance > 0 ? covariance / variance : nil
}

checks += 1
if let fine = renderFrame(darkTube + "0.4&crtNoiseSize=1", width: 400, height: 300),
   let coarse = renderFrame(darkTube + "0.4&crtNoiseSize=6", width: 400, height: 300),
   let fineAcross = correlation(fine, dx: 1, dy: 0),
   let coarseAcross = correlation(coarse, dx: 1, dy: 0) {
    // A grain six pixels tall is nearly the same value as the pixel beside it;
    // a grain of one is not. Ignoring the setting leaves the two identical.
    if coarseAcross > fineAcross + 0.2 {
        print(String(format: "✓ the grain is the size it is asked for  %.2f neighbouring "
                     + "at six pixels against %.2f at one", coarseAcross, fineAcross))
    } else {
        failures += 1
        print(String(format: "✗ grain size changed little  %.2f against %.2f",
                     coarseAcross, fineAcross))
    }
} else {
    failures += 1
    print("✗ could not render the two grain sizes")
}

checks += 1
if let frame = renderFrame(darkTube + "0.4&crtNoiseSize=3", width: 400, height: 300),
   let across = correlation(frame, dx: 1, dy: 0),
   let down = correlation(frame, dx: 0, dy: 1) {
    // The beam sweeps sideways and the signal has a bandwidth, so snow is
    // short dashes. A square cell would make these two equal.
    if across > down + 0.1 {
        print(String(format: "✓ and lies along the scanline  %.2f across against %.2f down",
                     across, down))
    } else {
        failures += 1
        print(String(format: "✗ the grain is not smeared across  %.2f against %.2f",
                     across, down))
    }
} else {
    failures += 1
    print("✗ could not render the grain")
}

/// The share of a black frame that the static has lifted at all, and how
/// bright its brightest hundredth is.
func snowShape(_ image: CGImage) -> (lit: Double, peak: Double)? {
    guard let px = pixels(image) else { return nil }
    let n = image.width * image.height
    var values = (0..<n).map { Double(px[$0 * 4 + 1]) / 255 }   // green, the tallest channel
    values.sort()
    let above = values.filter { $0 > 0.02 }.count
    return (Double(above) / Double(n), values[Int(Double(n) * 0.99)])
}

checks += 1
if let full = renderFrame(darkTube + "1", width: 400, height: 300),
   let shape = snowShape(full) {
    // This is the fog test. The old static added a symmetric white noise of
    // fixed amplitude, so half of every black frame came up a uniform dim grey
    // and nothing in it was ever bright: about half the pixels lifted and a
    // top hundredth of 0.17. Sparse specks invert both numbers.
    if shape.lit < 0.3 && shape.peak > 0.3 {
        print(String(format: "✓ and goes sparse rather than foggy  %.0f%% of a black "
                     + "frame lifted, brightest hundredth at %.2f",
                     shape.lit * 100, shape.peak))
    } else {
        failures += 1
        print(String(format: "✗ the static fogs the black  %.0f%% lifted, brightest "
                     + "hundredth at %.2f", shape.lit * 100, shape.peak))
    }
} else {
    failures += 1
    print("✗ could not render the static at full")
}

checks += 1
if let amber = renderFrame(darkTube + "0.5&crtAfterglowColor=1,0.6,0.1",
                           width: 400, height: 300),
   let px = pixels(amber) {
    // Noise in the signal drives the beam, and the beam only knows one colour.
    let n = amber.width * amber.height
    var red = 0.0, blue = 0.0
    for i in 0..<n {
        red += Double(px[i * 4]); blue += Double(px[i * 4 + 2])
    }
    if red > blue * 2 {
        print(String(format: "✓ and takes the phosphor's colour  red %.1f against blue %.1f",
                     red / Double(n), blue / Double(n)))
    } else {
        failures += 1
        print(String(format: "✗ the static ignored the phosphor  red %.1f, blue %.1f",
                     red / Double(n), blue / Double(n)))
    }
} else {
    failures += 1
    print("✗ could not render the amber tube")
}

print("")
print("— the frame-rate counter —")
//
// Pairs of frames at the same moment with the counter on and off. The rain is
// deterministic, so everything but the counter cancels and what is left is the
// counter alone — the only way to see a readout against a screenful of glyphs.
//
// Two counters, and these checks have to know which is which. In flat rain it
// is written into the grid in the rain's own glyphs, a cell per digit, so it is
// small and `fpsSize` means nothing to it. In volumetric 3D a row of cells is
// torn across three depths, so there it is an overlay on the glass at whatever
// `fpsSize` says.

func counterFrame(_ link: String) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    return renderer.renderOffscreen(width: 480, height: 300, time: 6, warmupFrames: 120)
}

/// How much brighter a region is with the counter on than with it off.
func counterGain(_ link: String, x: ClosedRange<Double>,
                 y: ClosedRange<Double>) -> Double? {
    guard let lit = counterFrame(link + "&fpsCounter=true"),
          let dark = counterFrame(link + "&fpsCounter=false"),
          let a = meanBrightness(lit, x: x, y: y),
          let b = meanBrightness(dark, x: x, y: y) else { return nil }
    return a - b
}

// --- flat rain: written into the grid, a cell per digit -------------------

// Few columns, so a cell is a large enough share of the frame to measure.
let gridCounter = "numColumns=40&fpsInset=1"
let topRightCells = (x: 0.86...1.0, y: 0.0...0.22)
let bottomLeftCells = (x: 0.0...0.14, y: 0.78...1.0)

checks += 1
if let here = counterGain(gridCounter, x: topRightCells.x, y: topRightCells.y),
   let there = counterGain(gridCounter, x: bottomLeftCells.x, y: bottomLeftCells.y),
   here > 0.001, abs(there) < 0.0005 {
    print(String(format: "✓ %-40@ +%.4f here, %+.4f opposite",
                 "flat rain writes it into the grid" as NSString, here, there))
} else {
    failures += 1
    print("✗ the counter is not written into flat rain")
}

checks += 1
if let moved = counterGain(gridCounter + "&fpsCorner=bottomLeft",
                           x: bottomLeftCells.x, y: bottomLeftCells.y),
   let vacated = counterGain(gridCounter + "&fpsCorner=bottomLeft",
                             x: topRightCells.x, y: topRightCells.y),
   moved > 0.001, abs(vacated) < 0.0005 {
    print(String(format: "✓ %-40@ +%.4f there, %+.4f where it was",
                 "and in the corner asked for" as NSString, moved, vacated))
} else {
    failures += 1
    print("✗ fpsCorner does not move the grid counter")
}

// The inset counts cells here: one cell in at forty columns is a fortieth of
// the width, eight is a fifth, and this window holds the first and not the
// second.
checks += 1
let hardCorner = (x: 0.92...1.0, y: 0.0...0.10)
if let tight = counterGain(gridCounter, x: hardCorner.x, y: hardCorner.y),
   let loose = counterGain("numColumns=40&fpsInset=8", x: hardCorner.x, y: hardCorner.y),
   tight > 0.001, abs(loose) < 0.0005 {
    print(String(format: "✓ %-40@ +%.4f at 1 cell, %+.4f at 8",
                 "and the inset counts cells" as NSString, tight, loose))
} else {
    failures += 1
    print("✗ fpsInset does not move the grid counter inward")
}

// --- volumetric: an overlay on the glass ----------------------------------

let overlayCounter = "numColumns=60&volumetric=true&fpsSize=0.12&fpsInset=1"
let overlayCorner = (x: 0.55...0.99, y: 0.01...0.45)

checks += 1
if let here = counterGain(overlayCounter, x: overlayCorner.x, y: overlayCorner.y),
   here > 0.002 {
    print(String(format: "✓ %-40@ +%.4f",
                 "volumetric draws it on the glass" as NSString, here))
} else {
    failures += 1
    print("✗ the counter is not drawn in volumetric 3D")
}

// Through the tube, since the overlay is encoded before the CRT pass rather
// than over the top of it.
checks += 1
if let here = counterGain(overlayCounter + "&crt=true",
                          x: overlayCorner.x, y: overlayCorner.y), here > 0.002 {
    print(String(format: "✓ %-40@ +%.4f", "and inside the tube" as NSString, here))
} else {
    failures += 1
    print("✗ the overlay counter does not survive the tube")
}

// Twice the height is twice the width as well, so about four times the light.
// Only the overlay has a size of its own; a grid one is the size of a cell.
checks += 1
if let small = counterGain("numColumns=60&volumetric=true&fpsSize=0.06&fpsInset=1",
                           x: overlayCorner.x, y: overlayCorner.y),
   let large = counterGain("numColumns=60&volumetric=true&fpsSize=0.12&fpsInset=1",
                           x: overlayCorner.x, y: overlayCorner.y),
   small > 0.0005, large / small > 2.5 {
    print(String(format: "✓ %-40@ x%.1f for twice the height",
                 "and fpsSize is the overlay's alone" as NSString, large / small))
} else {
    failures += 1
    print("✗ fpsSize does not change how much the overlay draws")
}

print("")
print("— rings and waves —")
//
// A ripple is a difference between two frames of the same rain, so these are
// pairs again. Root-mean-square across the whole frame rather than a mean:
// the wave brightens as much as it dims — a sinc averages to nothing — so a
// mean would say a ripple that plainly bends the picture had done nothing at
// all.

func rms(_ a: CGImage, _ b: CGImage) -> Double? {
    guard let one = pixels(a), let two = pixels(b), one.count == two.count else { return nil }
    var total = 0.0
    for i in stride(from: 0, to: one.count, by: 4) {
        for channel in 0..<3 {
            let d = (Double(one[i + channel]) - Double(two[i + channel])) / 255
            total += d * d
        }
    }
    return (total / Double(one.count / 4 * 3)).squareRoot()
}

/// Steps the rain to just before the moment, sets a ripple off if asked, and
/// renders the rest. A still frame cannot be clicked, so this is the only way
/// to see one.
/// Every frame here goes the same way, clicked or not — two calls, stepped to
/// the same moments. The rain is stateful, so a baseline rendered in one call
/// while the clicked frame took two is not the same rain: the first version of
/// this measured a difference of 0.059 between two frames that should have
/// been identical, and every ripple below was being credited with it.
func rippleFrame(_ link: String, click: SIMD2<Float>? = nil,
                 at moment: Float = 6) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    _ = renderer.renderOffscreen(width: 320, height: 200, time: 5.6, warmupFrames: 140)
    if let click { renderer.addClickRipple(at: click) }
    return renderer.renderOffscreen(width: 320, height: 200, time: moment, warmupFrames: 10)
}

/// The same root-mean-square, over one box rather than the whole frame.
func rms(_ a: CGImage, _ b: CGImage,
         x: ClosedRange<Double>, y: ClosedRange<Double>) -> Double? {
    guard let one = pixels(a), let two = pixels(b), one.count == two.count else { return nil }
    let w = a.width, h = a.height
    var total = 0.0
    var counted = 0
    for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
        for column in Int(x.lowerBound * Double(w))..<Int(x.upperBound * Double(w)) {
            let i = (row * w + column) * 4
            for channel in 0..<3 {
                let d = (Double(one[i + channel]) - Double(two[i + channel])) / 255
                total += d * d
            }
            counted += 3
        }
    }
    return counted == 0 ? nil : (total / Double(counted)).squareRoot()
}

let quietLink = "numColumns=60&ringOnClick=false"
let waveLink = "numColumns=60&waveOnClick=true&waveAtPointer=true"
let ringLink = "numColumns=60&ringOnClick=true&ringAtPointer=true"
let clickCentre = SIMD2<Float>(0.5, 0.5)

checks += 1
if let plain = rippleFrame(quietLink, click: clickCentre),
   let waved = rippleFrame(waveLink, click: clickCentre),
   let moved = rms(plain, waved), moved > 0.01 {
    print(String(format: "✓ %-34@ rms %.3f", "a click sets off a wave" as NSString, moved))
} else {
    failures += 1
    print("✗ the wave does not change the picture")
}

// The two are different things, not two names for one: the ring lights cells
// in the rain's grid, the wave bends the finished frame.
checks += 1
if let ringed = rippleFrame(ringLink, click: clickCentre),
   let waved = rippleFrame(waveLink, click: clickCentre),
   let apart = rms(ringed, waved), apart > 0.01 {
    print(String(format: "✓ %-34@ rms %.3f", "and a ring is not a wave" as NSString, apart))
} else {
    failures += 1
    print("✗ ring and wave draw the same thing")
}

// Turned down, still there — and turned to nothing, gone. Both matter: an
// intensity that only worked at 1 would be a switch wearing a slider's clothes.
checks += 1
if let plain = rippleFrame(quietLink, click: clickCentre),
   let half = rippleFrame(waveLink + "&waveStrength=0.4", click: clickCentre),
   let full = rippleFrame(waveLink + "&waveStrength=1", click: clickCentre),
   let none = rippleFrame(waveLink + "&waveStrength=0", click: clickCentre),
   let softly = rms(plain, half), let hard = rms(plain, full), let off = rms(plain, none),
   softly > 0.004, hard > softly * 1.5, off < 0.002 {
    print(String(format: "✓ %-34@ %.3f at 0.4, %.3f at 1, %.3f at 0",
                 "intensity does what it says" as NSString, softly, hard, off))
} else {
    failures += 1
    print("✗ waveStrength does not scale the wave")
}

// Nobody clicked. This is the only kind the installed screensaver can show.
checks += 1
if let plain = rippleFrame(quietLink),
   let alone = rippleFrame("numColumns=60&waveEvery=0.5"),
   let moved = rms(plain, alone), moved > 0.004 {
    print(String(format: "✓ %-34@ rms %.3f", "ripples set themselves off" as NSString, moved))
} else {
    failures += 1
    print("✗ waveEvery never fires")
}

// And with nothing to set one off, the pass is not encoded at all: the frame
// has to match one built with ripples switched off outright.
checks += 1
if let plain = rippleFrame(quietLink),
   let armed = rippleFrame("numColumns=60&waveOnClick=true"),
   let same = rms(plain, armed), same < 0.001 {
    print(String(format: "✓ %-34@ rms %.4f", "and cost nothing until one does" as NSString, same))
} else {
    failures += 1
    print("✗ the wave pass changes the picture with no ripple running")
}

// The travelling wave: it starts where it was struck.
//
// The film's own is a sinc, and a sinc is not zero anywhere — the instant a
// click lands, the far corner is ringing as surely as the middle. That is the
// thing being fixed, so the check is the corner.
let nearClick = (x: 0.35...0.65, y: 0.35...0.65)
let farCorner = (x: 0.0...0.16, y: 0.0...0.16)

checks += 1
if let plain = rippleFrame(quietLink, click: clickCentre),
   let travelling = rippleFrame(waveLink + "&waveTravels=true", click: clickCentre),
   let near = rms(plain, travelling, x: nearClick.x, y: nearClick.y),
   let far = rms(plain, travelling, x: farCorner.x, y: farCorner.y),
   near > 0.01, far < 0.002 {
    print(String(format: "✓ %-34@ %.3f at the click, %.4f in the corner",
                 "the travelling wave starts local" as NSString, near, far))
} else {
    failures += 1
    print("✗ the travelling wave is not local to the click")
}

// And the same moment with the film's maths, which is ringing everywhere.
checks += 1
if let plain = rippleFrame(quietLink, click: clickCentre),
   let faithful = rippleFrame(waveLink + "&waveTravels=false", click: clickCentre),
   let far = rms(plain, faithful, x: farCorner.x, y: farCorner.y), far > 0.01 {
    print(String(format: "✓ %-34@ %.3f in the corner", "where the film's rings the lot" as NSString, far))
} else {
    failures += 1
    print("✗ the film's wave was expected to reach the corner at once")
}

// And it ends. The front crosses the screen in about four seconds at speed 1
// and the lifetime leaves a little after that to fade out in, so six and a
// half seconds on there should be nothing left at all.
checks += 1
if let plain = rippleFrame(quietLink, click: clickCentre, at: 12),
   let done = rippleFrame(waveLink + "&waveTravels=true", click: clickCentre, at: 12),
   let left = rms(plain, done), left < 0.001 {
    print(String(format: "✓ %-34@ rms %.4f", "and afterwards it is gone" as NSString, left))
} else {
    failures += 1
    print("✗ the travelling wave outstays its lifetime")
}

// Rings and waves each answer to their own settings now; a link written before
// they were parted still gets what it asked for.
checks += 1
if let today = rippleFrame(waveLink, click: clickCentre),
   let older = rippleFrame("numColumns=60&clickRipples=true&clickRipplesAtPointer=true"
                           + "&clickRippleStyle=wave", click: clickCentre),
   // Slow, so it is still on the screen at the moment drawn
   let ringOnly = rippleFrame(ringLink + "&ringSpeed=0.2&waveOnClick=false", click: clickCentre),
   let quiet = rippleFrame(quietLink, click: clickCentre),
   let apart = rms(today, older), let ringed = rms(quiet, ringOnly),
   apart < 0.002, ringed > 0.002 {
    print(String(format: "✓ %-34@ rms %.4f from today's names",
                 "an old link's wave is still a wave" as NSString, apart))
} else {
    failures += 1
    print("✗ an old link's ripples no longer do what they said")
    if let today = rippleFrame(waveLink, click: clickCentre),
       let older = rippleFrame("numColumns=60&clickRipples=true&clickRipplesAtPointer=true"
                               + "&clickRippleStyle=wave", click: clickCentre),
       let ringOnly = rippleFrame(ringLink + "&ringSpeed=0.2", click: clickCentre),
       let quiet = rippleFrame(quietLink, click: clickCentre) {
        print(String(format: "      wave apart %.4f, ring %.4f",
                     rms(today, older) ?? -1, rms(quiet, ringOnly) ?? -1))
    }
}

// A section's switch silences it without touching the settings under it.
checks += 1
if let quiet = rippleFrame(quietLink, click: clickCentre),
   let silenced = rippleFrame(ringLink + "&ripplesOn=false", click: clickCentre),
   let stilled = rippleFrame(waveLink + "&wavesOn=false", click: clickCentre),
   let a = rms(quiet, silenced), let b = rms(quiet, stilled), a < 0.001, b < 0.001 {
    print(String(format: "✓ %-34@ rms %.4f and %.4f",
                 "each section's switch silences it" as NSString, a, b))
} else {
    failures += 1
    print("✗ ripplesOn or wavesOn left something playing")
}

// A ring's own width and a wave's own breadth reach the picture.
checks += 1
if let thin = rippleFrame(ringLink + "&ringSpeed=0.2&ringWidth=0.05", click: clickCentre),
   let thick = rippleFrame(ringLink + "&ringSpeed=0.2&ringWidth=0.6", click: clickCentre),
   let narrow = rippleFrame(waveLink + "&waveWidth=0.05", click: clickCentre),
   let broad = rippleFrame(waveLink + "&waveWidth=0.4", click: clickCentre),
   let ringApart = rms(thin, thick), let waveApart = rms(narrow, broad),
   ringApart > 0.002, waveApart > 0.002 {
    print(String(format: "✓ %-34@ rms %.4f (rings), %.4f (waves)",
                 "width and breadth reach the picture" as NSString, ringApart, waveApart))
} else {
    failures += 1
    print("✗ ringWidth or waveWidth changed nothing")
    if let thin = rippleFrame(ringLink + "&ringSpeed=0.2&ringWidth=0.05", click: clickCentre),
       let thick = rippleFrame(ringLink + "&ringSpeed=0.2&ringWidth=0.6", click: clickCentre),
       let narrow = rippleFrame(waveLink + "&waveWidth=0.05", click: clickCentre),
       let broad = rippleFrame(waveLink + "&waveWidth=0.4", click: clickCentre) {
        print(String(format: "      rings %.4f, waves %.4f",
                     rms(thin, thick) ?? -1, rms(narrow, broad) ?? -1))
    }
}

// MARK: - From deep-matrix: the tube on its side, lensing, 2 px lines, grain, cover

print("— from deep-matrix —")

/// Mean brightness of every column, across the middle of the frame: the
/// sideways twin of `rowMeans`, for a tube turned on its side.
func columnMeans(_ image: CGImage) -> [Double]? {
    let w = image.width, h = image.height
    guard let px = pixels(image) else { return nil }
    let from = h / 4, to = h * 3 / 4
    return (0..<w).map { column in
        var total = 0.0
        for row in from..<to {
            let o = (row * w + column) * 4
            total += (0.299 * Double(px[o]) + 0.587 * Double(px[o + 1])
                      + 0.114 * Double(px[o + 2])) / 255
        }
        return total / Double(to - from)
    }
}

// Lines every seven pixels run across the screen, and down it once the tube is
// on its side — and only that way.
checks += 1
if let level = renderFrame(bareTube + "&crtScanlineSpacing=7"),
   let side = renderFrame(bareTube + "&crtScanlineSpacing=7&crtVertical=true"),
   let levelRows = rowMeans(level), let levelColumns = columnMeans(level),
   let sideRows = rowMeans(side), let sideColumns = columnMeans(side) {
    let across = periodicity(levelRows, period: 7), acrossCols = periodicity(levelColumns, period: 7)
    let down = periodicity(sideColumns, period: 7), downRows = periodicity(sideRows, period: 7)
    if across > 0.15, acrossCols < across / 4, down > 0.15, downRows < down / 4 {
        print(String(format: "✓ %-34@ rows %.2f / columns %.2f; on its side %.2f / %.2f",
                     "vertical lines turn the raster" as NSString,
                     across, acrossCols, downRows, down))
    } else {
        failures += 1
        print(String(format: "✗ vertical lines: rows %.2f / columns %.2f, on its side %.2f / %.2f",
                     across, acrossCols, downRows, down))
    }
} else {
    failures += 1
    print("✗ vertical lines: produced no image")
}

// Lines exactly two pixels apart show: measured from a pixel's middle, every
// other row is a line's middle and the rows between are its gap.
checks += 1
if let two = renderFrame(bareTube + "&crtScanlineSpacing=2"), let rows = rowMeans(two),
   periodicity(rows, period: 2) > 0.15 {
    print(String(format: "✓ %-34@ %.2f", "scanlines two pixels apart show" as NSString,
                 periodicity(rows, period: 2)))
} else {
    failures += 1
    print("✗ scanlines two pixels apart came out as an even grey")
}

// Lensing bends the picture within each band; off, it costs nothing.
checks += 1
if let flat = renderFrame(bareTube + "&crtScanlineSpacing=12"),
   let lensed = renderFrame(bareTube + "&crtScanlineSpacing=12&crtLens=1"),
   let none = renderFrame(bareTube + "&crtScanlineSpacing=12&crtLens=0"),
   let bent = rms(flat, lensed), let same = rms(flat, none), bent > 0.005, same == 0 {
    print(String(format: "✓ %-34@ rms %.4f, and exactly nothing at 0",
                 "lensing bends each band" as NSString, bent))
} else {
    failures += 1
    print("✗ lensing did nothing, or changed the picture at 0")
}

// Grain over the picture, and exactly nothing at 0.
checks += 1
let grainBase = "numColumns=60&skipIntro=true"
if let plain = renderFrame(grainBase), let grained = renderFrame(grainBase + "&filmGrain=0.6"),
   let zero = renderFrame(grainBase + "&filmGrain=0"),
   let grain = rms(plain, grained), let none = rms(plain, zero), grain > 0.01, none == 0 {
    print(String(format: "✓ %-34@ rms %.4f, and exactly nothing at 0",
                 "film grain lies over the picture" as NSString, grain))
} else {
    failures += 1
    print("✗ film grain did nothing, or changed the picture at 0")
}

// The faux 3D sheets' glyphs cover what is behind them; at 0 they add, as before.
checks += 1
let sheets = "numColumns=60&skipIntro=true&layer1=true&layer2=true&bloomStrength=0"
if let covering = renderFrame(sheets), let adding = renderFrame(sheets + "&glyphOpacity=0"),
   let covered = meanBrightness(covering, x: 0.0...1.0, y: 0.0...1.0),
   let added = meanBrightness(adding, x: 0.0...1.0, y: 0.0...1.0),
   let apart = rms(covering, adding), apart > 0.005, covered < added {
    print(String(format: "✓ %-34@ mean %.3f against %.3f adding, rms %.4f",
                 "nearer glyphs cover the ones behind" as NSString, covered, added, apart))
} else {
    failures += 1
    print("✗ glyphOpacity changed nothing, or covering added light")
}

// MARK: The dive

print("")
print("— the dive —")

/// Steps the rain to three seconds, clicks a glyph to dive into if asked, and
/// carries on for `after` seconds, every frame stepped the same way.
func diveFrame(_ link: String, click: SIMD2<Float>? = nil, after: Float) -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    _ = renderer.renderOffscreen(width: 320, height: 200, time: 3, warmupFrames: 180)
    if let click { renderer.diveTap(at: click, viewSize: CGSize(width: 320, height: 200)) }
    return renderer.renderOffscreen(width: 320, height: 200, time: 3 + after,
                                    warmupFrames: max(2, Int(after * 60)), from: 3)
}

let diveBase = "numColumns=40&skipIntro=true"

// Switched on and never used, the dive leaves the rain exactly as it was.
checks += 1
if let plain = diveFrame(diveBase, after: 1), let armed = diveFrame(diveBase + "&dive=true", after: 1),
   let same = rms(plain, armed), same == 0 {
    print(String(format: "✓ %-34@ rms %.4f", "the dive unused changes nothing" as NSString, same))
} else {
    failures += 1
    print("✗ switching the dive on changed the rain before any dive")
}

// A click flies into the glyph clicked: the picture zooms.
checks += 1
let clicked = SIMD2<Float>(0.5, 0.5)
if let still = diveFrame(diveBase + "&dive=true&diveSpeed=1", after: 1.5),
   let flown = diveFrame(diveBase + "&dive=true&diveSpeed=1", click: clicked, after: 1.5),
   let apart = rms(still, flown), apart > 0.03 {
    print(String(format: "✓ %-34@ rms %.4f", "a click dives into a glyph" as NSString, apart))
} else {
    failures += 1
    print("✗ a click with the dive on did not change the picture")
}

// With the dive off, a click is only a click.
checks += 1
if let still = diveFrame(diveBase, after: 1.5),
   let clickedOff = diveFrame(diveBase, click: clicked, after: 1.5),
   let same = rms(still, clickedOff), same == 0 {
    print(String(format: "✓ %-34@ rms %.4f", "no dive without the dive on" as NSString, same))
} else {
    failures += 1
    print("✗ a click dived with the dive off")
}

// The auto-dive goes on its own.
checks += 1
if let still = diveFrame(diveBase + "&dive=true&diveSpeed=1", after: 2.5),
   let auto = diveFrame(diveBase + "&dive=true&diveSpeed=1&diveAuto=true", after: 2.5),
   let apart = rms(still, auto), apart > 0.03 {
    print(String(format: "✓ %-34@ rms %.4f", "the auto-dive dives on its own" as NSString, apart))
} else {
    failures += 1
    print("✗ the auto-dive did not dive")
}

// Through the glyph and arrived: the screen is rain again, as bright as rain,
// not black and not a smear of the world drawn too small.
checks += 1
if let plain = diveFrame(diveBase, after: 6),
   let arrived = diveFrame(diveBase + "&dive=true&diveSpeed=1", click: clicked, after: 6),
   let rain = meanBrightness(plain, x: 0.0...1.0, y: 0.0...1.0),
   let there = meanBrightness(arrived, x: 0.0...1.0, y: 0.0...1.0),
   rain > 0, there > rain * 0.6, there < rain * 1.6 {
    print(String(format: "✓ %-34@ mean %.3f against %.3f", "arrived, the rain is rain again" as NSString,
                 there, rain))
} else {
    failures += 1
    print("✗ after a dive the screen was not rain again")
}

/// As `diveFrame`, but with the renderer handed to `then` between the stretches,
/// and the clock carried on from each to the next.
func diveFrames(_ link: String, _ stretches: [(after: Float, then: (RainRenderer) -> Void)])
    -> CGImage? {
    let config = ConfigParams.build(link: link).config
    guard let renderer = RainRenderer(layer: nil, config: config) else { return nil }
    var t: Float = 3
    var image = renderer.renderOffscreen(width: 320, height: 200, time: t, warmupFrames: 180)
    for stretch in stretches {
        stretch.then(renderer)
        image = renderer.renderOffscreen(width: 320, height: 200, time: t + stretch.after,
                                         warmupFrames: max(2, Int(stretch.after * 60)), from: t)
        t += stretch.after
    }
    return image
}
let viewSize = CGSize(width: 320, height: 200)

// Made of rain: every glyph a window onto rain of its own, with no dive.
checks += 1
if let plain = diveFrame(diveBase, after: 1),
   let made = diveFrame(diveBase + "&madeOfRain=true", after: 1),
   let apart = rms(plain, made), apart > 0.02 {
    print(String(format: "✓ %-34@ rms %.4f", "made of rain shows rain in glyphs" as NSString, apart))
} else {
    failures += 1
    print("✗ Made of rain left the glyphs as they were")
}

// The wheel zooms in, and once arrived, back out again: the screen is no
// longer the rain arrived at.
checks += 1
let arrive: (RainRenderer) -> Void = { $0.diveTap(at: clicked, viewSize: viewSize) }
let none: (RainRenderer) -> Void = { _ in }
let backOut: (RainRenderer) -> Void = {
    $0.diveZoom(at: clicked, viewSize: viewSize, factor: exp(-2), notch: false)
}
if let stayed = diveFrames(diveBase + "&dive=true&diveSpeed=1", [(6, arrive), (0.5, none)]),
   let backed = diveFrames(diveBase + "&dive=true&diveSpeed=1", [(6, arrive), (0.5, backOut)]),
   let apart = rms(stayed, backed), apart > 0.03 {
    print(String(format: "✓ %-34@ rms %.4f", "the wheel backs out of a dive" as NSString, apart))
} else {
    failures += 1
    print("✗ zooming out after arriving did not back out")
}
checks += 1
let wheelIn: (RainRenderer) -> Void = {
    $0.diveZoom(at: clicked, viewSize: viewSize, factor: exp(1.5), notch: false)
}
if let still = diveFrames(diveBase + "&dive=true", [(0.5, none)]),
   let zoomed = diveFrames(diveBase + "&dive=true", [(0.5, wheelIn)]),
   let apart = rms(still, zoomed), apart > 0.03 {
    print(String(format: "✓ %-34@ rms %.4f", "the wheel zooms into a glyph" as NSString, apart))
} else {
    failures += 1
    print("✗ the wheel did not zoom")
}

// Polar dives too.
checks += 1
if let still = diveFrame("version=paradise&dive=true&diveSpeed=1", after: 2),
   let flown = diveFrame("version=paradise&dive=true&diveSpeed=1", click: SIMD2(0.5, 0.4),
                         after: 2),
   let apart = rms(still, flown), apart > 0.02 {
    print(String(format: "✓ %-34@ rms %.4f", "a polar rain dives" as NSString, apart))
} else {
    failures += 1
    print("✗ the dive did nothing in polar")
}

// Where to fly into a glyph: a square's deepest point is its middle, half a
// cell from every edge.
checks += 1
let square = (0..<(16 * 16)).map { i -> Bool in
    let x = i % 16, y = i / 16
    return x >= 2 && x < 14 && y >= 2 && y < 14
}
if let shape = GlyphDepth.shape(square, size: 16),
   abs(shape.depth - 5.5 / 16) < 0.05,
   simd_distance(shape.nearestPoint(to: SIMD2(0.5, 0.5)).at, SIMD2(0.5, 0.5)) < 0.1,
   GlyphDepth.shape([Bool](repeating: false, count: 256), size: 16) == nil {
    print(String(format: "✓ %-34@ depth %.3f", "a glyph's deepest point is found" as NSString,
                 shape.depth))
} else {
    failures += 1
    print("✗ the glyph depth table is wrong")
}

print("")
print("\(checks - failures)/\(checks) render checks passed")
exit(failures == 0 ? 0 : 1)
