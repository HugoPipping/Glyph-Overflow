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

let root = ProcessInfo.processInfo.environment["MATRIX_RESOURCES"]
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
exit(totalBlank == 0 ? 0 : 1)
