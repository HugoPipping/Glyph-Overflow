import Foundation

/// Decides what the rain is saying at any moment.
///
/// Two sources, the clock and a list of words, each with its own schedule.
/// Everything here is a pure function of the configuration and the time, with
/// one deliberate exception — where a word lands is drawn at random when it
/// starts, and then held. That makes the whole thing testable: hand it a fixed
/// date and it produces a fixed answer.
final class GridTextDirector {

    private let config: MatrixConfig
    /// Where the clock comes from. Injected so a test can ask what the rain
    /// says at midnight without waiting for midnight.
    private let now: () -> Date

    // MARK: - The timers, by name
    //
    // Five of them, and they are worth naming because they run one after
    // another rather than all from the same instant.
    //
    // 1. **The gap** — `messageEvery`. From one phrase's *display* timer running
    //    out to the next phrase becoming due. Deliberately not measured from
    //    the previous phrase leaving: it goes on corrupting and fading while
    //    the next one is already waiting its turn.
    // 2. **The wait for rain** — no timer at all. From becoming due to a drop
    //    actually arriving, which takes as long as the rain takes. Nothing is
    //    drawn during it.
    // 3. **The display** — `messageHold`. How long the phrase stands before it is
    //    allowed to start coming apart. When it starts depends on the
    //    direction; see `startDisplayTimer`.
    // 4. **The corruption** — `messageCorrupt`. The window across which the
    //    characters give up being characters, each at its own moment inside it.
    // 5. **The exit fade** — the rain's own trail, `rainTrailSeconds`. How long
    //    the fade takes once a character, or the whole block, is allowed to go.
    //    Not a setting: text written at the rain's scale dies away at the
    //    rain's rate, or it reads as something laid over the top rather than as
    //    the code itself. A character is lit instantly for the same reason.

    /// A phrase that is on screen, or waiting to be.
    ///
    /// Held rather than recomputed so it does not jump around while it is up.
    /// There can be more than one, because the gap timer starts when the
    /// display timer runs out — so the next phrase can be waiting for its drop
    /// while the one before it is still corrupting and fading away.
    private struct ActivePhrase {
        var text: String
        var placement: GridText.Placement
        let vertical: Bool
        /// The top row of the phrase. Settled when it becomes due, except in
        /// the corridor, where the drop that writes the phrase brings its row
        /// along with its column — see `anchor`.
        var topRow: Int
        /// True when the column was chosen in advance rather than being left to
        /// whichever drop turns up first.
        let columnIsFixed: Bool
        /// True when the row was, likewise.
        let rowIsFixed: Bool
        /// Asked to sit centrally, which in a corridor is a stronger pull
        /// towards the middle of the screen rather than one column of the grid.
        var wantsCentre: Bool = false
        /// When the gap timer ran out and it started looking for rain.
        var dueAt: Double
        /// When the rain first touched it. Nil while it is still waiting.
        var anchoredAt: Double?
        /// When the rain's cursor reached each character. A nil entry is a
        /// character no drop has got to yet.
        var writtenAt: [Double?]
        /// When the last character landed.
        var finishedAt: Double?
        /// When the display timer runs out and the corruption may begin.
        var displayEndsAt: Double?
        /// When each character gives up being a character and goes back to
        /// cycling matrix glyphs. Scattered, so the phrase corrupts in no
        /// particular order rather than sweeping tidily along.
        var corruptAt: [Double] = []
        /// Cells a drop has wiped.
        var wiped: [Bool] = []

        var isWriting: Bool { finishedAt == nil }

        /// The characters, kept so spaces can be told apart without walking
        /// the string every frame.
        var characters: [Character] = []
        func isSpace(_ offset: Int) -> Bool {
            offset < characters.count && characters[offset].isWhitespace
        }
    }
    private var active: [ActivePhrase] = []
    /// When the next phrase becomes due — the end of the gap timer.
    private var nextDueAt: Double = 0
    /// Where we are in the list, for the in-turn order.
    private var nextPhraseIndex = 0

    /// How far a drop may have travelled between two frames and still be
    /// followed. At sixty frames a second no drop covers three cells; the
    /// window exists only so that a cell skipped on a slow frame does not stall
    /// a vertical phrase at that cell for ever.
    private static let cursorReach = 3

    // MARK: - How far away a column is
    //
    // Volumetric only. Every column of the corridor is at its own distance, and
    // that distance is a pure function of the column and the clock — so it can
    // be worked out here rather than asked of the GPU:
    //
    //     depth = fract(randomFloat(column, 0) + time · animationSpeed · forwardSpeed)
    //
    // Which matters because in volumetric mode a phrase is written down a
    // single column, so the column it lands in *is* how far away it is. Left to
    // chance, a phrase spawns at the far end of the corridor as often as
    // anywhere else, and by the time anyone notices it, it is a few pixels
    // tall. So a column is only accepted if it is currently within the band the
    // settings ask for.

    /// The shader's own hash, in Swift.
    ///
    /// Kept in `Float` throughout, deliberately. The point is to agree with
    /// `randomFloat` in Rain.metal about which column sits where, and doing the
    /// arithmetic at double precision would quietly disagree.
    static func randomFloat(_ x: Float, _ y: Float) -> Float {
        let a: Float = 12.9898, b: Float = 78.233, c: Float = 43758.5453
        let dt = x * a + y * b
        let sn = fmod(dt, Float.pi)
        let value = sin(sn) * c
        return value - value.rounded(.down)
    }

    /// Where a column is in the corridor, 0 furthest away and 1 at the lens.
    func columnDepth(_ column: Int, at time: Double) -> Double {
        if corridor.holds(column, at: time) { return corridor.depth[column] }
        return GridTextDirector.depth(ofColumn: column, at: time,
                                      speed: config.animationSpeed * config.forwardSpeed)
    }

    private static func depth(ofColumn column: Int, at time: Double,
                              speed: Double) -> Double {
        depth(fromHash: randomFloat(Float(column), 0), at: time, speed: speed)
    }

    private static func depth(fromHash hash: Float, at time: Double,
                              speed: Double) -> Double {
        let travelled = Float(time * speed)
        let depth = hash + travelled
        return Double(depth - depth.rounded(.down))
    }

    // MARK: - The corridor, one frame at a time
    //
    // Where a column is and where it lands on screen are pure functions of the
    // column and the clock, and both are wanted for every column, by every
    // phrase waiting to anchor, on every frame. Working them out once a frame
    // and keeping them costs an array of the column count; not doing so costs a
    // `sinf` per column per phrase per frame.
    //
    // `hash` and `jitter` never change at all — they are the two per-column
    // draws the vertex shader makes — so they survive until the grid is resized.

    private struct Corridor {
        var columns = 0
        var hash: [Float] = []
        var jitter: [Float] = []
        var depth: [Double] = []
        var screenX: [Double] = []
        var time = Double.nan

        func holds(_ column: Int, at moment: Double) -> Bool {
            time == moment && column >= 0 && column < columns
        }
    }
    private var corridor = Corridor()

    /// Nine tenths rather than the whole frame: a glyph has size of its own,
    /// and one whose centre is just inside the edge is half outside it.
    static let screenMargin = 0.9

    private func refreshCorridor(at time: Double) {
        let columns = max(1, lastColumnCount)
        if corridor.columns != columns {
            corridor.columns = columns
            corridor.hash = (0..<columns).map { GridTextDirector.randomFloat(Float($0), 0) }
            corridor.jitter = (0..<columns).map { GridTextDirector.randomFloat(Float($0), 1) }
            corridor.depth = [Double](repeating: 0, count: columns)
            corridor.screenX = [Double](repeating: 0, count: columns)
            corridor.time = .nan
        }
        guard corridor.time != time else { return }
        corridor.time = time
        let speed = config.animationSpeed * config.forwardSpeed
        let width = Double(columns)
        let stretch = 2 / max(0.0001, config.glyphHeightToWidth)
        for column in 0..<columns {
            let depth = GridTextDirector.depth(fromHash: corridor.hash[column],
                                               at: time, speed: speed)
            corridor.depth[column] = depth
            let across = (Double(column) + 0.5) / width - 0.5
            corridor.screenX[column] = across * stretch / (lastAspect * distance(at: depth))
        }
    }

    /// How far the eye is from a column. Right at the lens everything is off
    /// screen except dead centre, and dividing by nothing helps nobody.
    private func distance(at depth: Double) -> Double { max(1 - depth, 0.02) }

    private func columnJitter(_ column: Int) -> Double {
        guard column >= 0, column < corridor.jitter.count else {
            return Double(GridTextDirector.randomFloat(Float(column), 1))
        }
        return Double(corridor.jitter[column])
    }

    /// Where a column lands across the screen, ±1 at the edges of the frame.
    ///
    /// A quad's horizontal position is fixed in the *world*; how far across the
    /// screen it lands depends on how near it is. The model transform is a
    /// translation of one along z and the camera a right-handed perspective
    /// with a ninety degree field of view, so `f` is 1 and the whole projection
    /// comes to
    ///
    ///     x_screen = x_world / (aspect · (1 − depth))
    ///
    /// which means a column sweeps outward as it approaches and leaves the
    /// frame at the side. Every column does, eventually.
    func screenX(_ column: Int, at time: Double) -> Double {
        if corridor.holds(column, at: time) { return corridor.screenX[column] }
        let across = (Double(column) + 0.5) / Double(max(1, lastColumnCount)) - 0.5
        let world = across * 2 / max(0.0001, config.glyphHeightToWidth)
        return world / (lastAspect * distance(at: columnDepth(column, at: time)))
    }

    /// Where one cell of a column lands down the screen, ±1 at top and bottom.
    ///
    /// The row is spaced by `glyphVerticalSpacing` and the whole column is
    /// nudged by its own draw of the hash — both of which `rainVertex` does and
    /// neither of which the old horizontal-only test knew about.
    func screenY(column: Int, row: Int, at time: Double) -> Double {
        let rows = Double(max(1, lastRowCount))
        let down = (Double(row) * config.glyphVerticalSpacing + 0.5
                    + columnJitter(column)) / rows
        return (1 - 2 * down) / distance(at: columnDepth(column, at: time))
    }

    /// How tall a glyph in this column is, as a share of the screen's height.
    func glyphShare(_ column: Int, at time: Double) -> Double {
        (1 / Double(max(1, lastRowCount))) / distance(at: columnDepth(column, at: time))
    }

    /// Whether every cell of a phrase written here would be inside the frame.
    func phraseFits(column: Int, topRow: Int, cells: Int, at time: Double) -> Bool {
        guard config.volumetric else { return true }
        guard abs(screenX(column, at: time)) <= GridTextDirector.screenMargin else { return false }
        // Only the two ends need testing: between them the rows run monotonically
        // down the screen.
        return abs(screenY(column: column, row: topRow, at: time))
                <= GridTextDirector.screenMargin
            && abs(screenY(column: column, row: topRow + cells - 1, at: time))
                <= GridTextDirector.screenMargin
    }

    /// Whether a glyph here is big enough to be worth writing on.
    func glyphIsBigEnough(_ column: Int, at time: Double) -> Bool {
        guard config.volumetric else { return true }
        return glyphShare(column, at: time) >= config.volumetricTextMinGlyph
    }

    /// The nearest a phrase of this many cells can be and still fit.
    ///
    /// Its height on screen is `cells / (rows · (1 − depth))`, so asking for a
    /// depth past this asks for something that cannot be drawn. The old code
    /// answered by never anchoring at all, which from the front is exactly what
    /// a slider that does nothing looks like.
    func deepestThatFits(cells: Int) -> Double {
        guard cells > 0 else { return 1 }
        let span = Double(cells) * max(0.0001, config.glyphVerticalSpacing)
        return 1 - span / (GridTextDirector.screenMargin * Double(max(1, lastRowCount)))
    }

    /// The distance actually aimed at: what was asked for, brought back to
    /// somewhere this particular phrase can be drawn.
    func targetDepth(cells: Int) -> Double {
        guard config.volumetric else { return config.volumetricTextDepth }
        return min(max(0, config.volumetricTextDepth), max(0, deepestThatFits(cells: cells)))
    }

    /// How many phrases have been started since this director was made.
    ///
    /// The thing worth asserting about a phrase that can never anchor is not
    /// what it draws — it draws nothing either way — but whether the *next* one
    /// ever gets its turn. This counts turns.
    private(set) var phrasesStartedForTesting = 0

    /// The column the first live phrase settled on, for tests to check against.
    ///
    /// Exposed because the thing worth asserting is not that the arithmetic is
    /// right but that the column a phrase *actually lands in* is inside the
    /// band — and that is decided several layers down, in the anchor.
    var anchoredColumnForTesting: Int? {
        active.first { $0.anchoredAt != nil }
            .map { Int($0.placement.centreColumn.rounded()) }
    }

