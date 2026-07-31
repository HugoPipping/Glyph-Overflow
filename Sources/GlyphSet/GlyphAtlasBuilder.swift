import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Builds a glyph atlas from any installed font, in the same format as the
/// ones shipped in Resources/fonts.
///
/// ## Why the glyphs share one scale
///
/// Each cell could be filled by its own glyph individually, which packs more
/// ink into the grid and is what a decorative glyph set wants. It is also
/// wrong for an alphabet: scaled to fill, a lowercase "l" becomes as tall and
/// as wide as an "M", and text made of those letters is unreadable. So every
/// glyph is placed at **one shared scale on one shared baseline**, exactly as
/// the font designer drew it, and only centred horizontally in its cell. That
/// is what makes words and a clock possible later.
enum GlyphAtlasBuilder {

    /// Pixels per cell. Matches the bundled atlases (512×512 in an 8×8 grid),
    /// which matters because `msdfPxRange` is a constant shared with them.
    static let cellSize = 64
    /// Total width of the distance ramp, in texels. Must equal the renderer's
    /// `msdfPxRange`.
    static let pxRange = 4.0
    /// Blank border inside each cell, in pixels. The field needs room to fall
    /// away outside the ink; without it, glyphs touching the cell edge sample
    /// against their neighbours.
    static let padding = 4.0

    /// The hard ceiling is the renderer's, not this code's: the table telling
    /// the symbol pass which cells it may pick from is a single-byte texture,
    /// so cell 255 is the last one addressable. A 16×16 grid of them is a
    /// 1024×1024 atlas, and an alphabet with digits and punctuation fits
    /// several times over.
    static let maximumGlyphs = 256

    /// Where glyphs sit in their cells. One scale and one baseline for the
    /// whole set — see the note above.
    struct Placement {
        var scale: Double
        /// Distance from the top of a cell down to the baseline, in pixels.
        var baselineFromTop: Double

        /// Glyph space (y up, origin on the baseline) → cell space (y down
        /// from the top-left), centring this glyph horizontally.
        func transform(for outline: FontOutlines.Outline) -> CGAffineTransform {
            let centred = (Double(cellSize) - Double(outline.bounds.width) * scale) / 2
                - Double(outline.bounds.minX) * scale
            return CGAffineTransform(a: CGFloat(scale), b: 0,
                                     c: 0, d: CGFloat(-scale),
                                     tx: CGFloat(centred), ty: CGFloat(baselineFromTop))
        }
    }

    struct Result {
        var pixels: [UInt8]
        var width: Int
        var height: Int
        var characters: [Character]
        var columns: Int
        var rows: Int
        /// Cells whose character has no ink — spaces, mostly.
        var blankIndices: [Int]
        var placement: Placement
    }

    enum BuildError: Error, CustomStringConvertible {
        case noGlyphs
        case tooManyGlyphs(Int)
        case noneAvailable(String)

        var description: String {
            switch self {
            case .noGlyphs:
                return "no characters to build a glyph set from"
            case .tooManyGlyphs(let count):
                return "\(count) characters is more than the \(maximumGlyphs) a glyph set holds"
            case .noneAvailable(let font):
                return "'\(font)' has none of those characters"
            }
        }
    }

    /// Duplicates removed, order kept — the atlas index *is* the glyph index,
    /// so a repeated character would just waste a cell.
    static func uniqueCharacters(_ text: String) -> [Character] {
        var seen = Set<Character>()
        return text.filter { character in
            guard !character.isNewline else { return false }
            return seen.insert(character).inserted
        }
    }

