import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Builds the clock's own glyph atlas out of the matrix code's.
//
// The clock needs ten digits, a colon and a full stop — and nothing else. The
// film's own font very nearly has them: 0, 1, 7 and 8 stand as they are, 2, 4,
// 5 and 9 are there mirrored, 3 is there flipped top to bottom, and a 6 is a 9
// turned upside down. So rather than set the time in a typeface that has
// nothing to do with the rain, the clock is set in the rain's own code, put the
// right way round.
//
// Flipping and rotating a multi-channel distance field is safe. Each channel
// holds a signed distance to a subset of the shape's edges, and distance is a
// property of space: move the space and every channel moves with it, staying
// consistent. What would *not* be safe is swapping channels or scaling one
// axis, neither of which happens here.
//
//   make clock-glyphs
//
// Writes Resources/fonts/clockcode_msdf.png, a readable preview beside it, and
// the colon on its own for editing into a full stop.

/// Trimming a straight edge off a glyph.
///
/// Cutting a shape with a half-plane is an intersection, and for a field where
/// inside is positive an intersection is `min` of the two distances. The
/// encoding is `0.5 + distance / pxRange`, which rises with distance, so the
/// same `min` taken on the stored bytes gives the same answer — the cut is
/// exact rather than painted on, and the new edge is a real edge that all three
/// channels agree about.
struct Cut {
    /// How far down the cell the cut sits, in pixels from the top.
    let at: Double
    /// Which side survives it.
    let keeps: Side
    /// A column that carries on past the cut, and how far down it goes. The
    /// four needs this: the rule under it has to come off, but its leg runs
    /// down *through* that rule to the baseline, and a straight cut takes the
    /// leg off with the rule and leaves the digit sitting short.
    var spare: (fromX: Double, toY: Double)?

    enum Side { case above, below }

    /// Signed distance to the region this keeps, positive inside.
    ///
    /// Half-planes combine the way regions do: an intersection is the smaller
    /// of two distances and a union is the larger. The spared column is a box —
    /// three half-planes intersected — joined to the kept side of the cut.
    func distance(x: Double, y: Double) -> Double {
        let acrossCut = keeps == .above ? at - y : y - at
        guard let spare else { return acrossCut }
        let box = min(x - spare.fromX, spare.toY - y)
        return max(acrossCut, box)
    }
}

enum Turn {
    case asIs
    /// Left to right. Turns the film's reversed 2, 4, 5 and 9 into ours.
    case mirror
    /// Top to bottom. The 3 is stored this way rather than mirrored.
    case flip
    /// Half a turn, which is what makes a 6 out of a 9.
    case half
}

/// Which cell of the matrix code atlas each character comes from, and what has
/// to be done to it. Cell numbers count left to right, top to bottom, from 0.
/// `drop` slides a glyph down its cell, in pixels, which is how the full stop
/// is brought to the baseline. Translating a distance field is just resampling
/// it somewhere else; the rows uncovered at the top are outside the shape
/// already, so they carry on being outside.
let recipe: [(character: Character, cell: Int, turn: Turn, cut: Cut?, drop: Int)] = [
    ("0", 23, .asIs, nil, 0),
    ("1", 43, .asIs, nil, 0),
    ("2", 45, .mirror, nil, 0),
    ("3", 2, .flip, nil, 0),
    // Already the right way round, and already a four — but with a rule ruled
    // under it. The bar comes off with a straight cut; what is left of the stem
    // still hangs below the crossbar, which is what makes it a four.
    // The rule under it comes off; the leg is spared down to the baseline, so
    // the four stands as tall as the eight beside it.
    // Half-pixel boundaries throughout: a cut laid exactly on a row leaves that
    // row sitting on the threshold, which counts as inside, so the first row of
    // the rule survived the first attempt. Between rows there is no argument.
    ("4", 49, .asIs, Cut(at: 53.5, keeps: .above, spare: (fromX: 38.5, toY: 55.5)), 0),
    ("5", 44, .mirror, nil, 0),
    ("6", 53, .flip, nil, 0),
    ("7", 38, .asIs, nil, 0),
    ("8", 54, .asIs, nil, 0),
    ("9", 53, .mirror, nil, 0),
    (":", 7, .asIs, nil, 0),
    // The colon with its upper mark cut away. A full stop is the lower dot of
    // a colon, which is exactly what this leaves — so it is the code's own
    // mark rather than something borrowed from a typeface.
    (".", 7, .asIs, Cut(at: 35, keeps: .below, spare: nil), 9),
]

/// The same range the atlas was built with; see GlyphAtlasBuilder.
let pxRange = 4.0