    /// Every phrase that has settled somewhere, as it settled.
    ///
    /// Recorded rather than read back off the live list because what is worth
    /// measuring is the *distribution* — where a few hundred phrases chose to
    /// go — and by the time anyone looks, most of them have left.
    struct Landing {
        let column: Int
        let topRow: Int
        let cells: Int
        let at: Double
    }
    private(set) var landingsForTesting: [Landing] = []

    /// How much harder a phrase that asked to sit centrally is pulled in.
    ///
    /// "Centre" in a corridor cannot be a column. An earlier version took the
    /// middle third of the *grid*, which in a corridor is a random scatter
    /// across the screen — the middle of the grid is only the middle of the
    /// picture for a column that is far away. So asking for centre now asks for
    /// more of the same pull every phrase gets, measured where it belongs, on
    /// the screen.
    static let centreBonus = 1.5

    /// Whether a column at its current depth would land on the screen at all.
    ///
    /// This is the part that cannot be guessed at, and the reason placing text
    /// evenly across the grid is wrong in a corridor. A quad's horizontal
    /// position is fixed in the *world*; how far across the screen it lands
    /// depends on how near it is. Working the projection through — the model
    /// transform is a translation of one along z, and the camera a right-handed
    /// perspective with a ninety degree field of view, so `f` is 1 — gives
    ///
    ///     x_screen = x_world / (aspect · (1 − depth))
    ///
    /// so the band of columns that is on screen narrows to nothing as a column
    /// approaches the lens. A column near the edge of the grid is off the side
    /// of the screen long before it arrives, which is why text placed evenly
    /// appeared "way off in the distance" most of the time: the near columns
    /// where it would have been big were exactly the ones that had left the
    /// frame.
    ///
    /// Biasing towards the middle falls out of this rather than being a
    /// preference: the closer a phrase is, the closer to the centre it has to
    /// be to be seen at all.
    func columnIsOnScreen(_ column: Int, at time: Double) -> Bool {
        guard config.volumetric else { return true }
        return abs(screenX(column, at: time)) <= GridTextDirector.screenMargin
    }

    /// Whether a column is close enough to the depth text is asked to sit at.
    ///
    /// Only ever false in volumetric mode; flat rain has one plane and every
    /// column is as good as another. The comparison wraps, because the corridor
    /// does: a column at 0.98 is near one at 0.02, not the whole depth away.
    ///
    /// The fence is centred on `targetDepth`, not on the raw setting, so that a
    /// narrow spread around a distance no phrase of this length could occupy
    /// does not simply refuse everything.
    func depthAllows(column: Int, at time: Double, cells: Int = 0) -> Bool {
        guard config.volumetric else { return true }
        return depthGap(column, at: time, cells: cells) <= config.volumetricTextDepthSpread
    }

    /// How far a column is from the distance being aimed at, the short way
    /// round the corridor.
    private func depthGap(_ column: Int, at time: Double, cells: Int) -> Double {
        let gap = abs(columnDepth(column, at: time) - targetDepth(cells: cells))
        return min(gap, 1 - gap)
    }

    /// A long stop for a phrase that is only allowed to leave by being wiped.
    /// In principle no drop need ever come; without this the screen could
    /// slowly fill with phrases nothing is able to take away.
    static let exitPatience: Double = 120

    /// Which columns the screen shows, remembered from the last `grid` call.
    ///
    /// Kept here because the vertical anchor is chosen in `observe`, which runs
    /// every frame and is handed no view of its own. A phrase anchored to a
    /// column nobody can see would wait for rain, be written, and never appear.
    private var visibleColumns: Range<Int> = 0..<1
    /// The shape of the screen and the width of the grid, kept from the last
    /// frame so the corridor's geometry can be worked out where a column is
    /// chosen — which happens in `observe`, and is handed neither.
    private var lastAspect: Double = 16.0 / 9
    private var lastColumnCount: Int = 1
    /// How many rows the grid has. Taken from `observe`, which is handed the
    /// whole cursor bitmap and so knows both dimensions exactly.
    private var lastRowCount: Int = 1

    /// Where the clock sits when its position is random — chosen once per
    /// appearance, not per frame.
    private var clockPlacement: GridText.Placement?
    /// Which appearance the random placement was rolled for — a count, not a
    /// moment.
    private var clockShownAt: Double = 0

    // MARK: - The clock, once the rain has written it
    //
    // In letters style the clock arrives the way a message does: it waits for
    // one of the rain's own drops and is written in its wake. After that it is
    // *not* rewritten — the digits change where they stand, because a clock
    // that had to wait for rain every minute would spend most of its life
    // telling you nothing.
    //
    // The one exception is a vertical clock placed at random, which moves: once
    // `clockEvery` seconds have passed it gives up its column and is written
    // somewhere else. Everything fixed — centred, top, bottom, or horizontal —
    // stays where it was first written.
    //
    // There can be more than one at a time. `clockEvery` is a **rate**, the way
    // `messageEvery` is: a clock becomes due every so many seconds and goes up
    // as soon as there is somewhere to put it, whatever became of the last one.
    // It used to be a wait — the timer did not even start until the previous
    // clock had finished fading — so a long stay and a short gap gave you one
    // clock rather than the screenful they plainly ask for. Nought still means
    // what it always meant, one clock always on, because that is what a clock
    // is usually for.

    private struct WrittenClock {
        var placement: GridText.Placement
        let vertical: Bool
        /// When this one was made, so it can give up waiting on its own clock
        /// rather than on a shared one that the next arrival would reset.
        let createdAt: Double
        /// True when the column was settled in advance rather than left to
        /// whichever drop arrived first.
        let columnIsFixed: Bool
        /// True when the row was. False only in the corridor, where the drop
        /// brings the row too and `clockPosition` becomes a leaning rather
        /// than a rule.
        let rowIsFixed: Bool
        /// When a drop reached each cell of the block, in reading order.
        var writtenAt: [Double?]
        var anchoredAt: Double?
        /// When the last cell landed, and the clock became a clock.
        var finishedAt: Double?
        /// The rest of a message's life, which the clock now lives too: it
        /// stands for its while, corrupts back into code a cell at a time, and
        /// leaves — by fading from the top or by a drop carrying it off. Then
        /// it is written somewhere again. See `rainWritten`, which does the
        /// arithmetic for both.
        var displayEndsAt: Double?
        var corruptAt: [Double] = []
        var wiped: [Bool] = []
        var isWriting: Bool { finishedAt == nil }
    }
    /// Every clock the rain is writing, holding, or taking away. Usually one.
    private var writtenClocks: [WrittenClock] = []
    /// When the next clock may look for rain.
    private var clockDueAt: Double = 0

    /// How many clocks are up, for tests to count. The distribution is the
    /// thing worth asserting, and by the time a scan of the grid could tell
    /// two blocks apart they may have merged into one region of lit cells.
    var writtenClockCountForTesting: Int { writtenClocks.count }

    /// True when the clock is written into the rain rather than drawn over it.
    private var clockIsWritten: Bool {
        config.clock && config.clockStyle == "glyphs"
    }

    /// Where each character of the clock sits, in reading order.
    ///
    /// Vertical runs the time down a column and carries the date on down the
    /// same column below it, with a blank cell between them so the two do not
    /// read as one number. Horizontal keeps them on two rows, as they were.
    private func clockLayout(at placement: GridText.Placement,
                             vertical: Bool) -> [(character: Character,
                                                  column: Int, row: Int)] {
        let lines = clockLines().map { $0.text }
        guard !lines.isEmpty else { return [] }
        var layout: [(Character, Int, Int)] = []
        if vertical {
            var characters: [Character] = []
            for (index, line) in lines.enumerated() {
                if index > 0 { characters.append(" ") }
                characters.append(contentsOf: line)
            }
            let column = Int(placement.centreColumn.rounded())
            let top = placement.centreRow - Double(characters.count - 1) / 2
            for (offset, character) in characters.enumerated() {
                layout.append((GridTextDirector.verticalMark(character),
                               column, Int((top + Double(offset)).rounded())))
            }
        } else {
            var row = placement.centreRow
            for line in lines {
                let characters = Array(line)
                let left = placement.centreColumn - Double(characters.count - 1) / 2
                for (offset, character) in characters.enumerated() {
                    layout.append((character, Int((left + Double(offset)).rounded()),
                                   Int(row.rounded())))
                }
                row += 2
            }
        }
        return layout
    }

    /// The form of a mark for text that runs downward.
    ///
    /// Both of the clock's marks are drawn for a line and are wrong in a
    /// column. A full stop sits on the baseline: along a line that separates
    /// two numbers, but down a column it sits under the digit above rather than
    /// between two — measured at 54 of 64 against the digits' own 31.5, which
    /// is not "a bit low", it is in the wrong cell's worth of space. A colon's
    /// two dots stacked are simply two more things in a stack of digits, saying
    /// nothing about division.
    ///
    /// Unicode keeps a block for exactly this — Vertical Forms, U+FE10–FE1F —
    /// whose vertical colon lays the dots side by side, and fonts switch these
    /// in through the OpenType `vert` feature. These are the same two
    /// substitutions, made in the film's own code: `·` is the matrix code's own
    /// centred dot, and `︓` is the colon turned a quarter.
    ///
    /// Always one character for one, so no layout, count or offset moves.
    static func verticalMark(_ character: Character) -> Character {
        switch character {
        case ".": return "·"
        case ":": return "︓"
        default: return character
        }
    }

    /// And back again, for an atlas that cannot draw the vertical form.
    ///
    /// Only the clock's own code atlas is built with these. A real typeface
    /// named in `clockFont` will have `·`, since every Mac font does, and will
    /// almost certainly not have `︓` — and a character the atlas cannot draw
    /// leaves the cell empty, which is a hole in the middle of the time. Far
    /// better a colon standing upright than no colon at all.
    static func flatMark(_ character: Character) -> Character {
        switch character {
        case "·": return "."
        case "︓": return ":"
        default: return character
        }
    }

    /// True when another clock is due to start looking for rain.
    ///
    /// Split out because `signature` has to ask the same question. The grid is
    /// only rebuilt when the signature changes, and starting a clock happens in
    /// `grid()` — so if the two ever disagree, a clock that is due never gets
    /// made. That is exactly the bug the phrases had once; see `signature`.
    /// A ceiling on how many clocks may be waiting or up at once.
    ///
    /// Found by taking the nought-is-not-a-rate rule out to see what the tests
    /// would say: they said nothing, because the run never finished. Nothing
    /// else bounds this. A clock still waiting for rain holds no cells, so the
    /// occupancy check cannot refuse it, and a gap of a hundredth of a second
    /// would make one every frame for the twenty seconds it takes patience to
    /// start retiring them — two thousand clocks, none of them yet drawn.
    /// Sixteen is more than anyone could read and costs nothing to hold.
    static let clockLimit = 16

    private func clockIsDue(at time: Double) -> Bool {
        guard clockIsWritten, writtenClocks.count < GridTextDirector.clockLimit else {
            return false
        }
        // Nought is not a rate at all. It has always meant "keep it on screen",
        // so it keeps meaning one clock, replaced the moment the last has gone.
        guard max(0, config.clockEvery) > 0 else { return writtenClocks.isEmpty }
        return time >= clockDueAt
    }

    /// How much of the grid a written clock covers: rows down, columns across.
    ///
    /// Vertical is one column and a cell per character; horizontal is the
    /// longest line across and two rows per line, less the gap after the last.
    private func writtenClockExtent(vertical: Bool) -> (down: Int, across: Int) {
        let lines = clockLines().map { $0.text }
        guard !lines.isEmpty else { return (0, 0) }
        if vertical {
            return (lines.reduce(0) { $0 + $1.count } + lines.count - 1, 1)
        }
        return (max(1, lines.count * 2 - 1), lines.map(\.count).max() ?? 1)
    }

