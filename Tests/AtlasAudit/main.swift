import AppKit
import CoreGraphics

// Audits every glyph atlas.
//
// A font declares `glyphSequenceLength` — how many cells of its grid the
// effect will actually pick from. If any cell inside that range is blank, the
// rain will occasionally draw nothing, which reads as a missing glyph.
//
// This decodes each atlas, resolves the MSDF the same way the shader does
// (median of the three channels, inside/outside at 0.5) and reports the ink
// coverage of every cell in range.
//
//   make test-atlas

/// Drawn from the real Fonts table, so this cannot drift out of step with
/// what the renderer actually uses.
let fonts = Fonts.all.keys.sorted().map { (name: $0, def: Fonts.all[$0]!) }

let root = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"]
    ?? FileManager.default.currentDirectoryPath + "/Resources"

func loadPixels(_ path: String) -> (w: Int, h: Int, px: [UInt8])? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let w = image.width, h = image.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    // Same orientation as TextureLoader: row 0 is the PNG's top row.
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, px)
}

func median3(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
    let x = Double(r) / 255, y = Double(g) / 255, z = Double(b) / 255
    return max(min(x, y), min(max(x, y), z))
}

var totalBlank = 0
var report: [String] = []

for (name, def) in fonts {
    let path = "\(root)/fonts/\(def.glyphMSDF).png"
    guard let (w, h, px) = loadPixels(path) else {
        print("✗ \(name): could not read \(path)")
        totalBlank += 1
        continue
    }

    let (gx, gy) = def.glyphTextureGridSize
    let cellW = w / gx, cellH = h / gy
    var blank: [Int] = []
    var faint: [(Int, Double)] = []

    for index in 0..<def.glyphSequenceLength {
        // Cell layout matches getSymbolUV: index 0 is the top-left cell.
        let cx = index % gx
        let cy = index / gx
        guard cy < gy else { blank.append(index); continue }

        var inked = 0
        var total = 0
        for y in (cy * cellH)..<min((cy + 1) * cellH, h) {
            for x in (cx * cellW)..<min((cx + 1) * cellW, w) {
                let o = (y * w + x) * 4
                total += 1
                if median3(px[o], px[o + 1], px[o + 2]) > 0.5 { inked += 1 }
            }
        }
        let coverage = total > 0 ? Double(inked) / Double(total) : 0
        if coverage <= 0.0001 {
            blank.append(index)
        } else if coverage < 0.005 {
            faint.append((index, coverage))
        }
    }

    // The point of this audit: the blank list baked into Fonts must match
    // what is actually in the artwork. If an atlas is ever replaced, this
    // fails rather than silently reintroducing gaps in the rain.
    let declared = def.blankGlyphIndices.sorted()
    let cells = gx * gy
    if declared == blank {
        let note = blank.isEmpty ? "no blank cells" : "blank cells \(blank), declared and skipped"
        print("✓ \(name): \(def.glyphSequenceLength)/\(cells) cells in use, \(note)")
    } else {
        totalBlank += 1
        print("✗ \(name): atlas has blanks \(blank) but Fonts declares \(declared)")
        report.append(name)
    }

    // And the derived list the renderer feeds the GPU must line up.
    let usable = def.usableGlyphIndices(skippingBlanks: true)
    if Set(usable).intersection(blank).isEmpty == false {
        totalBlank += 1
        print("✗ \(name): usable glyph list still contains a blank cell")
    }
    if def.usableGlyphIndices(skippingBlanks: false).count != def.glyphSequenceLength {
        totalBlank += 1
        print("✗ \(name): with skipping off the list should be the full sequence")
    }
    if !faint.isEmpty {
        print("  note: very sparse cells \(faint.map { "\($0.0) (\(String(format: "%.3f%%", $0.1 * 100)))" })")
    }
}

print("")
if totalBlank == 0 {
    print("every atlas matches its declared blank list")
} else {
    print("\(totalBlank) atlas(es) disagree with Fonts.blankGlyphIndices")
}