let sourceCells = 8            // the matrix code atlas is 8 by 8
let cell = 64                  // pixels per cell, 512 / 8
let outColumns = 4
let outRows = 3

func load(_ path: String) -> (pixels: [UInt8], width: Int, height: Int)? {
    guard let image = NSImage(contentsOfFile: path),
          let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return nil }
    let w = source.width, h = source.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (pixels, w, h)
}

func write(_ pixels: [UInt8], width: Int, height: Int, to path: String) -> Bool {
    var copy = pixels
    guard let ctx = CGContext(data: &copy, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    FileHandle.standardError.write(Data("usage: clock-glyphs <source.png> <out-dir>\n".utf8))
    exit(2)
}
guard let source = load(arguments[1]) else {
    FileHandle.standardError.write(Data("could not read \(arguments[1])\n".utf8))
    exit(1)
}
let outDirectory = arguments[2]

var atlas = [UInt8](repeating: 0, count: outColumns * cell * outRows * cell * 4)

/// Copies one cell across, turned as asked.
func place(sourceCell: Int, at destination: Int, turn: Turn, cut: Cut?, drop: Int) {
    let sx = (sourceCell % sourceCells) * cell
    let sy = (sourceCell / sourceCells) * cell
    let dx = (destination % outColumns) * cell
    let dy = (destination / outColumns) * cell
    for y in 0..<cell {
        for x in 0..<cell {
            // Where in the source cell this pixel comes from, before turning.
            let lifted = max(0, min(cell - 1, y - drop))
            var rx = x, ry = lifted
            switch turn {
            case .asIs: break
            case .mirror: rx = cell - 1 - x
            case .flip: ry = cell - 1 - lifted
            case .half: rx = cell - 1 - x; ry = cell - 1 - lifted
            }
            let from = ((sy + ry) * source.width + (sx + rx)) * 4
            let to = ((dy + y) * outColumns * cell + (dx + x)) * 4
            for channel in 0..<4 { atlas[to + channel] = source.pixels[from + channel] }
            guard let cut else { continue }
            // Measured where the ink is, so sliding a glyph carries its trim
            // along with it rather than cutting somewhere new.
            let kept = cut.distance(x: Double(rx), y: Double(lifted))
            let value = 0.5 + kept / pxRange
            let encoded = UInt8(max(0, min(255, (value * 255).rounded())))
            for channel in 0..<3 {
                atlas[to + channel] = min(atlas[to + channel], encoded)
            }
        }
    }
}

for (index, entry) in recipe.enumerated() where entry.cell >= 0 {
    place(sourceCell: entry.cell, at: index, turn: entry.turn, cut: entry.cut, drop: entry.drop)
}

let atlasWidth = outColumns * cell
let atlasHeight = outRows * cell
guard write(atlas, width: atlasWidth, height: atlasHeight,
            to: outDirectory + "/clockcode_msdf.png") else {
    FileHandle.standardError.write(Data("could not write the atlas\n".utf8))
    exit(1)
}

// A readable version of the same thing, black on white, so the result can be
// checked by eye rather than taken on trust. Not shipped.
var preview = [UInt8](repeating: 255, count: atlas.count)
for i in 0..<(atlasWidth * atlasHeight) {
    let r = Int(atlas[i * 4]), g = Int(atlas[i * 4 + 1]), b = Int(atlas[i * 4 + 2])
    let median = max(min(r, g), min(max(r, g), b))
    let value: UInt8 = median > 127 ? 0 : 255
    preview[i * 4] = value; preview[i * 4 + 1] = value
    preview[i * 4 + 2] = value; preview[i * 4 + 3] = 255
}
_ = write(preview, width: atlasWidth, height: atlasHeight,
          to: outDirectory + "/clockcode-preview.png")

// The colon on its own, for editing into a full stop.
var colon = [UInt8](repeating: 0, count: cell * cell * 4)
let colonCell = recipe.first { $0.character == ":" }?.cell ?? 7
for y in 0..<cell {
    for x in 0..<cell {
        let from = (((colonCell / sourceCells) * cell + y) * source.width
                    + (colonCell % sourceCells) * cell + x) * 4
        let to = (y * cell + x) * 4
        for channel in 0..<4 { colon[to + channel] = source.pixels[from + channel] }
    }
}
_ = write(colon, width: cell, height: cell, to: outDirectory + "/clock-colon-msdf.png")

print("wrote clockcode_msdf.png (\(atlasWidth)x\(atlasHeight)), "
      + "clockcode-preview.png and clock-colon-msdf.png")