    /// Retire the clocks that have gone, and start another if one is due.
    private func updateWrittenClock(in seen: GridText.Visible, gridRows: Int,
                                    heightScale: Double, time: Double) {
        guard clockIsWritten else { writtenClocks.removeAll(); return }

        let vertical = config.clockOrientation == "vertical"
        let atRandom = config.clockPosition == "random"
        // The orientation being changed underneath one that is already up.
        writtenClocks.removeAll { $0.vertical != vertical }
        writtenClocks.removeAll { hasLeft(clock: $0, time: time) }

        guard clockIsDue(at: time) else { return }

        // A fresh roll for each one. The cached placement is for the drawn
        // clock, which asks for it every frame and would otherwise wander.
        var placement = placementForClock(in: seen, heightScale: heightScale,
                                          time: time, fresh: true,
                                          extent: writtenClockExtent(vertical: vertical))
        var layout = clockLayout(at: placement, vertical: vertical)
        guard !layout.isEmpty else { return }

        // Every cell needs a row beneath it for the drop that writes it. That
        // row only has to exist — it may be below the last one on screen — but
        // below the last one in the *grid* there is nothing at all, and a clock
        // ending there could never be finished.
        let lowest = layout.map(\.row).max() ?? 0
        let highest = layout.map(\.row).min() ?? 0
        let shift = min(0, gridRows - 2 - lowest) - min(0, highest)
        if shift != 0 {
            placement.centreRow += Double(shift)
            layout = clockLayout(at: placement, vertical: vertical)
        }

        let columnIsFixed = !vertical || (!atRandom && !config.volumetric)
        let rowIsFixed = !vertical || !config.volumetric
        // Where both are settled here, the cells have to be free — otherwise a
        // second clock at a fixed position would be written straight over the
        // first. Where they are not, the anchor makes the same check with the
        // real cells once a drop has offered some. Refusing leaves it due, so
        // it goes up the moment there is room: a centred clock therefore stays
        // one at a time however short the gap, which is the only sane reading
        // of "another clock, in the same place".
        if columnIsFixed, rowIsFixed {
            let taken = occupiedCells(forClockAt: nil)
            let clash = layout.contains {
                taken.contains(CellKey(column: $0.column, row: $0.row))
            }
            if clash { return }
        }

        // Due on the schedule's own clock, not on whichever frame noticed. If
        // it has fallen a long way behind — the clock switched off for an hour
        // — start from now rather than playing catch-up through clocks that
        // are already over.
        let every = max(0, config.clockEvery)
        let stale = max(0, config.clockHold) + max(0, config.messageCorrupt)
        let due = (time - clockDueAt) < stale ? clockDueAt : time
        clockDueAt = due + every

        writtenClocks.append(
            WrittenClock(placement: placement, vertical: vertical, createdAt: time,
                         columnIsFixed: columnIsFixed, rowIsFixed: rowIsFixed,
                         writtenAt: [Double?](repeating: nil, count: layout.count),
                         anchoredAt: nil, finishedAt: nil))
    }

    /// Has this clock finished leaving — or given up arriving?
    ///
    /// The mirror of `hasLeft(_ phrase:)`, and it needs the same escape hatch:
    /// a clock that can never be written would otherwise hold its cells for
    /// ever and every clock after it would be refused them.
    private func hasLeft(clock: WrittenClock, time: Double) -> Bool {
        if clock.finishedAt == nil {
            // Waiting for a drop that may never come — a fixed column the rain
            // avoids, or a distance band nothing currently satisfies.
            if clock.vertical, clock.anchoredAt == nil {
                return time > clock.createdAt + GridTextDirector.anchorPatience
            }
            // Part-written. A horizontal clock needs a drop in every column it
            // occupies, which is slower and worth much more patience.
            return time > clock.createdAt + GridTextDirector.exitPatience
        }
        if rainWritten(view(ofClock: clock), time: time).fades.allSatisfy({ $0 <= 0 }) {
            return true
        }
        return time > (clock.corruptAt.max() ?? time) + GridTextDirector.exitPatience
    }

    /// Light whatever the rain has reached of each clock.
    private func advanceWrittenClock(time: Double) {
        guard clockIsWritten else { return }
        for index in writtenClocks.indices where writtenClocks[index].isWriting {
            var clock = writtenClocks[index]
            advance(&clock, at: index, time: time)
            writtenClocks[index] = clock
        }
    }

    private func advance(_ clock: inout WrittenClock, at index: Int, time: Double) {
        var layout = clockLayout(at: clock.placement, vertical: clock.vertical)
        guard !layout.isEmpty else { return }
        // The time can change length while it is being written — a date can go
        // from 3.8.2026 to 13.8.2026 overnight. Cells that appear late are
        // simply not written yet.
        if clock.writtenAt.count != layout.count {
            clock.writtenAt = (0..<layout.count).map {
                $0 < clock.writtenAt.count ? clock.writtenAt[$0] : nil
            }
        }

        if clock.vertical, clock.anchoredAt == nil {
            // The same question a phrase asks, so the clock gets the same
            // answer: the distance band, the whole block on screen, and the
            // pull towards the middle. It also gets the two things it never
            // had — the cells other phrases hold, so it stops being written
            // straight over one, and a limit on how long it may wait.
            let wanted = layout[0].row
            let landing = anchor(cells: layout.count,
                                 fixedTopRow: clock.rowIsFixed ? wanted : nil,
                                 fixedColumn: clock.columnIsFixed ? layout[0].column : nil,
                                 preferredRow: clock.rowIsFixed ? nil : wanted,
                                 extraBias: config.clockPosition == "random"
                                     ? 0 : GridTextDirector.centreBonus,
                                 waited: time - clock.createdAt,
                                 avoiding: occupiedCells(forClockAt: index), at: time)
            // Nothing it may use has come. It keeps waiting, and `hasLeft`
            // lets it go once its patience is spent — which is where every
            // other way of leaving is decided too.
            guard let landing else { return }
            clock.placement.centreColumn = Double(landing.column)
            clock.placement.centreRow = Double(landing.topRow)
                + Double(layout.count - 1) / 2
            layout = clockLayout(at: clock.placement, vertical: true)
            clock.anchoredAt = time
            if writeBehind == 1 { clock.writtenAt[0] = time }
        } else if clock.vertical {
            // One drop, in order, the same way a vertical message is written.
            if let next = clock.writtenAt.firstIndex(where: { $0 == nil }) {
                var reached: Int?
                for step in 0..<GridTextDirector.cursorReach {
                    let offset = next + step
                    guard offset < layout.count else { break }
                    if isCursor(column: layout[offset].column,
                                row: layout[offset].row + writeBehind) {
                        reached = offset
                    }
                }
                if let reached { for offset in next...reached { clock.writtenAt[offset] = time } }
            }
        } else {
            // A drop per column, arriving in no order.
            for (offset, cell) in layout.enumerated() where clock.writtenAt[offset] == nil {
                if isCursor(column: cell.column, row: cell.row + writeBehind) {
                    clock.writtenAt[offset] = time
                }
            }
        }

        // A blank between the time and the date has nothing to reveal.
        let landed = layout.enumerated().allSatisfy { offset, cell in
            clock.writtenAt[offset] != nil || cell.character.isWhitespace
        }
        if landed {
            clock.finishedAt = time
            // Nought is forever.
            //
            // "Stay for no time at all" is not a thing anyone wants from a
            // clock — it is the one thing on screen you look *at* rather than
            // notice, and a time that leaves the moment it finishes arriving
            // cannot be read. So nought means stay, and the clock is never
            // given a moment to corrupt at: with no corrupt times there is
            // nothing for `rainWritten` to fade and nothing for a drop to wipe,
            // so it simply stands there. The digits go on changing where they
            // stand, because a written clock is rewritten in place rather than
            // written again.
            //
            // Shape style is untouched: there, "always on" is already what
            // `clockEvery=0` means, and its fade is a curve over the cycle
            // rather than a stay of its own.
            guard config.clockHold > 0 else { return }
            // The same three stages a message has, and the same settings drive
            // them: it stands for `clockHold`, then each cell reaches its own
            // moment and goes back to code, then the block leaves.
            clock.displayEndsAt = time + config.clockHold
            let start = max(clock.displayEndsAt ?? time, time)
            let spread = max(0, config.messageCorrupt)
            clock.corruptAt = clock.writtenAt.map { _ in
                start + (spread > 0 ? Double.random(in: 0...spread) : 0)
            }
            clock.wiped = [Bool](repeating: false, count: clock.writtenAt.count)
        }
    }

    /// A drop through a corrupted clock takes it away, exactly as it would a
    /// message.
    private func advanceClockWiping(time: Double) {
        guard config.messageExit != "fade" else { return }
        for index in writtenClocks.indices {
            var clock = writtenClocks[index]
            guard clock.finishedAt != nil, !clock.corruptAt.isEmpty,
                  clock.corruptAt.allSatisfy({ time >= $0 }) else { continue }
            let layout = clockLayout(at: clock.placement, vertical: clock.vertical)
            for (offset, cell) in layout.enumerated() where offset < clock.wiped.count {
                if !clock.wiped[offset], isCursor(column: cell.column, row: cell.row) {
                    clock.wiped[offset] = true
                }
            }
            writtenClocks[index] = clock
        }
    }

    private func view(ofClock clock: WrittenClock) -> ActiveWordView {
        ActiveWordView(vertical: clock.vertical, writtenAt: clock.writtenAt,
                       finishedAt: clock.finishedAt, corruptAt: clock.corruptAt,
                       wiped: clock.wiped)
    }

    /// Draws each clock as far as the rain has got with it, and as far into
    /// leaving as it has gone.
    private func drawWrittenClock(into clock: inout GridText.Grid, time: Double,
                                  indexOfCharacter: (Character) -> Int?) {
        for state in writtenClocks {
            draw(state, into: &clock, time: time, indexOfCharacter: indexOfCharacter)
        }
    }

    private func draw(_ state: WrittenClock, into clock: inout GridText.Grid,
                      time: Double, indexOfCharacter: (Character) -> Int?) {
        let layout = clockLayout(at: state.placement, vertical: state.vertical)
        let written = rainWritten(view(ofClock: state), time: time)
        for (offset, cell) in layout.enumerated() {
            // Once the block is up, cells that appear later — a date growing a
            // digit — belong to it too rather than waiting for their own drop.
            let fade = offset < written.fades.count ? written.fades[offset]
                : (state.finishedAt != nil ? 1 : 0)
            guard fade > 0 else { continue }
            guard cell.column >= 0, cell.column < clock.columns,
                  cell.row >= 0, cell.row < clock.rows else { continue }
            let corrupted = offset < written.corrupted.count && written.corrupted[offset]
            if corrupted {
                // Back to the rain's own glyph, at the clock's brightness.
                clock[cell.column, cell.row] = GridText.Cell(emphasis: Float(min(1, fade)),
                                                             letter: -1)
            } else if cell.character.isWhitespace {
                clock[cell.column, cell.row] = GridText.Cell(emphasis: Float(min(1, fade)),
                                                             letter: GridText.Cell.blank)
            } else if let index = indexOfCharacter(cell.character)
                        ?? indexOfCharacter(GridTextDirector.flatMark(cell.character)) {
                // The vertical form first, the mark it stands for second. Only
                // the clock's own code atlas is built with the vertical forms;
                // a typeface named in `clockFont` will not have the turned
                // colon, and drawing nothing there would leave a hole in the
                // middle of the time. See `flatMark`.
                clock[cell.column, cell.row] = GridText.Cell(emphasis: Float(min(1, fade)),
                                                             letter: index)
            }
        }
    }

    init(config: MatrixConfig, now: @escaping () -> Date = Date.init) {
        self.config = config
        self.now = now
    }

    // MARK: - Waiting for the intro

    /// When the intro sweep has finished switching every column on, in this
    /// file's own clock. 0 means there is nothing to wait for.
    ///
    /// Handed in by the renderer rather than worked out here: the arithmetic
    /// belongs to `introFragment`, and this file has no business knowing the
    /// shader's constants.
    ///
    /// Text used to ignore the intro entirely, so a clock and a message were
    /// already sitting there while the opening wall of rain was still on its
    /// way down the screen — which is the one moment the effect is supposed to
    /// be about the rain arriving.
    var introEndsAt: Double = 0

    private func introHolds(at time: Double) -> Bool { time < introEndsAt }

    /// The column the intro sends its first drop down.
    ///
    /// Handed in like `introEndsAt`, and for the same reason: `introFragment`
    /// gives one column an offset of -1 and every other column -2 or worse, so
    /// that one starts first and falls alone for a moment. Which column that is
    /// belongs to the shader.
    ///
    /// The first message is locked to it. Letting the message take whichever
    /// column the weights liked meant it was written by *a* drop rather than
    /// *the* drop — the message would appear off to one side while the first
    /// drop fell somewhere else entirely, which is not the shot.
    var introFirstColumn: Int?

    /// Whether any phrase has been started yet, for the one exception: the
    /// first message may be written *by* the intro, if asked.
    private var firstPhraseStarted = false

    /// True when nothing is configured to say anything, so the renderer can
    /// skip the whole path.
    ///
    /// The frame counter draws none of this — it is its own pass in screen
    /// space — but it is set in the clock's face and samples the clock's
    /// atlas, and this is what decides whether that atlas is built at all.
    var isIdle: Bool {
        !config.clock && !config.fpsCounter && phrases.isEmpty
    }

    // MARK: - The frame-rate counter, in glyph space
    //
    // Two counters, one setting. In flat rain and behind faux-3D sheets the
    // counter is written into the grid like the clock: the rain's own glyphs,
    // the clock's atlas, in the world rather than on the glass. In the
    // corridor that cannot be done at all — a horizontal string spans columns
    // at different depths and is torn into digits scattered at three distances
    // — so there, and only there, the renderer draws it as an overlay.
    //
    // Which is the partial rollback it looks like: the overlay was made the
    // only way of drawing it, and that lost the in-universe look everywhere
    // the in-universe look was possible.

