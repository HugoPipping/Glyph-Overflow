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

    /// Pixels per cell.
    ///
    /// Twice the 64 the bundled atlases use, and the single cheapest thing that
    /// could be done about artifacts. A distance field falls apart where two
    /// edges of the same colour come within about two texels of each other, so
    /// how many texels a stroke is thick decides how much of an alphabet
    /// survives. Measured across fifteen typefaces, doubling the cell roughly
    /// halved the reconstruction error of the worst characters — Impact's colon
    /// from 28 bad texels per thousand to 6, Courier's hyphen from 12 to 3 —
    /// and lifted every font clear of the two-texel floor, Courier New's
    /// thinnest stroke going from 1.30 texels to 4.11.
    ///
    /// It costs memory and nothing else: a sixty-eight character alphabet is
    /// about 4.7 MB. The cell size is per atlas — the shader is told each
    /// one's size — so this does not have to agree with the bundled ones.
    static let cellSize = 128
    /// Total width of the distance ramp, in texels. Must equal the renderer's
    /// `msdfPxRange`, which is shared with the bundled atlases.
    static let pxRange = 4.0
    /// Blank border inside each cell, in pixels.
    ///
    /// The field needs room to fall away outside the ink, or a glyph touching
    /// the cell edge samples against its neighbour. What it strictly needs is
    /// half the pixel range — two texels — and this is double that.
    ///
    /// It was double again, and that was the thing holding the alphabet down:
    /// with capitals asked to reach the code's own height, the ascenders and
    /// descenders around them ran into the border and the whole set was shrunk
    /// back to fit. Cap height is the size the eye judges, so the border gives
    /// way to it rather than the other way round.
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
    /// The characters of a set, in the order they were typed, **duplicates and
    /// all**.
    ///
    /// A repeat is not a mistake to be tidied away: it is how often that glyph
    /// falls. The rain picks a cell at random from the atlas, so "0111" gives
    /// one cell of nought and three of one, and the code comes down three
    /// parts one to one part nought. Spaces count too — a blank cell is a real
    /// cell, and several of them thin the rain out.
    ///
    /// This used to dedupe, which made frequency impossible to express and
    /// silently turned "0111" into "01".
    ///
    /// Newlines are the one thing dropped: the box is multi-line for the sake
    /// of long sets, and a return there is a way of arranging the text rather
    /// than a character anyone means to see falling.
    static func atlasCharacters(_ text: String) -> [Character] {
        text.filter { !$0.isNewline }
    }

    /// How much of its cell a glyph of the film's own code covers, top to
    /// bottom, averaged over the whole atlas.
    ///
    /// Measured, not chosen: 67.7% for `matrixcode`, and 70.1% for the clock
    /// alphabet cut out of it. It is the number a letter has to hit to look
    /// the same size as the rain it is written into.
    static let codeInkShare = 0.677

    /// A multiplier on that, for taste. 1 is the code's own size.
    static let defaultFill = 1.0

    static func build(fontNamed name: String,
                      characters text: String,
                      multiChannel: Bool = false,
                      fill: Double = defaultFill) throws -> Result {

        let wanted = atlasCharacters(text)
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

        // The ink these characters actually make, not the metrics the font
        // declares.
        //
        // Declared metrics are why letters used to arrive too small to sit
        // beside the code. A font's ascent-to-descent band is taller than
        // anything drawn in it — it has to hold accents, and it leaves air
        // besides — so scaling by it left a capital covering about half its
        // cell against the film's own glyphs covering 67.7% of theirs.
        // Measured over fifteen typefaces the capitals ran 42 to 62 percent,
        // lowercase 30 to 45.
        let widest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.width) }.max() ?? 0
        let tallest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.maxY) }.max() ?? 0
        let lowest = outlines.map { $0.isEmpty ? 0 : Double($0.bounds.minY) }.min() ?? 0
        let span = tallest - lowest

        // Capitals are what the scale is pinned to, not the ink band as a
        // whole. Pinning the band means the alphabet always fills its cells,
        // which sounds right and is not: how tall a band is depends on how far
        // that typeface throws its ascenders and descenders, so the letters
        // themselves come out a different size in every font. Cap height is
        // the thing the eye compares.
        //
        // Measured from the outlines rather than read from the font, on the
        // same principle as everything else here. A set with no capitals in it
        // — a glyph set of symbols, say — has nothing to measure, and falls
        // back to filling the band.
        // Unaccented capitals only. An "Å" is an uppercase letter whose ink
        // reaches a long way above cap height, so measuring the tallest capital
        // measures the ring and not the letter — and every glyph in the set is
        // then scaled down to make room for it. A Swedish alphabet came out a
        // fifth smaller than the same alphabet without ÅÄÖ: an H covering 53.2%
        // of its cell against 66.5%, beside a message in the same face at the
        // same size covering the full amount, because the message happened to
        // have no accented capital in it.
        //
        // Tested by decomposing the character rather than by listing accents:
        // "Å" is A plus a combining ring once taken apart, and so is every
        // other accented letter in every alphabet. Æ stays one scalar and is
        // rightly kept — it is a ligature of two letters, not a letter with
        // something on top, and it is exactly cap height.
        let capitals = zip(characters, outlines)
            .filter { character, outline in
                character.isUppercase && !outline.isEmpty
                    && String(character).decomposedStringWithCanonicalMapping
                        .unicodeScalars.count == 1
            }
            .map { Double($0.1.bounds.maxY) }
        // The font's own declared cap height when the set has no plain capital
        // in it at all — a set of symbols, say, or one written in an alphabet
        // that has no case.
        let capHeight = capitals.max() ?? Double(CTFontGetCapHeight(font))

        var scale: Double
        if capHeight > 0 {
            scale = Double(cellSize) * codeInkShare * fill / capHeight
        } else if span > 0 {
            scale = usable * fill / span
        } else {
            scale = usable / max(ascent + descent, 1)
        }

        // Then narrow it if any single glyph would overflow its cell — better a
        // slightly smaller alphabet than a clipped "W" — and never let the
        // size setting push the ink past the padding, since a glyph touching
        // the cell edge samples against its neighbour.
        if widest > 0, widest * scale > usable { scale = usable / widest }
        if span > 0, span * scale > usable { scale = usable / span }

        // Baseline position, measured from the top of the cell. The ink band is
        // what gets centred, for the same reason it is what sets the scale:
        // centring a band nothing reaches into leaves the alphabet sitting off
        // centre in its cells.
        let placement = Placement(scale: scale,
                                  baselineFromTop: (Double(cellSize) - span * scale) / 2
                                    + tallest * scale)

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