    static func build(fontNamed name: String,
                      characters text: String,
                      multiChannel: Bool = false) throws -> Result {

        let wanted = uniqueCharacters(text)
        guard !wanted.isEmpty else { throw BuildError.noGlyphs }
        guard wanted.count <= maximumGlyphs else { throw BuildError.tooManyGlyphs(wanted.count) }

        // A big nominal size keeps the outlines well away from CoreText's own
        // rounding; everything is scaled into the cell afterwards anyway.
        let font = try FontOutlines.font(named: name, size: 256)

        // Characters the font cannot draw are dropped rather than rendered as
        // the missing-glyph box, which would look like a bug in the rain.
        var characters: [Character] = []
        var outlines: [FontOutlines.Outline] = []
        for character in wanted {
            guard let outline = FontOutlines.outline(of: character, in: font) else { continue }
            characters.append(character)
            outlines.append(outline)
        }
        guard !characters.isEmpty else { throw BuildError.noneAvailable(name) }

        // MARK: Shared placement

        let usable = Double(cellSize) - 2 * padding
        let ascent = Double(CTFontGetAscent(font))
        let descent = Double(CTFontGetDescent(font))

        // Height first: the font's own ascent-to-descent span defines the
        // scale, so letters keep their designed proportions.
        var scale = usable / max(ascent + descent, 1)

        // Then narrow it if any single glyph would overflow its cell — better
        // a slightly smaller alphabet than a clipped "W". Accents and
        // descenders that overshoot the nominal metrics are caught here too.
        let widest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.width) }.max() ?? 0
        if widest * scale > usable { scale = usable / widest }
        let tallest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.maxY) }.max() ?? 0
        let lowest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.minY) }.min() ?? 0
        let span = tallest - lowest
        if span > 0, span * scale > usable { scale = usable / span }

        // Baseline position, measured from the top of the cell. Centring the
        // whole ascent-to-descent band keeps the alphabet optically centred
        // even when no glyph reaches the extremes.
        let bandHeight = (ascent + descent) * scale
        let placement = Placement(scale: scale,
                                  baselineFromTop: (Double(cellSize) - bandHeight) / 2
                                    + ascent * scale)

        // MARK: Layout

        let columns = Int(Double(characters.count).squareRoot().rounded(.up))
        let rows = Int((Double(characters.count) / Double(columns)).rounded(.up))
        let width = columns * cellSize
        let height = rows * cellSize
        let rowStride = width * 4

        var pixels = [UInt8](repeating: 0, count: rowStride * height)
        // Alpha is opaque everywhere; distance lives in RGB.
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }

        var blankIndices: [Int] = []

        for (index, outline) in outlines.enumerated() {
            let column = index % columns
            let row = index / columns

            if outline.isEmpty {
                blankIndices.append(index)
                DistanceField.render(segments: [], size: cellSize, pxRange: pxRange,
                                     into: &pixels,
                                     originX: column * cellSize, originY: row * cellSize,
                                     rowStride: rowStride, multiChannel: multiChannel)
                continue
            }

            let segments = self.segments(of: outline,
                                         transform: placement.transform(for: outline),
                                         multiChannel: multiChannel)
            DistanceField.render(segments: segments, size: cellSize, pxRange: pxRange,
                                 into: &pixels,
                                 originX: column * cellSize, originY: row * cellSize,
                                 rowStride: rowStride, multiChannel: multiChannel)
        }

        return Result(pixels: pixels, width: width, height: height,
                      characters: characters, columns: columns, rows: rows,
                      blankIndices: blankIndices, placement: placement)
    }

    /// Flattens an outline into segments in cell space.
    ///
    /// The tolerance is well under a tenth of a pixel: the field is only read
    /// within a couple of texels of the outline and is filtered on the way to
    /// the screen, so finer than this changes nothing anyone can see.
    static func segments(of outline: FontOutlines.Outline,
                         transform: CGAffineTransform,
                         multiChannel: Bool) -> [DistanceField.Segment] {

        var segments: [DistanceField.Segment] = []
        for contour in outline.contours {
            let placed = contour.edges.map { transformed($0, transform) }
            let colours = multiChannel
                ? EdgeColouring.colours(for: placed)
                : [UInt8](repeating: 0b111, count: placed.count)

            // A "run" is everything between two corners: consecutive edges
            // sharing a colour, wrapping round the contour. Its ends are where
            // the pseudo-distance extension applies, so they have to be found
            // before the curves are cut into pieces.
            for (index, edge) in placed.enumerated() {
                let colour = colours[index]
                let previous = colours[(index + placed.count - 1) % placed.count]
                let next = colours[(index + 1) % placed.count]

                let pieces = edge.flattened(tolerance: 0.05)
                    .filter { distance($0.0, $0.1) > 1e-9 }
                for (offset, piece) in pieces.enumerated() {
                    segments.append(DistanceField.Segment(
                        piece.0, piece.1, channels: colour,
                        startsRun: offset == 0 && colour != previous,
                        endsRun: offset == pieces.count - 1 && colour != next))
                }
            }
        }
        return segments
    }

    private static func transformed(_ edge: FontOutlines.Edge,
                                    _ t: CGAffineTransform) -> FontOutlines.Edge {
        switch edge {
        case .line(let a, let b):
            return .line(a.applying(t), b.applying(t))
        case .quad(let a, let c, let b):
            return .quad(a.applying(t), c.applying(t), b.applying(t))
        case .cubic(let a, let c1, let c2, let b):
            return .cubic(a.applying(t), c1.applying(t), c2.applying(t), b.applying(t))
        }
    }

    // MARK: - Writing

    /// Writes the atlas as a PNG. Distance data, so no colour profile is
    /// attached and nothing may gamma-correct it on the way back in.
    static func writePNG(_ result: Result, to url: URL) throws {
        var pixels = result.pixels
        let context = pixels.withUnsafeMutableBytes { raw -> CGContext? in
            CGContext(data: raw.baseAddress,
                      width: result.width,
                      height: result.height,
                      bitsPerComponent: 8,
                      bytesPerRow: result.width * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        | CGBitmapInfo.byteOrder32Big.rawValue)
        }
        guard let context, let image = context.makeImage() else {
            throw CocoaError(.fileWriteUnknown)
        }

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