    /// Frames a second, as the renderer last measured it.
    ///
    /// Handed in rather than measured here: this file is told the time, it does
    /// not look at a clock, and every test in it depends on that.
    var frameRate: Double = 0

    /// What the counter says, updated twice a second.
    ///
    /// Not every frame. The grid is only rasterised when what it says changes —
    /// see `signature` — so a number twitching between 59 and 60 would put the
    /// rasteriser back on the frame-rate treadmill the throttle was written to
    /// keep it off. Twice a second is as often as anyone can read it anyway.
    private var shownRate = 0
    private var rateShownAt = -1.0

    /// True when the counter is this file's business rather than the
    /// renderer's overlay.
    private var countsInGlyphSpace: Bool { config.fpsCounter && !config.volumetric }

    private func rateText(at time: Double) -> String {
        if rateShownAt < 0 || time - rateShownAt >= 0.5 || time < rateShownAt {
            shownRate = max(0, min(999, Int(frameRate.rounded())))
            rateShownAt = time
        }
        return String(shownRate)
    }

    /// Where the counter sits: a corner of what is on screen, inset by whole
    /// cells on both sides.
    private func fpsPlacement(_ characters: Int,
                              in seen: GridText.Visible) -> GridText.Placement {
        let inset = max(0, min(Double(min(seen.columns, seen.rows) / 2 - 1),
                               config.fpsInset))
        let corner = config.fpsCorner
        let right = !corner.lowercased().contains("left")
        let bottom = corner.lowercased().contains("bottom")
        let half = Double(characters - 1) / 2
        let column = right
            ? Double(seen.lastColumn) - inset - half
            : Double(seen.firstColumn) + inset + half
        let row = bottom
            ? Double(seen.lastRow) - inset
            : Double(seen.firstRow) + inset
        return GridText.Placement(centreColumn: column, centreRow: row)
    }

    /// The counter, last of all and over the top of everything.
    ///
    /// Not merged by emphasis the way the clock and the phrases are. Those two
    /// are the picture and it matters which wins; this is an instrument, and an
    /// instrument a message can sit on top of is no instrument.
    private func drawFrameRate(into grid: inout GridText.Grid,
                               in seen: GridText.Visible,
                               time: Double,
                               indexOfCharacter: (Character) -> Int?) {
        guard countsInGlyphSpace else { return }
        let text = rateText(at: time)
        var counter = GridText.Grid(columns: grid.columns, rows: grid.rows)
        GridText.letters(text, in: &counter,
                         placement: fpsPlacement(text.count, in: seen),
                         vertical: false, fade: 1, indexOfCharacter: indexOfCharacter)
        for index in counter.cells.indices where counter.cells[index].emphasis > 0 {
            counter.cells[index].fromClock = true
            grid.cells[index] = counter.cells[index]
        }
    }

    /// True when phrases are written into the rain by the rain's own drops,
    /// rather than simply fading up where they are placed.
    private var isRainWritten: Bool {
        config.messageStyle == "glyphs" && config.messageReveal == "cursor"
    }

    /// The phrases to show right now: the list, unless it is switched off.
    ///
    /// Everything asks this rather than `messageList(config.messages)` directly, so
    /// that the toggle cannot be honoured in one place and forgotten in
    /// another — the schedule, the atlas and the drawing all have to agree.
    var phrases: [String] {
        config.showMessages ? GridTextDirector.messageList(config.messages) : []
    }

    /// The words, split on newlines or vertical bars — a text box wants
    /// newlines, a pasted link wants something that survives a query string.
    static func messageList(_ text: String) -> [String] {
        // Not trimmed: a space at either end of a message is part of it, and
        // holds its cell blank so the rain does not fall right up against the
        // words. A line of nothing but spaces is a message like any other — a
        // moving gap in the code with no letters in it.
        text.split(whereSeparator: { $0 == "\n" || $0 == "|" })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// What the clock reads right now, as one line per part.
    ///
    /// The date is its own line at under half the size, so adding it does not
    /// shrink the time to fit them side by side.
    func clockLines() -> [(text: String, scale: Double)] {
        var lines: [(String, Double)] = [(clockText(), 1.0)]
        if config.clockDate {
            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            // Numerals only, European order. A clock made of code has no
            // business spelling "Mar", and month names would drag most of the
            // alphabet into an atlas that otherwise needs ten digits and two
            // marks.
            dateFormatter.dateFormat = "d.M.yyyy"
            lines.append((dateFormatter.string(from: now()),
                          max(0.1, config.clockDateSize)))
        }
        return lines
    }

    /// What the clock reads right now.
    func clockText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var format = config.clock24 ? "HH:mm" : "h:mm"
        if config.clockSeconds { format += ":ss" }
        // AM and PM are letters, and the rain's own code has none — it has ten
        // digits, a colon and a full stop and nothing else. A twelve-hour clock
        // set in it simply goes without the suffix rather than showing two gaps
        // where the letters could not be found.
        if !config.clock24, !clockIsCode { format += " a" }
        formatter.dateFormat = format
        return formatter.string(from: now())
    }

    /// True when the clock is set in the rain's own code at the rain's own
    /// scale. Shape style draws letterforms with CoreText and so needs a real
    /// typeface, whatever the clock is otherwise set to.
    private var clockIsCode: Bool {
        config.clockUsesCode && config.clockStyle == "glyphs"
    }

    /// Builds the grid for this moment.
    ///
    /// `time` is the renderer's own clock in seconds, used for scheduling and
    /// fades; `now()` supplies the wall time the clock displays. Keeping those
    /// separate is what lets a test scrub through the schedule without the
    /// displayed time drifting underneath it.
    /// `visibleRows` is how many of the grid's rows the screen actually shows.
    /// It is usually fewer than all of them: the shader divides the vertical
    /// coordinate by `glyphHeightToWidth`, which is 1.35 on most versions, so
    /// the bottom quarter of the grid exists but is below the bottom edge.
    /// Text has to be placed inside that band or it is written where nobody
    /// can see it — a vertical phrase would simply run off the bottom.
    /// The clock and the phrases have their own atlases when their typefaces
    /// differ, so each brings its own character-to-cell map. One map is passed
    /// when they share a face, which is the usual case.
    func grid(columns: Int, rows: Int, visible: GridText.Visible? = nil, time: Double,
              screenAspect: Float,
              indexOfClockCharacter: ((Character) -> Int?)? = nil,
              indexOfCharacter: (Character) -> Int?) -> GridText.Grid {

        var grid = GridText.Grid(columns: columns, rows: rows)
        // The grid is as tall as it is; only placement is confined.
        let seen = visible ?? GridText.Visible.all(columns: columns, rows: rows)
        visibleColumns = seen.firstColumn..<(seen.lastColumn + 1)
        lastAspect = Double(screenAspect)
        lastColumnCount = columns
        // Shape style is sized as a fraction of the *grid*, so a shape asked to
        // be a quarter of it covers more than a quarter of what is on screen.
        // Placement has to allow for that or a large shape would be pushed off
        // the edge by a margin that thought it was smaller than it is.
        let heightScale = Double(rows) / Double(seen.rows)
        // Written out rather than `?? indexOfCharacter`: the fallback would
        // have to escape a non-escaping parameter to be stored in an optional.
        func clockIndex(_ character: Character) -> Int? {
            indexOfClockCharacter.map { $0(character) } ?? indexOfCharacter(character)
        }

        // The clock waits for the intro without exception. A time that fades
        // up through a wall of falling code is not a clock anyone reads, and
        // unlike a message it has no first-one-is-special case to make: it is
        // the same clock a minute later.
        if config.clock, !introHolds(at: time) {
            // A written clock keeps its own counsel about when it is up; the
            // fade schedule belongs to shape style, which is drawn rather than
            // written.
            let fade = clockIsWritten ? 1 : clockFade(at: time)
            if fade > 0 {
                // Drawn on its own and then stamped, so every cell the clock
                // claims is marked as the clock's before the phrases arrive.
                var clock = GridText.Grid(columns: columns, rows: rows)
                let placement = placementForClock(in: seen, heightScale: heightScale,
                                                  time: time)
                if config.clockStyle == "glyphs" {
                    // Written by the rain, not drawn over it — see
                    // `updateWrittenClock`. Nothing here fades: a cell is lit
                    // the moment a drop has passed it, as the rain's own
                    // glyphs are.
                    updateWrittenClock(in: seen, gridRows: rows,
                                       heightScale: heightScale, time: time)
                    drawWrittenClock(into: &clock, time: time, indexOfCharacter: clockIndex)
                } else {
                    GridText.shape(lines: clockLines(), in: &clock,
                                   fontNamed: config.resolvedClockFont,
                                   heightFraction: config.clockSize, placement: placement,
                                   screenAspect: screenAspect, fade: fade,
                                   gapFraction: config.clockDateGap,
                                   // A shape can be made of the rain's own code
                                   // too: the field is sampled for coverage
                                   // rather than a typeface being asked for
                                   // outlines. Falls back to the typeface if a
                                   // character is not one of the twelve.
                                   codeGlyphs: config.clockUsesCode
                                       ? CodeGlyphs.clock : nil)
                }
                for index in clock.cells.indices where clock.cells[index].emphasis > 0 {
                    clock.cells[index].fromClock = true
                }
                grid.merge(clock)
            }
        }

        let words = phrases
        guard !words.isEmpty else {
            drawFrameRate(into: &grid, in: seen, time: time, indexOfCharacter: clockIndex)
            return grid
        }
        updatePhrases(words: words, in: seen, gridRows: rows,
                      heightScale: heightScale, time: time)

        for phrase in active {
            if isRainWritten {
                let written = rainWritten(view(of: phrase), time: time)
                guard written.fades.contains(where: { $0 > 0 }) else { continue }
                // No `cursorAt`: the cursor drawn here used to be an invention
                // of this file's own. The bright head of the phrase is now the
                // rain's real drop, which is already on screen because it is
                // the thing doing the writing.
                GridText.letters(phrase.text, in: &grid, placement: phrase.placement,
                                 vertical: phrase.vertical, fades: written.fades,
                                 cursorAt: nil, corrupted: written.corrupted,
                                 indexOfCharacter: indexOfCharacter)
            } else {
                let fade = fadeCurve(age: time - phrase.dueAt, hold: config.messageHold,
                                     fade: fadeSeconds(style: config.messageStyle, shapeFade: config.messageFade))
                guard fade > 0 else { continue }
                draw(phrase.text, style: config.messageStyle, size: config.messageSize,
                     placement: phrase.placement, vertical: phrase.vertical,
                     fade: fade, into: &grid, screenAspect: screenAspect,
                     indexOfCharacter: indexOfCharacter)
            }
        }

        drawFrameRate(into: &grid, in: seen, time: time, indexOfCharacter: clockIndex)
        return grid
    }

    /// A short description of what the rain says at this moment.
    ///
    /// Rasterising costs a millisecond or so, which is nothing once and real
    /// money ten times a second for hours. A clock changes what it says once a
    /// second and is otherwise still, so comparing this first skips almost all
    /// of that work. Fades are rounded to a thirty-second, which is finer than
    /// anyone can see and coarse enough to settle.
    func signature(time: Double) -> String {
        var parts: [String] = []
        // The counter is in here or the grid would never be rebuilt to show a
        // new number — and it is asked through `rateText`, which is what holds
        // it to twice a second.
        if countsInGlyphSpace { parts.append("f:\(rateText(at: time))") }
        if config.clock {
            if clockIsWritten {
                // How much of it the rain has reached while it is arriving, and
                // how much light is left in it while it is leaving. Both have
                // to show here: the grid is only rebuilt when this changes, so
                // anything the clock is in the middle of doing has to be
                // visible in it or it would stop halfway.
                for (index, state) in writtenClocks.enumerated() {
                    let reached = state.writtenAt.filter { $0 != nil }.count
                    let written = rainWritten(view(ofClock: state), time: time)
                    let lit = (written.fades.reduce(0, +) * 8).rounded()
                    let rotted = written.corrupted.filter { $0 }.count
                    parts.append("c\(index):\(clockText()):\(reached):\(lit):\(rotted)")
                }
                // Asked of the same helper `updateWrittenClock` guards on, and
                // for the same reason the phrases' "due" is below: this is what
                // gets grid() called at all, so if the two conditions ever
                // disagree the clock that is due is never made. It used to be
                // written out here as `else if time >= clockDueAt`, which said
                // nothing at all while a clock was up — harmless when there
                // could only be one, and fatal now that a second may be due
                // while the first is still on screen.
                if clockIsDue(at: time) { parts.append("c:due") }
            } else {
                let fade = (clockFade(at: time) * 32).rounded()
                if fade > 0 { parts.append("c:\(clockText()):\(fade)") }
            }
        }
        for phrase in active {
            if isRainWritten {
                // How many characters the rain has reached is what changes, so
                // that is what the signature has to carry. It also has to keep
                // changing while the phrase is *waiting* to be written, or the
                // grid would stop being rebuilt and the cursor would never be
                // seen arriving.
                let reached = phrase.writtenAt.filter { $0 != nil }.count
                let written = rainWritten(view(of: phrase), time: time)
                let lit = (written.fades.reduce(0, +) * 8).rounded()
                let rotted = written.corrupted.filter { $0 }.count
                parts.append("w:\(phrase.text):\(phrase.dueAt):\(reached):\(lit):\(rotted)")
            } else {
                let fade = (fadeCurve(age: time - phrase.dueAt, hold: config.messageHold,
                                      fade: fadeSeconds(style: config.messageStyle, shapeFade: config.messageFade)) * 32).rounded()
                if fade > 0 { parts.append("w:\(phrase.text):\(phrase.dueAt):\(fade)") }
            }
        }
        // A phrase is due but has not started, because starting one — and
        // retiring the one before it — happens in grid(). Saying so here is
        // what gets grid() called at all: the renderer only rebuilds when this
        // changes, so anything the schedule needs to do has to show up in it or
        // it would never be done. The condition deliberately mirrors
        // `updatePhrases`, since that is the work it exists to trigger.
        //
        // This mirroring is load-bearing and has been got wrong once: when the
        // gap became a rate rather than a wait, `updatePhrases` stopped
        // requiring that nothing else was arriving and this did not — so once
        // one phrase was up the signature never said "due" again, the grid was
        // never rebuilt, and the schedule froze after a single phrase. If the
        // condition below and the guards in `updatePhrases` ever disagree, that
        // is the bug.
        if !phrases.isEmpty, time >= nextDueAt {
            parts.append("due")
        }
        return parts.joined(separator: "|")
    }