// MARK: - The clock's own alphabet, measured
//
// Fourteen marks cut out of the film's code by Tools/ClockGlyphs. Twelve are
// for a clock along a line; the last two are for one written downward, where
// the first two are wrong.
//
// This is geometry, so it is measured rather than eyeballed. A full stop is
// *supposed* to sit low — along a line that is correct — and how wrong that is
// down a column only became clear once it was a number: 54 of 64 against the
// digits' own 31.5, which is not a bit low, it is under the digit above rather
// than between two. The middle dot has to answer that with a number too.

print("")
var clockFaults = 0
func clockCheck(_ label: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
    if passed {
        print("✓ \(label)\(detail().isEmpty ? "" : "  \(detail())")")
    } else {
        clockFaults += 1
        print("✗ \(label)  \(detail())")
    }
}

let clockPath = "\(root)/fonts/\(MatrixConfig.clockCodeFont).png"
if let (cw, ch, cpx) = loadPixels(clockPath) {
    let (gx, gy) = MatrixConfig.clockCodeGrid
    let cellW = cw / gx, cellH = ch / gy
    let marks = Array(MatrixConfig.clockCodeCharacters)

    /// The ink's bounding box in a cell, read the way the shader reads it.
    func box(_ index: Int) -> (top: Int, bottom: Int, left: Int, right: Int)? {
        let ox = (index % gx) * cellW, oy = (index / gx) * cellH
        var top = cellH, bottom = -1, left = cellW, right = -1
        for y in 0..<cellH {
            for x in 0..<cellW {
                let o = ((oy + y) * cw + ox + x) * 4
                guard median3(cpx[o], cpx[o + 1], cpx[o + 2]) > 0.5 else { continue }
                top = min(top, y); bottom = max(bottom, y)
                left = min(left, x); right = max(right, x)
            }
        }
        return bottom < 0 ? nil : (top, bottom, left, right)
    }
    func centre(_ index: Int) -> Double? {
        box(index).map { Double($0.top + $0.bottom) / 2 }
    }
    func cell(_ character: Character) -> Int? { marks.firstIndex(of: character) }

    clockCheck("the clock's alphabet is all there",
               marks.count == 14 && (0..<marks.count).allSatisfy { box($0) != nil },
               "\(marks.count) marks, blanks at "
                 + "\((0..<marks.count).filter { box($0) == nil })")

    let digitLine = (0...9).compactMap { centre(cell(Character(String($0))) ?? -1) }
    let digits = digitLine.reduce(0, +) / Double(max(1, digitLine.count))

    if let dot = cell("·").flatMap(centre), let stop = cell(".").flatMap(centre) {
        // The whole point of the mark, and the one thing that could not be
        // taken on trust: a dot between two stacked digits has to sit on the
        // line those digits are centred on, not on a baseline underneath them.
        clockCheck("the middle dot sits on the digits' own line",
                   abs(dot - digits) <= 1,
                   String(format: "dot at %.1f, digits at %.1f", dot, digits))
        clockCheck("and is not just the full stop again",
                   stop - digits > 8,
                   String(format: "full stop at %.1f, %.1f below the digits", stop, stop - digits))
    } else {
        clockCheck("the two dots are both in the atlas", false)
    }

    if let flat = cell(":").flatMap(box), let turned = cell("︓").flatMap(box) {
        let flatTall = flat.bottom - flat.top > flat.right - flat.left
        let turnedWide = turned.right - turned.left > turned.bottom - turned.top
        clockCheck("the colon stands up and its vertical form lies down",
                   flatTall && turnedWide,
                   "upright \(flat.right - flat.left + 1)x\(flat.bottom - flat.top + 1), "
                     + "turned \(turned.right - turned.left + 1)x\(turned.bottom - turned.top + 1)")
        clockCheck("and the turned one is on the digits' line too",
                   abs(Double(turned.top + turned.bottom) / 2 - digits) <= 1,
                   String(format: "%.1f against %.1f",
                          Double(turned.top + turned.bottom) / 2, digits))
    } else {
        clockCheck("both colons are in the atlas", false)
    }
} else {
    clockCheck("the clock's atlas can be read", false, clockPath)
}

exit(totalBlank == 0 && clockFaults == 0 ? 0 : 1)
