import CoreGraphics
import CoreText
import Foundation

/// Text written into the rain's own grid of cells.
///
/// Everything the simulation does is per cell — one texel per cell in the
/// state textures, not per pixel — so putting text into the rain means
/// deciding, for each cell, whether it belongs to a letter. That is all this
/// does. The result is a small grid the shaders read alongside the rain state.
///
/// Two ways to write, from the same grid:
///
/// * **Shape.** The text is drawn *large* and the cells inside its letterforms
///   are marked. The word or the time emerges as a silhouette picked out of
///   falling code. Works with any glyph set, including the film's, because it
///   only says which cells are emphasised — never what they draw.
/// * **Letters.** One character per cell, so the text reads at the rain's own
///   scale. This one does need Latin glyphs to draw, which is what the message
///   atlas is for.
///
/// The grid is tiny (80×80 by default), so rasterising into it costs a
/// fraction of a millisecond and happens only when what it says changes.
enum GridText {

    /// What one cell has been told to do.
    struct Cell: Equatable {
        /// How much of this cell is inside a letterform, 0…1. Drives
        /// brightness; in letters mode it is the fade of the character.
        var emphasis: Float = 0
        /// Index into the message atlas, `blank` for "draw nothing at all", or
        /// -1 for "draw the rain's own glyph". Only set in letters mode.
        var letter: Int = -1
        /// The leading edge of a word being written or erased. Drawn in the
        /// cursor's colour, whatever the text is otherwise set to.
        var isCursor = false
        /// Which of the two put this cell here. The clock and the phrases have
        /// their own typeface, legibility and colour, so every cell has to say
        /// which set of those it belongs to — one grid, two looks.
        var fromClock = false

        /// A cell inside a word but showing no character — the spaces between
        /// its words. Held blank rather than left to the rain, so a phrase
        /// does not have code falling through the middle of it.
        static let blank = 254
    }

    struct Grid {
        let columns: Int
        let rows: Int
        var cells: [Cell]

        init(columns: Int, rows: Int) {
            self.columns = max(1, columns)
            self.rows = max(1, rows)
            cells = Array(repeating: Cell(), count: self.columns * self.rows)
        }

        subscript(column: Int, row: Int) -> Cell {
            get { cells[row * columns + column] }
            set { cells[row * columns + column] = newValue }
        }

        var isEmpty: Bool { !cells.contains { $0.emphasis > 0 || $0.letter >= 0 } }

        /// Combines two grids by taking whichever cell says more. Used to lay
        /// a word over a clock without either needing to know about the other.
        mutating func merge(_ other: Grid) {
            guard other.columns == columns, other.rows == rows else { return }
            for i in cells.indices where other.cells[i].emphasis > cells[i].emphasis {
                cells[i] = other.cells[i]
            }
        }
    }

    /// The part of the grid the screen actually shows.
    ///
    /// Less of it than you would think, and not the part you would guess. The
    /// rain is drawn on a quad scaled by the aspect ratio, so on a wide screen
    /// the quad is taller than the viewport and only its middle band is ever
    /// seen — on 16:9 with an eighty-cell grid, rows 15 to 65. The band is
    /// *centred*, so text placed near row 0 is as invisible as text placed near
    /// row 80. `glyphHeightToWidth` narrows it further.
    ///
    /// Cells outside this exist and are simulated; they are simply never
    /// sampled. Writing text into them looks, from the front, exactly like text
    /// that failed to appear.
    struct Visible {
        var firstColumn: Int
        var lastColumn: Int
        var firstRow: Int
        var lastRow: Int

        var columns: Int { max(1, lastColumn - firstColumn + 1) }
        var rows: Int { max(1, lastRow - firstRow + 1) }

        /// Everything, for callers that have no view to speak of.
        static func all(columns: Int, rows: Int) -> Visible {
            Visible(firstColumn: 0, lastColumn: columns - 1,
                    firstRow: 0, lastRow: rows - 1)
        }
    }

    /// Where in the grid a piece of text sits, in cells from the top-left.
    struct Placement {
        var centreColumn: Double
        var centreRow: Double
    }

    // MARK: - Shape