    /// Every character the clock might need to draw.
    ///
    /// Separate from the phrases' because the two can be set in different
    /// typefaces, and a face gets an atlas of its own.
    func clockCharacters() -> String {
        // The frame-rate counter is set in the clock's face and drawn from the
        // clock's atlas, so it needs the digits even with no clock on screen.
        guard config.clock || config.fpsCounter else { return "" }
        guard config.clock else { return "0123456789" }
        // Every digit, not just the ones the clock happens to show now.
        var characters = "0123456789:"
        if !clockIsCode { characters += "APM " }
        if config.clockDate { characters += "." }
        // A clock written downward asks for the vertical forms of its marks.
        // Offered to the atlas whatever the face is: a real typeface will have
        // the middle dot even if it has no turned colon, and `draw` falls back
        // for whichever it cannot supply.
        if config.clockOrientation == "vertical" {
            characters += String(characters.compactMap {
                let mark = GridTextDirector.verticalMark($0)
                return mark == $0 ? nil : mark
            })
        }
        return characters
    }

    /// Every character the phrases might need to draw.
    func messageCharacters() -> String {
        phrases.joined()
    }

    /// Both together, for when one atlas serves them.
    func requiredCharacters() -> String {
        clockCharacters() + messageCharacters()
    }

    // MARK: - Watching the rain's own cursors

    /// Where the rain's drops are this frame, one entry per cell, row 0 at the
    /// top. Handed in by the renderer, which reads it back from the GPU.
    ///
    /// The rain is not simulated here and deliberately not predicted either: a
    /// CPU port of the shader's `getRainBrightness` was tried and could not be
    /// made to agree, because `randomFloat` amplifies a last-bit difference in
    /// `sinf` into an unrelated number. See `RainRenderer.cursorFlags`.
    private var cursors: [Bool] = []
    private var cursorColumns = 0

    /// Take in this frame's cursors and light anything they have reached.
    ///
    /// Separate from `grid()` and called every frame, because a cursor is in a
    /// cell for about one frame — sampling this at the rasteriser's tenth of a
    /// second would miss most arrivals and the phrase would come out full of
    /// holes.
    func observe(cursors flags: [Bool], columns: Int, time: Double) {
        cursors = flags
        cursorColumns = columns
        // The bitmap knows both dimensions, and `observe` is where a column is
        // chosen — so take them from here rather than waiting for the next
        // `grid`, which is throttled and may be a tenth of a second behind.
        if columns > 0 {
            lastColumnCount = columns
            lastRowCount = max(1, flags.count / columns)
        }
        refreshCorridor(at: time)
        if wantsAnchor { collectCursorCells() } else { cursorCells.removeAll(keepingCapacity: true) }
        advanceWrittenClock(time: time)
        advanceClockWiping(time: time)
        guard isRainWritten else { return }
        // Copied out, changed, put back — rather than passing `&active[index]`
        // straight in. Deciding where a phrase may be written means reading the
        // cells the *other* phrases hold, and reading the array while an
        // element of it is being modified in place is an exclusivity violation.
        // It is also a real question: the answer depends on the others.
        //
        // Read from `active` and not from a copy taken before the loop: two
        // phrases waiting on the same frame can now be offered the same drop,
        // and the second must see where the first has just settled.
        for index in active.indices {
            var phrase = active[index]
            if phrase.isWriting {
                // The clock is in here as well: the column a vertical phrase
                // anchors to is chosen at this moment, and a column the clock
                // is lying across is not a column to write down.
                let taken = occupiedCells(of: active, excluding: index)
                    .union(writtenClockCells())
                advanceWriting(&phrase, avoiding: taken, time: time)
            } else {
                // The letters have landed; the gaps that separate them from
                // the code around them are settled afterwards.
                settleSpaces(&phrase, time: time)
                advanceWiping(&phrase, time: time)
            }
            active[index] = phrase
        }
    }

    /// True while a phrase is waiting for the rain or part-written by it.
    /// The renderer stops throttling the rasteriser while this holds.
    var isWritingNow: Bool {
        if writtenClocks.contains(where: { $0.isWriting }) { return true }
        guard isRainWritten else { return false }
        return active.contains { $0.isWriting }
    }

    /// How far past a cell the drop must be before the letter lands in it.
    ///
    /// One row is the least it can be: the letter appears in the cell the drop
    /// has just left, which is the moment the rain's own glyph there stops
    /// being random. Further back and the cell goes on cycling as ordinary
    /// code for a while after the drop has gone, and *then* turns into the
    /// letter — the drop reads as passing over rather than as carrying the
    /// message with it.
    private var writeBehind: Int {
        1 + max(0, min(8, Int(config.messageWriteDelay.rounded())))
    }

    private func isCursor(column: Int, row: Int) -> Bool {
        guard cursorColumns > 0 else { return false }
        let index = row * cursorColumns + column
        guard index >= 0, index < cursors.count else { return false }
        return cursors[index]
    }

    // MARK: - Choosing where a phrase lands
    //
    // The old way round was to fix a row when the phrase became due and then
    // wait for a drop to arrive at that exact row in a column that also passed
    // the distance test. That is rejection sampling with a wretched acceptance
    // rate, and it is why phrases in the corridor were so rare: almost every
    // frame, none of the handful of drops that existed was in the right row.
    //
    // So it is turned around. The drops that exist this frame *are* the
    // candidates; each is scored, and one is drawn in proportion to its score.
    // Which means a phrase can only ever land somewhere the rain actually is.

    /// The live cursor cells, as flat indices into `cursors`.
    ///
    /// Collected once a frame and shared by every phrase and the clock, since
    /// they would otherwise each walk the whole bitmap. Only collected at all
    /// when something is waiting to anchor.
    private var cursorCells: [Int32] = []

    private var wantsAnchor: Bool {
        if writtenClocks.contains(where: { $0.vertical && $0.anchoredAt == nil }) { return true }
        guard isRainWritten else { return false }
        return active.contains { $0.vertical && $0.anchoredAt == nil }
    }

    private func collectCursorCells() {
        cursorCells.removeAll(keepingCapacity: true)
        guard cursorColumns > 0 else { return }
        for index in cursors.indices where cursors[index] {
            cursorCells.append(Int32(index))
        }
    }

    /// Keeps one candidate out of a stream, in proportion to its weight.
    ///
    /// Weighted reservoir sampling, after Efraimidis and Spirakis: give each
    /// candidate a key drawn from its own distribution and keep the best one.
    /// One pass, one candidate held, nothing allocated — which matters because
    /// this runs over every drop on screen, for every phrase waiting, every
    /// frame.
    ///
    /// Their key is `u^(1/w)`, kept largest. This is the same thing written as
    /// a race between exponentials, kept smallest, which behaves better at the
    /// bottom: a weight of a millionth underflows `u^(1/w)` to exactly zero, and
    /// a candidate whose key is zero can never win even when it is the only one
    /// there is.
    struct WeightedPick {
        private var best = -1
        private var bestKey = Double.infinity

        mutating func offer(_ candidate: Int, weight: Double) {
            guard weight > 0, weight.isFinite else { return }
            let key = -Foundation.log(Double.random(in: 0..<1).nextUp) / weight
            if key < bestKey { bestKey = key; best = candidate }
        }
        var chosen: Int? { best >= 0 ? best : nil }
    }

    /// How good a place this column would be, from 0 to 1.
    ///
    /// Two shapes multiplied. The first is where the column sits in the band —
    /// soft, so the distance asked for is the distance usually got rather than
    /// merely a permitted one. A hard gate with a flat interior was the old
    /// behaviour, and at the default spread that let half the corridor through
    /// with nothing to choose between any of it.
    ///
    /// The second is how near the middle of the *screen* the column is. Its
    /// sharpness rises with depth, because a column near the lens that is off
    /// to one side is both enormous and halfway out of frame, while a distant
    /// one at the same screen position is small and unobtrusive.
    private func quality(column: Int, cells: Int, extraBias: Double,
                         at time: Double) -> Double {
        guard config.volumetric else { return 1 }
        let reach = min(depthGap(column, at: time, cells: cells)
                        / max(0.001, config.volumetricTextDepthSpread), 1)
        // Measured against how far off centre a column at *this* depth can
        // actually get, not against the screen's edge.
        //
        // `screenX` shrinks with distance — the whole corridor converges to a
        // point — so the outermost far column sits a few hundredths from the
        // middle. Divided by the 0.9 margin that is nearly zero, every distant
        // column scores about 1, and the centre bias does nothing at the far
        // end, which is where most of the columns are. Divided by the edge of
        // the spread at its own depth it is a fraction of the way out, and the
        // slider means the same thing everywhere.
        //
        // The margin stays as the ceiling: near the lens the outermost column
        // genuinely runs off the side of the screen, and past the edge of the
        // frame there is nothing left to be more off-centre than.
        let spread = 1 / max(0.0001, config.glyphHeightToWidth)
            / (lastAspect * distance(at: columnDepth(column, at: time)))
        let edge = min(spread, GridTextDirector.screenMargin)
        let across = min(abs(screenX(column, at: time)) / max(0.0001, edge), 1)
        let power = max(0, config.volumetricTextCentreBias + extraBias)
            * (0.5 + 1.5 * columnDepth(column, at: time))
        return (1 - reach * reach) * Foundation.pow(max(0, 1 - across * across), power)
    }

    /// Pick a drop for a phrase of `cells` cells to be written in the wake of.
    ///
    /// A cursor at row *r* offers a phrase whose top cell is at *r − 1*: a
    /// character lights in the cell the drop has just left, so the bright head
    /// stays the rain's own and the text follows behind it.
    ///
    /// Returns the column and the top row together, because in the corridor the
    /// row is no longer settled in advance — the drop brings it.
    /// How good a place has to be before a phrase will take it.
    ///
    /// Near the lens there are genuinely few places, and far away there are
    /// always plenty. A phrase that takes the best thing going on the frame it
    /// becomes due therefore takes a distant, off-centre column almost every
    /// time — not because the weights say so, but because on most frames that
    /// is the only thing there is. Measured: asking for 0.75 and landing at
    /// 0.65.
    ///
    /// So it holds out. For the first moments only a good place will do; the
    /// longer nothing turns up the less it insists, until by half the patience
    /// it will take whatever the band allows. Waiting a few frames costs
    /// nothing — nothing is drawn wrong meanwhile — and it is the difference
    /// between a setting that is obeyed and one that is merely consulted.
    private func goodEnough(_ waited: Double) -> Double {
        guard config.volumetric else { return 0 }
        return max(0, 0.8 * (1 - max(0, waited) / (0.5 * GridTextDirector.anchorPatience)))
    }

    private func anchor(cells: Int, fixedTopRow: Int?, fixedColumn: Int?,
                        preferredRow: Int?, extraBias: Double, waited: Double,
                        avoiding taken: Set<CellKey>,
                        at time: Double) -> (column: Int, topRow: Int)? {
        guard cells > 0, cursorColumns > 0, !cursorCells.isEmpty else { return nil }
        let columns = cursorColumns
        let visible = visibleColumns.clamped(to: 0..<columns)
        // The cursor that writes a character sits one row below it, and that row
        // only has to be simulated, not seen — so the limit is the grid's, not
        // the screen's.
        let lowestTop = max(0, lastRowCount - cells - 1)

        let keepInFrame = config.volumetric && config.volumetricTextOnScreen
        let bar = goodEnough(waited)
        var pick = WeightedPick()
        for packed in cursorCells {
            let index = Int(packed)
            let column = index % columns
            let topRow = index / columns - 1
            if let fixedColumn, column != fixedColumn { continue }
            if let fixedTopRow, topRow != fixedTopRow { continue }
            guard topRow >= 0, topRow <= lowestTop else { continue }
            guard fixedColumn != nil || visible.contains(column) else { continue }
            guard depthAllows(column: column, at: time, cells: cells) else { continue }
            if keepInFrame {
                guard phraseFits(column: column, topRow: topRow,
                                 cells: cells, at: time) else { continue }
            } else if fixedColumn == nil {
                guard columnIsOnScreen(column, at: time) else { continue }
            }
            if occupies(column: column, topRow: topRow, cells: cells, taken) { continue }

            // Never exactly zero: when everything is a poor choice something
            // still has to win, and a phrase that waits for ever is a phrase
            // nobody sees.
            var weight = quality(column: column, cells: cells,
                                 extraBias: extraBias, at: time) + 1e-6
            if keepInFrame, !glyphIsBigEnough(column, at: time) {
                // The smallest-glyph floor is about legibility, not about what
                // can be drawn, so it is a thousand to one against rather than
                // a refusal. Where there is anything above the floor it wins by
                // a mile; where there is nothing, a small phrase still beats no
                // phrase — and it gives way gradually rather than in a step.
                weight *= 0.001
            }
            if let preferredRow {
                // A leaning, not a rule: the row comes from the drop now, so a
                // clock asked to sit at the top tends that way rather than
                // insisting on it.
                let off = Double(abs(topRow - preferredRow))
                    / (0.2 * Double(max(1, lastRowCount)))
                weight /= 1 + off * off
            }
            pick.offer(index, weight: weight)
        }
        guard let index = pick.chosen else { return nil }
        let column = index % columns
        // Good enough, or wait for better.
        guard quality(column: column, cells: cells, extraBias: extraBias,
                      at: time) >= bar else { return nil }
        return (column: column, topRow: index / columns - 1)
    }

    private func occupies(column: Int, topRow: Int, cells: Int,
                          _ taken: Set<CellKey>) -> Bool {
        guard !taken.isEmpty else { return false }
        return (0..<cells).contains { taken.contains(CellKey(column: column,
                                                             row: topRow + $0)) }
    }

    /// The cell each character of a phrase occupies.
    ///
    /// Must match `GridText.letters` exactly — it is the same arithmetic, and
    /// if the two ever disagree the phrase would be written by cursors passing
    /// through cells the letters are not in.
    private func cells(for text: String, placement: GridText.Placement,
                       vertical: Bool) -> [(column: Int, row: Int)] {
        let count = text.count
        guard count > 0 else { return [] }
        let startColumn = placement.centreColumn - (vertical ? 0 : Double(count - 1) / 2)
        let startRow = placement.centreRow - (vertical ? Double(count - 1) / 2 : 0)
        return (0..<count).map { offset in
            (Int((startColumn + (vertical ? 0 : Double(offset))).rounded()),
             Int((startRow + (vertical ? Double(offset) : 0)).rounded()))
        }
    }

    /// Give a written phrase the gaps that separate it from the code around it.
    ///
    /// A phrase finishes as soon as its **letters** have landed: a space draws
    /// nothing, so there is nothing for a drop to reveal and waiting for one
    /// would leave the phrase apparently finished with its timer refusing to
    /// start. But writing stops at finishing, so a space that had not been
    /// reached by then — the trailing one, always, since the drop is still on
    /// it when the last letter lands — stayed unwritten for ever, and an
    /// unwritten cell shows nothing. The message ended with code falling right
    /// up against its last letter.
    ///
    /// So the spaces are settled afterwards, and only where no drop is
    /// standing. That is the whole of the care needed here: blanking a cell a
    /// drop is currently in is what punches a hole in the rain, and waiting a
    /// frame for it to move on costs nothing.
    private func settleSpaces(_ phrase: inout ActivePhrase, time: Double) {
        guard phrase.finishedAt != nil else { return }
        guard phrase.writtenAt.contains(where: { $0 == nil }) else { return }
        let positions = cells(for: phrase.text, placement: phrase.placement,
                              vertical: phrase.vertical)
        for (offset, cell) in positions.enumerated() where offset < phrase.writtenAt.count {
            guard phrase.writtenAt[offset] == nil, phrase.isSpace(offset) else { continue }
            guard !isCursor(column: cell.column, row: cell.row) else { continue }
            phrase.writtenAt[offset] = time
        }
    }

    /// Light any character the rain has just reached.
    ///
    /// The two directions are genuinely different problems, so they are two
    /// methods rather than one with branches in it.
    private func advanceWriting(_ phrase: inout ActivePhrase, avoiding taken: Set<CellKey>,
                                time: Double) {
        if phrase.vertical {
            advanceVertical(&phrase, avoiding: taken, time: time)
        } else {
            advanceHorizontal(&phrase, time: time)
        }
        // Spaces are not waited for. A space draws nothing, so there is
        // nothing for a drop to reveal — a message would otherwise sit
        // apparently finished while its display timer refused to start,
        // waiting on a cell that was already as blank as it was ever going to
        // be. Only the characters that have something to show are counted.
        let landed = phrase.writtenAt.enumerated().allSatisfy { offset, at in
            at != nil || phrase.isSpace(offset)
        }
        if landed, phrase.finishedAt == nil {
            finish(&phrase, time: time)
        } else if phrase.finishedAt == nil,
                  time > phrase.dueAt + GridTextDirector.exitPatience {
            // Out of patience, and leaving properly rather than blinking out.
            //
            // A horizontal phrase needs a drop one row under every cell it
            // covers, and a column whose drops keep missing that row can hold
            // the whole phrase open indefinitely. So what has arrived is taken
            // to be the phrase: it holds, corrupts and fades like any other,
            // and the characters that never came never appear — see
            // `rainWritten`, which keeps them dark.
            //
            // The same patience a part-written clock gets, since this is the
            // same situation and the clock's handling of it is the one that
            // was never wrong.
            finish(&phrase, time: time)
        }
    }

    /// A vertical phrase is written by **one** drop, from its first character.
    ///
    /// This is the whole point of the anchor. Without it any drop crossing the
    /// middle of the phrase lit the characters it happened to pass, so a phrase
    /// could appear with its beginning missing and stay that way until some
    /// later drop filled the gap in. Now nothing is drawn until a drop reaches
    /// the top cell, and after that each character can only light once the one
    /// above it has — which is exactly the same thing as saying that one drop,
    /// falling, writes the phrase in order.
    private func advanceVertical(_ phrase: inout ActivePhrase, avoiding taken: Set<CellKey>,
                                 time: Double) {
        let count = phrase.writtenAt.count

        guard phrase.anchoredAt != nil else {
            // Where a phrase may be written comes down to one question asked of
            // every drop on screen — see `anchor`. The row is fixed here only
            // when it was settled in advance; in the corridor the drop brings
            // it, which is what stops a phrase waiting for one particular row
            // to be visited.
            let landing = anchor(cells: count,
                                 fixedTopRow: phrase.rowIsFixed ? phrase.topRow : nil,
                                 fixedColumn: phrase.columnIsFixed
                                     ? Int(phrase.placement.centreColumn.rounded()) : nil,
                                 preferredRow: nil,
                                 extraBias: phrase.wantsCentre
                                     ? GridTextDirector.centreBonus : 0,
                                 waited: time - phrase.dueAt,
                                 avoiding: taken, at: time)
            guard let landing else { return }
            let column = landing.column
            phrase.topRow = landing.topRow
            phrase.placement.centreColumn = Double(column)
            phrase.placement.centreRow = Double(landing.topRow) + Double(count - 1) / 2
            phrase.anchoredAt = time
            // The anchor binds the phrase to this drop; it does not write the
            // first letter unless the letter is meant to land the moment the
            // drop moves on. With a delay, the drop is still *on* the top cell
            // here, so the first character waits for it to be past exactly as
            // every other character does — otherwise the phrase would begin
            // with one letter written promptly and the rest hanging back.
            if writeBehind == 1 { phrase.writtenAt[0] = time }
            landingsForTesting.append(Landing(column: column, topRow: landing.topRow,
                                              cells: count, at: time))
            // Vertical text is written by one drop at the rain's own pace, so
            // the whole phrase is up moments after it starts. The display timer
            // can start here, as asked.
            startDisplayTimer(&phrase, at: time)
            return
        }

        guard let next = phrase.writtenAt.firstIndex(where: { $0 == nil }) else { return }
        let column = Int(phrase.placement.centreColumn.rounded())
        // Look a little way ahead as well as at the next cell. A drop that
        // covered two cells between frames would otherwise leave the one it
        // skipped unwritten, and the phrase would stop there for good.
        var reached: Int?
        for step in 0..<GridTextDirector.cursorReach {
            let offset = next + step
            guard offset < count else { break }
            if isCursor(column: column, row: phrase.topRow + offset + writeBehind) {
                reached = offset
            }
        }
        guard let reached else { return }
        for offset in next...reached { phrase.writtenAt[offset] = time }
    }

    /// A horizontal phrase is written by as many drops as it has characters.
    ///
    /// Each character simply waits for a cursor in its own column, so the line
    /// fills in raggedly as the rain gets round to it. That is what a line of
    /// text picked out of falling rain actually looks like, and unlike the
    /// vertical case there is no beginning to be missing — every character is
    /// as much the start of its own column as any other.
    private func advanceHorizontal(_ phrase: inout ActivePhrase, time: Double) {
        let positions = cells(for: phrase.text, placement: phrase.placement, vertical: false)
        for (offset, cell) in positions.enumerated() where offset < phrase.writtenAt.count {
            guard phrase.writtenAt[offset] == nil else { continue }
            if isCursor(column: cell.column, row: cell.row + writeBehind) {
                phrase.writtenAt[offset] = time
                // Anchored the moment any of it lands.
                //
                // This was never set here, and `hasLeft` opens with "not
                // anchored and out of patience: it never arrived, let it go" —
                // so every horizontal phrase was deleted outright twenty
                // seconds after becoming due, whatever state it was in. Which
                // it usually was in the middle of: seventeen characters need a
                // drop one row under each of their cells, and that took better
                // than sixteen seconds under measured rain. The guard is for a
                // phrase that never found anywhere to land, and a phrase with a
                // letter on screen has plainly landed.
                if phrase.anchoredAt == nil { phrase.anchoredAt = time }
            }
        }
    }

    /// Start the display timer, and with it the gap before the next phrase.
    ///
    /// The gap is measured from the end of the display rather than from the
    /// phrase leaving, so a phrase that is still corrupting and fading does not
    /// hold up the next one.
    private func startDisplayTimer(_ phrase: inout ActivePhrase, at time: Double) {
        phrase.displayEndsAt = time + max(0, config.messageHold)
    }

    /// The last character has landed.
    private func finish(_ phrase: inout ActivePhrase, time: Double) {
        phrase.finishedAt = time
        // A horizontal phrase arrives a column at a time and can take a long
        // while to complete, so its display timer only starts once all of it is
        // up — otherwise a long line would spend its stay half-written. A
        // vertical one started its timer when the writing started.
        if phrase.displayEndsAt == nil { startDisplayTimer(&phrase, at: time) }

        // Each character gets its own moment to go back to code, drawn now so
        // it does not change from frame to frame. Random rather than ordered:
        // the rain corrupts what it has already written in no pattern, and a
        // phrase that decayed left-to-right would read as a second effect
        // rather than as the code reclaiming it.
        let start = max(phrase.displayEndsAt ?? time, time)
        let spread = max(0, config.messageCorrupt)
        phrase.corruptAt = phrase.writtenAt.map { _ in
            start + (spread > 0 ? Double.random(in: 0...spread) : 0)
        }
        phrase.wiped = [Bool](repeating: false, count: phrase.writtenAt.count)
    }

    // MARK: - How a phrase is lit