    /// Draws text large and marks the cells its letterforms cover.
    ///
    /// `heightFraction` is the cap height as a share of the grid's height, and
    /// `screenAspect` squeezes the drawing horizontally: the rain's grid is
    /// square in *cells* but is stretched across the whole screen, so text
    /// drawn without that correction comes out wide.
    static func shape(_ text: String,
                      in grid: inout Grid,
                      fontNamed fontName: String?,
                      heightFraction: Double,
                      placement: Placement,
                      screenAspect: Float,
                      fade: Double) {
        shape(lines: [(text, 1.0)], in: &grid, fontNamed: fontName,
              heightFraction: heightFraction, placement: placement,
              screenAspect: screenAspect, fade: fade)
    }

    /// Several lines, each at its own share of the size.
    ///
    /// A clock with the date under it is the reason this exists: putting both
    /// on one line means shrinking the time until neither can be read, which
    /// is the wrong trade for something you glance at.
    static func shape(lines: [(text: String, scale: Double)],
                      in grid: inout Grid,
                      fontNamed fontName: String?,
                      heightFraction: Double,
                      placement: Placement,
                      screenAspect: Float,
                      fade: Double,
                      gapFraction: Double = 0.18,
                      codeGlyphs: CodeGlyphs? = nil) {

        let drawable = lines.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !drawable.isEmpty, fade > 0 else { return }

        // Rasterise at a few times the grid resolution and average down, so a
        // cell that a stroke only clips reads as partly covered rather than
        // being an all-or-nothing decision. That is what keeps the edges of
        // big letters from looking like a staircase.
        let supersample = 4
        let width = grid.columns * supersample
        let height = grid.rows * supersample

        var pixels = [UInt8](repeating: 0, count: width * height)
        let context = pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)
        }
        guard let context else { return }

        // Grid space is square in cells; the screen is not. Squeezing by the
        // aspect here is what makes a circle drawn in the grid come out round
        // on screen.
        let squeeze = CGFloat(1 / max(0.01, screenAspect))

        struct Measured {
            var line: CTLine
            var width: CGFloat
            var ascent: CGFloat
            var descent: CGFloat
        }

        // CoreText's own attribute keys, not AppKit's: the colour one asks it
        // to draw in whatever the context is set to, which is the only way to
        // be sure the text is not drawn black on black.
        func measure(_ text: String, _ size: Double) -> Measured {
            let font = resolveFont(fontName, size: max(4, size))
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: text,
                attributes: [
                    kCTFontAttributeName as NSAttributedString.Key: font,
                    kCTForegroundColorFromContextAttributeName as NSAttributedString.Key: true,
                ]))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            return Measured(line: line, width: width, ascent: ascent, descent: descent)
        }

        let texts = drawable.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let basePointSize = heightFraction * Double(height)

        // The rain's own code, drawn large. Every cell of the atlas is the same
        // size, so laying a line out is arithmetic rather than typography, and
        // the field is sampled at the destination's resolution so the edge is
        // as sharp at a quarter of the screen as it is in a single cell.
        if let code = codeGlyphs, texts.allSatisfy({ $0.allSatisfy(code.has) }) {
            shapeFromCode(code, texts: texts, scales: drawable.map { $0.scale },
                          into: &pixels, width: width, height: height,
                          basePointSize: basePointSize, squeeze: Double(squeeze),
                          gapFraction: gapFraction, placement: placement, grid: grid)
            averageDown(pixels, into: &grid, width: width,
                        supersample: supersample, fade: fade)
            return
        }
        var measured = zip(texts, drawable).map { measure($0, basePointSize * $1.scale) }
        guard measured.allSatisfy({ $0.width > 0 }) else { return }

        // Text too wide for the grid would run off both sides and be
        // unreadable, so everything shrinks together to fit. A clock with
        // seconds is half again as wide as one without, and nobody wants to
        // discover that by having the hours disappear off the edge.
        let usable = CGFloat(width) * 0.94
        let widest = measured.map { $0.width * squeeze }.max() ?? 0
        if widest > usable {
            let shrink = Double(usable / widest)
            measured = zip(texts, drawable).map {
                measure($0, basePointSize * $1.scale * shrink)
            }
            guard measured.allSatisfy({ $0.width > 0 }) else { return }
        }

        let gap = CGFloat(basePointSize) * CGFloat(max(0, gapFraction))
        let totalHeight = measured.reduce(CGFloat(0)) { $0 + $1.ascent + $1.descent }
            + gap * CGFloat(max(0, measured.count - 1))

        let centreX = CGFloat(placement.centreColumn / Double(grid.columns)) * CGFloat(width)
        // CoreGraphics draws with y up; the grid is indexed from the top.
        let centreY = CGFloat(1 - placement.centreRow / Double(grid.rows)) * CGFloat(height)

        context.saveGState()
        context.setFillColor(gray: 1, alpha: 1)
        context.translateBy(x: centreX, y: centreY)
        context.scaleBy(x: squeeze, y: 1)

        var cursor = totalHeight / 2
        for item in measured {
            cursor -= item.ascent
            context.saveGState()
            // Centre on the text's own ink, not its typographic box, so a
            // string of digits sits where it looks like it should.
            context.translateBy(x: -item.width / 2, y: cursor)
            context.textPosition = .zero
            CTLineDraw(item.line, context)
            context.restoreGState()
            cursor -= item.descent + gap
        }
        context.restoreGState()

        averageDown(pixels, into: &grid, width: width,
                    supersample: supersample, fade: fade)
    }

    /// Average each block of supersamples down into its cell.
    private static func averageDown(_ pixels: [UInt8], into grid: inout Grid,
                                    width: Int, supersample: Int, fade: Double) {
        let inverse = 1.0 / Float(supersample * supersample * 255)
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                var total = 0
                for y in 0..<supersample {
                    let line = (row * supersample + y) * width + column * supersample
                    for x in 0..<supersample {
                        total += Int(pixels[line + x])
                    }
                }
                guard total > 0 else { continue }
                let coverage = Float(total) * inverse * Float(fade)
                if coverage > grid[column, row].emphasis {
                    grid[column, row].emphasis = min(1, coverage)
                }
            }
        }
    }

    /// Draws the lines from the code atlas into the supersampled buffer.
    ///
    /// Monospaced: each glyph gets a square box of the line's own size, so a
    /// line is as wide as its characters are many. Everything shrinks together
    /// to fit, the same way the typeface path does — a clock with seconds is
    /// half again as wide as one without.
    private static func shapeFromCode(_ code: CodeGlyphs, texts: [String], scales: [Double],
                                      into pixels: inout [UInt8], width: Int, height: Int,
                                      basePointSize: Double, squeeze: Double,
                                      gapFraction: Double, placement: Placement, grid: Grid) {
        var sizes = zip(texts, scales).map { basePointSize * $0.1 }
        func lineWidth(_ index: Int) -> Double {
            Double(texts[index].count) * sizes[index] * squeeze
        }
        // The same budget the typeface path uses, and for the same reason: text
        // wider than the grid would run off both sides. Worth knowing that the
        // film's glyphs are square where a typeface's digits are about half as
        // wide as they are tall, so the same size setting gives a much wider
        // clock here — which is the size slider's business, not this function's.
        let usable = Double(width) * 0.94
        let widest = (0..<texts.count).map(lineWidth).max() ?? 0
        if widest > usable, widest > 0 {
            let shrink = usable / widest
            sizes = sizes.map { $0 * shrink }
        }

        let gap = basePointSize * max(0, gapFraction)
        let totalHeight = sizes.reduce(0, +) + gap * Double(max(0, sizes.count - 1))
        let centreX = placement.centreColumn / Double(grid.columns) * Double(width)
        let centreY = placement.centreRow / Double(grid.rows) * Double(height)

        var top = centreY - totalHeight / 2
        for (index, text) in texts.enumerated() {
            let size = sizes[index]
            let advance = size * squeeze
            var left = centreX - Double(text.count) * advance / 2
            for character in text {
                let x0 = max(0, Int(left.rounded(.down)))
                let x1 = min(width - 1, Int((left + advance).rounded(.up)))
                let y0 = max(0, Int(top.rounded(.down)))
                let y1 = min(height - 1, Int((top + size).rounded(.up)))
                if x0 <= x1, y0 <= y1, advance > 0, size > 0 {
                    for y in y0...y1 {
                        let v = (Double(y) + 0.5 - top) / size
                        for x in x0...x1 {
                            let u = (Double(x) + 0.5 - left) / advance
                            if code.isInside(character, u: u, v: v) {
                                pixels[y * width + x] = 255
                            }
                        }
                    }
                }
                left += advance
            }
            top += size + gap
        }
    }

    // MARK: - Letters

    /// Places one character per cell.
    ///
    /// `indexOfCharacter` maps a character to its cell in the message atlas;
    /// anything it cannot place is skipped, so a missing glyph leaves a gap
    /// rather than drawing the wrong letter.
    static func letters(_ text: String,
                        in grid: inout Grid,
                        placement: Placement,
                        vertical: Bool,
                        fade: Double,
                        indexOfCharacter: (Character) -> Int?) {
        letters(text, in: &grid, placement: placement, vertical: vertical,
                fades: [Double](repeating: fade, count: text.count),
                cursorAt: nil, indexOfCharacter: indexOfCharacter)
    }

    /// The same, with a fade per character and an optional cursor.
    ///
    /// This is what makes a word write itself: give the characters ahead of
    /// the cursor a fade of zero and the ones behind it their full value, move
    /// the cursor along, and the word appears a letter at a time.
    static func letters(_ text: String,
                        in grid: inout Grid,
                        placement: Placement,
                        vertical: Bool,
                        fades: [Double],
                        cursorAt: Int?,
                        corrupted: [Bool] = [],
                        indexOfCharacter: (Character) -> Int?) {

        // Not trimmed. A space at either end of a message is part of it: it
        // holds its cell blank, which clears the rain around the words instead
        // of letting code fall right up against them.
        guard !text.isEmpty else { return }

        let characters = Array(text)
        let count = characters.count
        let startColumn = placement.centreColumn - (vertical ? 0 : Double(count - 1) / 2)
        let startRow = placement.centreRow - (vertical ? Double(count - 1) / 2 : 0)

        for (offset, character) in characters.enumerated() {
            let fade = offset < fades.count ? fades[offset] : 0
            let isCursor = cursorAt == offset
            guard fade > 0 || isCursor else { continue }

            let column = Int((startColumn + (vertical ? 0 : Double(offset))).rounded())
            let row = Int((startRow + (vertical ? Double(offset) : 0)).rounded())
            guard column >= 0, column < grid.columns, row >= 0, row < grid.rows else { continue }

            // A corrupted cell keeps the phrase's brightness and gives up its
            // character: `letter: -1` is "draw the rain's own glyph", which
            // also puts the cell back on the cycle it was taken off. The word
            // stays visible as a shape while it turns back into code.
            //
            // Before the space, deliberately. Corruption is the phrase handing
            // its cells back to the rain, and a space is a cell like any
            // other: held blank while the phrase is being read, and filled
            // with falling code again once the phrase stops being one. Tested
            // the other way round, a corrupting phrase kept its gaps punched
            // out of the rain long after every letter had gone back to code.
            if offset < corrupted.count, corrupted[offset] {
                grid[column, row] = Cell(emphasis: Float(min(1, fade)), letter: -1)
                continue
            }
            // A space belongs to the word and holds its cell blank, which
            // clears the code out of the gaps between words and at either end
            // of the phrase. The message is the whole line, spaces included:
            // that separation is what makes it read as something laid over the
            // rain rather than as glyphs that happen to spell something.
            if character.isWhitespace {
                grid[column, row] = Cell(emphasis: Float(min(1, fade)), letter: Cell.blank)
                continue
            }
            guard let index = indexOfCharacter(character), index < Cell.blank else { continue }
            grid[column, row] = Cell(emphasis: isCursor ? 1 : Float(min(1, fade)),
                                     letter: index, isCursor: isCursor)
        }
    }

    // MARK: - Fonts

    /// The requested family, or a monospaced system face — which is the right
    /// default for a clock, where digits that change width make the whole
    /// thing jitter.
    static func resolveFont(_ name: String?, size: Double) -> CTFont {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty,
           let font = try? FontOutlines.font(named: name, size: CGFloat(size)) {
            return font
        }
        return CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(size), nil)
    }
}