    /// How lit each character is, and whether it is still a character at all.
    ///
    /// Three stages. **Written** — a character lights from the moment the drop
    /// passed it. **Corrupting** — after the display timer, each character
    /// reaches its own moment and stops being a character: `corrupted` goes
    /// true, the cell drops back to drawing the rain's own glyph and cycling
    /// with everything else, while keeping the phrase's brightness. **Gone** —
    /// by fading, or by a drop wiping it, or whichever comes first.
    ///
    /// The last stage differs by direction, and deliberately so. A vertical
    /// phrase is one drop's work and leaves as one block, from the top down,
    /// once every character has corrupted. A horizontal one was never a block:
    /// its characters arrived separately, so they leave separately too — each
    /// one fading from the moment it corrupts, or being wiped by the next drop
    /// down its own column.
    func rainWritten(_ phrase: ActiveWordView, time: Double)
        -> (fades: [Double], corrupted: [Bool]) {

        let count = phrase.writtenAt.count
        guard count > 0 else { return ([], []) }

        guard phrase.finishedAt != nil else {
            // Nothing ramps up. A character is simply lit the moment the drop
            // leaves its cell, which is what the rain's own glyphs do behind
            // the cursor — a phrase that eased itself in would read as an
            // overlay rather than as the code.
            let fades = phrase.writtenAt.map { $0 == nil ? 0.0 : 1.0 }
            return (fades, [Bool](repeating: false, count: count))
        }

        let corrupted = (0..<count).map { index -> Bool in
            index < phrase.corruptAt.count && time >= phrase.corruptAt[index]
        }
        // Out at the rain's own pace, not at a pace of its own.
        let fadeTime = config.rainTrailSeconds
        let mode = config.messageExit

        // One rule for both directions now.
        //
        // A horizontal phrase used to start each character fading at the very
        // moment that character corrupted, so no character ever stood as code:
        // corruption and departure were the same event, spread over the corrupt
        // window, and the whole line read as a quick fade rather than as the
        // rain reclaiming it. A vertical one has always waited for all of
        // itself to turn back into code and then emptied, which is the shape
        // that reads — and there was never a reason for the two to differ.
        //
        // What survives of the old difference is the thing that was actually
        // directional: a horizontal phrase is written by a drop per column and
        // wiped a character at a time, and the stagger below runs along the
        // line rather than down it.

        // Still holding, or still corrupting: full brightness throughout —
        // except whatever never arrived, which stays where it is.
        guard corrupted.allSatisfy({ $0 }) else {
            // Nothing shows before the drop has written it — a space least of
            // all. A space *is* a hole in the rain, so showing one early puts
            // a gap in the falling code beside a drop that has not passed yet,
            // which reads as the rain breaking rather than as a phrase being
            // written. It was worst at the end of a phrase, where a trailing
            // space blanked its cell while the drop was still standing on it.
            let held = (0..<count).map { index -> Double in
                phrase.writtenAt[index] == nil ? 0 : 1
            }
            return (held, corrupted)
        }

        // Everything is code again, so the block may leave.
        let since = time - (phrase.corruptAt.max() ?? time)

        let fades = (0..<count).map { index -> Double in
            // Never written: a phrase that gave up waiting for the rest of
            // itself does not get to conjure the missing letters at the moment
            // it decides to leave — nor the missing spaces, which would show
            // as gaps punched in rain no drop ever went through.
            if phrase.writtenAt[index] == nil { return 0 }
            // Wiped by a drop, if that is allowed to end it.
            if mode != "fade", index < phrase.wiped.count, phrase.wiped[index] { return 0 }
            guard mode != "wiped" else { return 1 }

            // From the head: each character starts fading a little after the
            // one before it, so the phrase empties from its beginning rather
            // than all at once — downward for a vertical phrase and along the
            // line for a horizontal one. The stagger shares the fade time
            // rather than adding to it, or a long phrase would take far longer
            // than the slider says.
            let stagger = fadeTime * 0.5 * Double(index) / Double(max(1, count - 1))
            return max(0, min(1, 1 - (since - stagger) / fadeTime))
        }
        return (fades, corrupted)
    }

    /// A drop falling through a corrupted character takes it away.
    ///
    /// Only once it has corrupted — a drop passing through a phrase that is
    /// still being read should not delete it. A vertical phrase waits for all
    /// of itself to corrupt, because it leaves as a block; a horizontal one
    /// goes character by character.
    private func advanceWiping(_ phrase: inout ActivePhrase, time: Double) {
        guard config.messageExit != "fade", phrase.finishedAt != nil,
              !phrase.corruptAt.isEmpty else { return }
        // The whole phrase turns back into code before any of it can be taken
        // away — both directions, the way `advanceClockWiping` has always done
        // it for the clock.
        //
        // This used to be vertical-only, and it is the other half of the same
        // bug the fade had. A horizontal phrase could lose a character to a
        // drop the instant that character corrupted, so with real rain — a
        // drop in every column, arriving constantly — the line was picked
        // apart *during* the corrupt window instead of after it. Measured
        // against a clock under the same rain: two seconds from the first dim
        // to gone, against the clock's five.
        if !phrase.corruptAt.allSatisfy({ time >= $0 }) { return }
        let positions = cells(for: phrase.text, placement: phrase.placement,
                              vertical: phrase.vertical)
        for (offset, cell) in positions.enumerated() where offset < phrase.wiped.count {
            guard !phrase.wiped[offset], time >= phrase.corruptAt[offset] else { continue }
            if isCursor(column: cell.column, row: cell.row) { phrase.wiped[offset] = true }
        }
    }

    private func view(of phrase: ActivePhrase) -> ActiveWordView {
        ActiveWordView(vertical: phrase.vertical, writtenAt: phrase.writtenAt,
                       finishedAt: phrase.finishedAt, corruptAt: phrase.corruptAt,
                       wiped: phrase.wiped,
                       spaces: (0..<phrase.writtenAt.count).map { phrase.isSpace($0) })
    }

    /// The parts of an active phrase the fade calculation needs. Named so the
    /// method above can be exercised by tests without a live director.
    struct ActiveWordView {
        var vertical: Bool = true
        var writtenAt: [Double?]
        var finishedAt: Double?
        var corruptAt: [Double] = []
        var wiped: [Bool] = []
        /// Which offsets are spaces. They have no `writtenAt` and never will —
        /// there is nothing in a space for a drop to reveal — so they have to
        /// be told apart from characters that simply never arrived.
        var spaces: [Bool] = []
    }

    /// How long a phrase stays once it has been written: the display timer,
    /// then the corruption, then the fade.
    func messageLifetime() -> Double {
        config.messageHold + max(0, config.messageCorrupt) + config.rainTrailSeconds
    }

    /// How long text takes to fade, in seconds.
    ///
    /// In glyph space there is no setting. Text written at the rain's own scale
    /// lives and dies at the rain's own rate; anything else reads as something
    /// laid over the top. Shape style is not written by the rain and keeps its
    /// slider.
    private func fadeSeconds(style: String, shapeFade: Double) -> Double {
        style == "glyphs" ? config.rainTrailSeconds : max(0.01, shapeFade)
    }

    // MARK: - Scheduling

    /// 0 while hidden, 1 while fully shown, ramping at each end.
    private func fadeCurve(age: Double, hold: Double, fade: Double) -> Double {
        guard age >= 0 else { return 0 }
        let fadeTime = max(0.01, fade)
        let total = hold + fadeTime * 2
        guard age < total else { return 0 }
        if age < fadeTime { return age / fadeTime }
        if age > total - fadeTime { return (total - age) / fadeTime }
        return 1
    }

    private func clockFade(at time: Double) -> Double {
        // Always on is the useful default for a clock: something you glance at
        // has to be there when you glance.
        guard config.clockEvery > 0 else { return 1 }
        let cycle = max(1, config.clockEvery)
        let phase = time.truncatingRemainder(dividingBy: cycle)
        return fadeCurve(age: phase, hold: config.clockHold,
                         fade: fadeSeconds(style: config.clockStyle, shapeFade: config.clockFade))
    }

    /// `fresh` rolls a new spot rather than reusing this appearance's. The
    /// drawn clock asks for its placement every frame and must get the same
    /// answer each time; a written one asks once, when it is made, and each new
    /// clock wants a spot of its own.
    private func placementForClock(in seen: GridText.Visible, heightScale: Double,
                                   time: Double, fresh: Bool = false,
                                   extent: (down: Int, across: Int)? = nil) -> GridText.Placement {
        let columns = seen.columns
        let rows = seen.rows
        func at(_ across: Double, _ down: Double) -> GridText.Placement {
            GridText.Placement(centreColumn: Double(seen.firstColumn) + Double(columns) * across,
                               centreRow: Double(seen.firstRow) + Double(rows) * down)
        }
        switch config.clockPosition {
        case "top":
            return at(0.5, 0.22)
        case "bottom":
            return at(0.5, 0.78)
        case "random":
            if fresh {
                // `clockSize` is the drawn clock's height as a share of the
                // screen, and it is no measure at all of a written one — which
                // is as tall as its own cells and exactly one column wide. Used
                // as a margin it is usually past a half, and a margin past a
                // half has only one place to put anything: dead centre. Every
                // clock in a screenful of them therefore landed on the same
                // row, in a neat line nobody asked for.
                let marginX = extent.map { Double($0.across) / 2 / Double(max(1, seen.columns)) }
                    ?? config.clockSize * heightScale
                let marginY = extent.map { Double($0.down) / 2 / Double(max(1, seen.rows)) }
                    ?? config.clockSize * heightScale
                return randomPlacement(in: seen, marginX: marginX, marginY: marginY)
            }
            // Re-rolled once per appearance rather than per frame, or the
            // clock would scatter itself across the screen.
            let cycle = max(1, config.clockEvery > 0 ? config.clockEvery : 3600)
            let appearance = (time / cycle).rounded(.down)
            if clockPlacement == nil || clockShownAt != appearance {
                clockShownAt = appearance
                clockPlacement = randomPlacement(in: seen,
                                                 margin: config.clockSize * heightScale)
            }
            return clockPlacement ?? at(0.5, 0.5)
        default:
            return at(0.5, 0.5)
        }
    }

    /// Retire what has gone, and start the next phrase if it is due.
    private func updatePhrases(words: [String], in seen: GridText.Visible, gridRows: Int,
                               heightScale: Double, time: Double) {
        active.removeAll { hasLeft($0, time: time) }
        // The gap timer means what it says: one phrase becomes due every so
        // many seconds, and it goes up as soon as there is somewhere to put it.
        //
        // It used to mean something narrower — one phrase in flight at a time,
        // with the timer not even starting until the one before had been read —
        // so the interval was a floor rather than a rate, and how often anything
        // appeared depended on how long phrases took to write and how long they
        // stayed. Several at once is now the user's to choose: set a short gap
        // and a long stay and the screen fills up.
        //
        // Nothing lands on anything else: `start` refuses a placement that
        // collides with a phrase already there, or with a written clock unless
        // both have been centred on the same spot.
        guard time >= nextDueAt else { return }
        // Nothing until the opening sweep has gone by — with one exception,
        // and it is a good one: the very first message may be written by one
        // of the intro's own leading drops, which is the drop that arrives
        // ahead of everything else and has the screen to itself.
        if introHolds(at: time) {
            guard config.introWritesMessage, !firstPhraseStarted else { return }
        }
        // A phrase becomes due on the schedule's own clock, not on the clock of
        // whichever frame happened to notice. Otherwise its fade-in would start
        // at the frame after the due moment, and the same question asked twice
        // would give different answers. If the schedule has fallen a long way
        // behind — nothing asked for a while — start from now rather than
        // playing catch-up through a phrase that is already over.
        let stale = config.messageHold + fadeSeconds(style: config.messageStyle, shapeFade: config.messageFade) * 2
        let due = (time - nextDueAt) < stale ? nextDueAt : time
        // If nowhere is free the message stays due and tries again next frame,
        // rather than being dropped or laid over the one already there.
        if !start(peekNextText(from: words), in: seen, gridRows: gridRows,
                  heightScale: heightScale, due: due) { return }
        advancePhraseIndex(in: words)
    }

    /// How long a phrase may wait for a drop before giving up on this turn.
    ///
    /// Without this one phrase that never finds a column stops every phrase
    /// after it, for ever. The schedule only starts the next when nothing is
    /// still arriving, and "still arriving" means a phrase whose display timer
    /// has not started — which is a phrase that has not anchored. One that can
    /// never anchor therefore holds the queue open permanently.
    ///
    /// It could always never anchor: a fixed column whose drops never come, or,
    /// in the corridor, a distance band that nothing currently satisfies. So a
    /// phrase that has waited this long stands down and the schedule moves on
    /// to the next, which will pick its own column and may do better.
    static let anchorPatience: Double = 20

    /// Has this phrase finished leaving?
    private func hasLeft(_ phrase: ActivePhrase, time: Double) -> Bool {
        // Never anchored, and out of patience: it is not leaving, it never
        // arrived. Letting it go is what keeps the queue moving.
        if phrase.anchoredAt == nil,
           time > phrase.dueAt + GridTextDirector.anchorPatience {
            return true
        }
        guard isRainWritten else {
            return time >= phrase.dueAt + config.messageHold
                + fadeSeconds(style: config.messageStyle, shapeFade: config.messageFade) * 2
        }
        guard phrase.finishedAt != nil else { return false }
        if rainWritten(view(of: phrase), time: time).fades.allSatisfy({ $0 <= 0 }) { return true }
        return time > (phrase.corruptAt.max() ?? time) + GridTextDirector.exitPatience
    }

    /// The next phrase from the list.
    ///
    /// In turn by default — a list is written in an order and reading it in
    /// that order is usually what was meant — with random as an option.
    private func peekNextText(from words: [String]) -> String {
        guard !words.isEmpty else { return "" }
        if config.messageOrder == "random" { return words.randomElement() ?? words[0] }
        return words[nextPhraseIndex % words.count]
    }

    /// Only once the message has actually been placed. Looking and taking are
    /// separate so that a frame with nowhere free does not skip a line of the
    /// list on its way past.
    private func advancePhraseIndex(in words: [String]) {
        guard !words.isEmpty else { return }
        nextPhraseIndex = (nextPhraseIndex + 1) % words.count
    }

    /// A cell some message already has a claim on.
    private struct CellKey: Hashable {
        let column: Int
        let row: Int
    }

    /// Every cell the messages currently on screen occupy.
    ///
    /// A message that has had its stay is still there — corrupting, fading, or
    /// waiting for a drop to wipe it — while the next one is already looking
    /// for somewhere to go. Two of them in the same cells is not two messages,
    /// it is a mess, so the new one is placed clear of the old.
    private func occupiedCells() -> Set<CellKey> {
        occupiedCells(of: active, excluding: nil)
    }

    /// Every cell a written clock is holding.
    ///
    /// The phrases avoid these too now. They did not, and the reasoning was
    /// that a centred clock is up permanently by default, so avoiding it would
    /// leave a centred message with nowhere to go at all rather than merely
    /// overlapping one. That is true, and it is handled where it arises — see
    /// `start`, which drops the clock from the reckoning only when the
    /// placement is the one spot it has to be. Everywhere else the phrase has
    /// somewhere else to go, and a word written across the time is the one
    /// thing on screen nobody can read. It shows up most with a horizontal
    /// clock and few columns, where the clock spans most of the width and a
    /// falling message crosses it almost every time.
    private func writtenClockCells(skipping skip: Int? = nil) -> Set<CellKey> {
        var taken: Set<CellKey> = []
        for (index, clock) in writtenClocks.enumerated() where index != skip {
            // One that has neither column nor row yet holds nothing, the same
            // as an unanchored phrase.
            guard clock.anchoredAt != nil
                || (clock.columnIsFixed && clock.rowIsFixed) else { continue }
            for cell in clockLayout(at: clock.placement, vertical: clock.vertical) {
                taken.insert(CellKey(column: cell.column, row: cell.row))
            }
        }
        return taken
    }

    /// What a clock must keep off: the phrases, and every other clock.
    private func occupiedCells(forClockAt skip: Int?) -> Set<CellKey> {
        occupiedCells().union(writtenClockCells(skipping: skip))
    }

    private func occupiedCells(of phrases: [ActivePhrase],
                               excluding index: Int?) -> Set<CellKey> {
        var taken: Set<CellKey> = []
        for (position, phrase) in phrases.enumerated() where position != index {
            // A phrase still waiting for its rain holds its place too:
            // otherwise the one after it could be given the same cells before
            // either had been written. Unless it has no place to hold — in the
            // corridor a phrase has neither column nor row until a drop gives
            // it both, and reserving the cells it happens to have been
            // initialised with would block a corner of the grid for nothing.
            guard phrase.anchoredAt != nil
                || (phrase.columnIsFixed && phrase.rowIsFixed) else { continue }
            for cell in cells(for: phrase.text, placement: phrase.placement,
                              vertical: phrase.vertical) {
                taken.insert(CellKey(column: cell.column, row: cell.row))
            }
        }
        return taken
    }

    private func collides(_ text: String, placement: GridText.Placement, vertical: Bool,
                          with taken: Set<CellKey>) -> Bool {
        guard !taken.isEmpty else { return false }
        return cells(for: text, placement: placement, vertical: vertical)
            .contains { taken.contains(CellKey(column: $0.column, row: $0.row)) }
    }

    /// How many placements to draw before giving up for this frame.
    ///
    /// Giving up is not failing: the message stays due and tries again on the
    /// next frame. That is what makes the centred placement work, where there
    /// is only ever one spot — the new message simply waits for the old one to
    /// finish leaving.
    private static let placementAttempts = 12

    @discardableResult
    private func start(_ text: String, in seen: GridText.Visible, gridRows: Int,
                       heightScale: Double, due: Double) -> Bool {
        let count = text.count
        guard count > 0 else { return false }
        var vertical = config.messageOrientation == "vertical"
        var centred = config.messagePlacement == "centre" || config.messagePlacement == "center"

        // The one message the intro writes goes down the intro's own first
        // column, whatever the settings say about orientation and placement.
        //
        // Both overrides are the same point. A horizontal phrase is written
        // across by a drop in every column it covers, and during the intro
        // those columns do not exist yet — it would sit unwritten until it gave
        // up. And a placement is a choice about where a message goes; this one
        // has no choice to make, because the whole idea is the drop.
        // `isRainWritten` is part of it: a shape is drawn, not written, so it
        // has no drop to be locked to and no column to be locked in. Shape
        // style still gets the exemption — the first message appears during the
        // sweep — it simply appears the way a shape does.
        let locked = introHolds(at: due) && config.introWritesMessage
            && !firstPhraseStarted && introFirstColumn != nil && isRainWritten
        if locked {
            vertical = true
            centred = false
        }

        let phraseCells = occupiedCells()
        // Two goes at it. The first keeps off the clock as well; the second,
        // only reached when the first found nowhere, keeps off the other
        // phrases alone.
        //
        // The second exists for one case: a centred message and a clock the
        // message is centred on. There is one placement, the clock is on it,
        // and insisting would mean the message never appears at all — which is
        // worse than the overlap, and is a thing the user asked for twice by
        // centring both. Anywhere the placement is chosen rather than fixed,
        // the first pass has a whole screen to find room in and the second is
        // never needed.
        let passes: [Set<CellKey>] = centred
            ? [phraseCells.union(writtenClockCells()), phraseCells]
            : [phraseCells.union(writtenClockCells())]

        var placement = GridText.Placement(centreColumn: 0, centreRow: 0)
        var clear = false
        for taken in passes {
            for attempt in 0..<GridTextDirector.placementAttempts {
                placement = placementForWord(text, in: seen, heightScale: heightScale)
                if vertical, !centred {
                    // The column is not chosen yet, so only the rows can be judged
                    // here; the anchor picks a column whose cells are free.
                    clear = true
                } else {
                    clear = !collides(text, placement: placement, vertical: vertical, with: taken)
                }
                if clear || attempt == GridTextDirector.placementAttempts - 1 { break }
            }
            if clear { break }
        }
        guard clear else { return false }
        firstPhraseStarted = true
        phrasesStartedForTesting += 1
        // The next one is due a fixed interval after this one was, whatever
        // becomes of this one — which is what makes the interval a rate.
        nextDueAt = due + max(0, config.messageEvery)

        // In the corridor neither the column nor the row is settled here: both
        // come from whichever drop the anchor picks. Choosing a row in advance
        // and then waiting for a drop to visit it is what made phrases so rare
        // — on most frames not one of the drops on screen was in that row.
        let rowIsFixed = !vertical || !config.volumetric

        if vertical, rowIsFixed, !centred {
            // The height is chosen now and the column later, so pick a top row
            // that leaves room for the whole phrase below it.
            let lowest = max(0, seen.rows - count - 1)
            let top = seen.firstRow + (lowest > 0 ? Int.random(in: 0...lowest) : 0)
            placement.centreRow = Double(top) + Double(count - 1) / 2
        }

        if locked, let column = introFirstColumn {
            // `lastColumnCount`, not `cursorColumns`: the grid's width is known
            // from the frame being built, while the cursor count is only known
            // once the renderer has read a frame back.
            let widest = max(1, lastColumnCount)
            placement.centreColumn = Double(max(0, min(widest - 1, column)))
        }

        var topRow = Int((placement.centreRow
                          - (vertical ? Double(count - 1) / 2 : 0)).rounded())
        if isRainWritten, rowIsFixed {
            // Two different limits, and they are not the same row.
            //
            // Every cell of the phrase has to be somewhere the screen shows, or
            // it is written where nobody can see it. But the cursor that writes
            // a character is one row *below* that character's cell, and that
            // row only has to exist — it is simulated whether or not it is on
            // screen. A phrase on the grid's very last row could never be
            // finished; a phrase on the last *visible* row is fine.
            let span = vertical ? count : 1
            let lowestOnScreen = seen.lastRow - span + 1
            let lowestSimulated = gridRows - span - 1
            topRow = min(max(seen.firstRow, topRow), max(0, min(lowestOnScreen, lowestSimulated)))
            placement.centreRow = Double(topRow) + (vertical ? Double(count - 1) / 2 : 0)
        }
        var phrase = ActivePhrase(text: text, placement: placement, vertical: vertical,
                                  topRow: topRow,
                                  // Centre is a pull in the corridor, not a
                                  // column — see `centreBonus`.
                                  columnIsFixed: locked
                                      || (centred && !config.volumetric) || !vertical,
                                  rowIsFixed: rowIsFixed,
                                  wantsCentre: centred && vertical && config.volumetric,
                                  dueAt: due, anchoredAt: nil,
                                  writtenAt: [Double?](repeating: nil, count: count),
                                  finishedAt: nil, displayEndsAt: nil,
                                  characters: Array(text))
        if !isRainWritten {
            // Nothing is waiting for the rain, so the display timer starts with
            // the fade-in, exactly as it did before any of this existed.
            phrase.anchoredAt = due
            startDisplayTimer(&phrase, at: due + fadeSeconds(style: config.messageStyle, shapeFade: config.messageFade))
        }
        active.append(phrase)
        return true
    }

    private func placementForWord(_ text: String, in seen: GridText.Visible,
                                  heightScale: Double) -> GridText.Placement {
        let columns = seen.columns
        let rows = seen.rows
        switch config.messagePlacement {
        case "centre", "center":
            return GridText.Placement(
                centreColumn: Double(seen.firstColumn) + Double(columns) / 2,
                centreRow: Double(seen.firstRow) + Double(rows) / 2)
        default:
            // Half the word's extent, as a share of the grid, so the centre
            // can be placed anywhere that keeps all of it on screen.
            let vertical = config.messageOrientation == "vertical"
            let cells = Double(text.count)
            let horizontalMargin: Double
            let verticalMargin: Double
            if config.messageStyle == "glyphs" {
                horizontalMargin = (vertical ? 1 : cells / 2) / Double(columns)
                verticalMargin = (vertical ? cells / 2 : 1) / Double(rows)
            } else {
                // Shape style is drawn to fit the width, so its own size is
                // the only thing that can push it off the top or bottom.
                horizontalMargin = 0.5
                verticalMargin = config.messageSize * heightScale / 2
            }
            return randomPlacement(in: seen,
                                   marginX: horizontalMargin, marginY: verticalMargin)
        }
    }

    private func randomPlacement(in seen: GridText.Visible,
                                 margin: Double) -> GridText.Placement {
        randomPlacement(in: seen, marginX: margin, marginY: margin)
    }

    /// A centre far enough from the edges that the whole thing fits.
    ///
    /// The margins are half the text's extent, so the centre has to land
    /// between them. An earlier version drew from the wrong range entirely and
    /// pushed long phrases off the top of the screen, where the cells simply
    /// did not exist — which looked like a word failing to appear.
    private func randomPlacement(in seen: GridText.Visible,
                                 marginX: Double, marginY: Double) -> GridText.Placement {
        func centre(_ margin: Double) -> Double {
            let low = min(margin, 0.5)
            let high = max(1 - margin, 0.5)
            // Text taller or wider than the screen has nowhere to go but the
            // middle, where at least it loses the same amount at both ends.
            return low < high ? Double.random(in: low...high) : 0.5
        }
        return GridText.Placement(
            centreColumn: Double(seen.firstColumn) + centre(marginX) * Double(seen.columns),
            centreRow: Double(seen.firstRow) + centre(marginY) * Double(seen.rows))
    }

    // MARK: - Drawing

    private func draw(_ text: String, style: String, size: Double,
                      placement: GridText.Placement, vertical: Bool, fade: Double,
                      into grid: inout GridText.Grid, screenAspect: Float,
                      indexOfCharacter: (Character) -> Int?) {
        if style == "glyphs" {
            GridText.letters(text, in: &grid, placement: placement, vertical: vertical,
                             fade: fade, indexOfCharacter: indexOfCharacter)
        } else {
            GridText.shape(text, in: &grid, fontNamed: config.resolvedMessageFont,
                           heightFraction: size, placement: placement,
                           screenAspect: screenAspect, fade: fade)
        }
    }
}
