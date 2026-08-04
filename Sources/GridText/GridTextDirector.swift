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
        /// The top row of the phrase. Fixed when it becomes due. For a vertical
        /// phrase placed at random the *column* is not — see `anchor`.
        let topRow: Int
        /// True when the column was chosen in advance rather than being left to
        /// whichever drop turns up first.
        let columnIsFixed: Bool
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

    /// Where the clock sits when its position is random — chosen once per
    /// appearance, not per frame.
    private var clockPlacement: GridText.Placement?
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

    private struct WrittenClock {
        var placement: GridText.Placement
        let vertical: Bool
        /// True when the column was settled in advance rather than left to
        /// whichever drop arrived first.
        let columnIsFixed: Bool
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
    private var writtenClock: WrittenClock?
    /// When the clock may next look for rain.
    private var clockDueAt: Double = 0

    /// True when the clock is written into the rain rather than drawn over it.
    private var clockIsWritten: Bool {
        config.clock && config.clockStyle == "letters"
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
                layout.append((character, column, Int((top + Double(offset)).rounded())))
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

    /// Start the clock looking for rain, or let go of one whose time is up.
    private func updateWrittenClock(in seen: GridText.Visible, gridRows: Int,
                                    heightScale: Double, time: Double) {
        guard clockIsWritten else { writtenClock = nil; return }

        let vertical = config.clockOrientation == "vertical"
        let atRandom = config.clockPosition == "random"
        if let clock = writtenClock {
            // `clock.vertical != vertical` catches the setting being changed
            // underneath a clock that is already up.
            let gone = clock.finishedAt != nil
                && rainWritten(view(ofClock: clock), time: time).fades.allSatisfy { $0 <= 0 }
            guard gone || clock.vertical != vertical else { return }
            writtenClock = nil
            clockDueAt = time + max(0, config.clockEvery)
        }
        guard time >= clockDueAt else { return }

        let placement = placementForClock(in: seen, heightScale: heightScale, time: time)
        let count = clockLayout(at: placement, vertical: vertical).count
        guard count > 0 else { return }
        writtenClock = WrittenClock(placement: placement, vertical: vertical,
                                    columnIsFixed: !vertical || !atRandom,
                                    writtenAt: [Double?](repeating: nil, count: count),
                                    anchoredAt: nil, finishedAt: nil)
    }

    /// Light whatever the rain has reached of the clock.
    private func advanceWrittenClock(time: Double) {
        guard clockIsWritten, var clock = writtenClock, clock.isWriting else { return }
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
            let row = layout[0].row + 1
            let column: Int?
            if clock.columnIsFixed {
                let fixed = layout[0].column
                column = isCursor(column: fixed, row: row) ? fixed : nil
            } else {
                column = visibleColumns.clamped(to: 0..<max(1, cursorColumns))
                    .filter { isCursor(column: $0, row: row) }
                    .randomElement()
            }
            guard let column else { writtenClock = clock; return }
            clock.placement.centreColumn = Double(column)
            layout = clockLayout(at: clock.placement, vertical: true)
            clock.anchoredAt = time
            clock.writtenAt[0] = time
        } else if clock.vertical {
            // One drop, in order, the same way a vertical message is written.
            if let next = clock.writtenAt.firstIndex(where: { $0 == nil }) {
                var reached: Int?
                for step in 0..<GridTextDirector.cursorReach {
                    let offset = next + step
                    guard offset < layout.count else { break }
                    if isCursor(column: layout[offset].column, row: layout[offset].row + 1) {
                        reached = offset
                    }
                }
                if let reached { for offset in next...reached { clock.writtenAt[offset] = time } }
            }
        } else {
            // A drop per column, arriving in no order.
            for (offset, cell) in layout.enumerated() where clock.writtenAt[offset] == nil {
                if isCursor(column: cell.column, row: cell.row + 1) {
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
            // The same three stages a message has, and the same settings drive
            // them: it stands for `clockHold`, then each cell reaches its own
            // moment and goes back to code, then the block leaves.
            clock.displayEndsAt = time + max(0, config.clockHold)
            let start = max(clock.displayEndsAt ?? time, time)
            let spread = max(0, config.messageCorrupt)
            clock.corruptAt = clock.writtenAt.map { _ in
                start + (spread > 0 ? Double.random(in: 0...spread) : 0)
            }
            clock.wiped = [Bool](repeating: false, count: clock.writtenAt.count)
        }
        writtenClock = clock
    }

    /// A drop through a corrupted clock takes it away, exactly as it would a
    /// message.
    private func advanceClockWiping(time: Double) {
        guard config.messageExit != "fade", var clock = writtenClock,
              clock.finishedAt != nil, !clock.corruptAt.isEmpty,
              clock.corruptAt.allSatisfy({ time >= $0 }) else { return }
        let layout = clockLayout(at: clock.placement, vertical: clock.vertical)
        for (offset, cell) in layout.enumerated() where offset < clock.wiped.count {
            if !clock.wiped[offset], isCursor(column: cell.column, row: cell.row) {
                clock.wiped[offset] = true
            }
        }
        writtenClock = clock
    }

    private func view(ofClock clock: WrittenClock) -> ActiveWordView {
        ActiveWordView(vertical: clock.vertical, writtenAt: clock.writtenAt,
                       finishedAt: clock.finishedAt, corruptAt: clock.corruptAt,
                       wiped: clock.wiped)
    }

    /// Draws the clock as far as the rain has got with it, and as far into
    /// leaving as it has gone.
    private func drawWrittenClock(into clock: inout GridText.Grid, time: Double,
                                  indexOfCharacter: (Character) -> Int?) {
        guard let state = writtenClock else { return }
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
            } else if let index = indexOfCharacter(cell.character) {
                clock[cell.column, cell.row] = GridText.Cell(emphasis: Float(min(1, fade)),
                                                             letter: index)
            }
        }
    }

    init(config: MatrixConfig, now: @escaping () -> Date = Date.init) {
        self.config = config
        self.now = now
    }

    /// True when nothing is configured to say anything, so the renderer can
    /// skip the whole path.
    var isIdle: Bool {
        !config.clock && phrases.isEmpty
    }

    /// True when phrases are written into the rain by the rain's own drops,
    /// rather than simply fading up where they are placed.
    private var isRainWritten: Bool {
        config.messageStyle == "letters" && config.messageReveal == "cursor"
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
        config.clockUsesCode && config.clockStyle == "letters"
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

        if config.clock {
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
                if config.clockStyle == "letters" {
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
        guard !words.isEmpty else { return grid }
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
        if config.clock {
            if clockIsWritten {
                // How much of it the rain has reached while it is arriving, and
                // how much light is left in it while it is leaving. Both have
                // to show here: the grid is only rebuilt when this changes, so
                // anything the clock is in the middle of doing has to be
                // visible in it or it would stop halfway.
                if let state = writtenClock {
                    let reached = state.writtenAt.filter { $0 != nil }.count
                    let written = rainWritten(view(ofClock: state), time: time)
                    let lit = (written.fades.reduce(0, +) * 8).rounded()
                    let rotted = written.corrupted.filter { $0 }.count
                    parts.append("c:\(clockText()):\(reached):\(lit):\(rotted)")
                } else if time >= clockDueAt {
                    parts.append("c:due")
                }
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
        if !phrases.isEmpty, time >= nextDueAt,
           !active.contains(where: { $0.displayEndsAt == nil }) {
            parts.append("due")
        }
        return parts.joined(separator: "|")
    }

    /// Every character the clock might need to draw.
    ///
    /// Separate from the phrases' because the two can be set in different
    /// typefaces, and a face gets an atlas of its own.
    func clockCharacters() -> String {
        guard config.clock else { return "" }
        // Every digit, not just the ones the clock happens to show now.
        var characters = "0123456789:"
        if !clockIsCode { characters += "APM " }
        if config.clockDate { characters += "." }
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
        advanceWrittenClock(time: time)
        advanceClockWiping(time: time)
        guard isRainWritten else { return }
        // Copied out, changed, put back — rather than passing `&active[index]`
        // straight in. Deciding where a phrase may be written means reading the
        // cells the *other* phrases hold, and reading the array while an
        // element of it is being modified in place is an exclusivity violation.
        // It is also a real question: the answer depends on the others.
        let snapshot = active
        for index in active.indices {
            var phrase = active[index]
            if phrase.isWriting {
                let taken = occupiedCells(of: snapshot, excluding: index)
                advanceWriting(&phrase, avoiding: taken, time: time)
            } else {
                advanceWiping(&phrase, time: time)
            }
            active[index] = phrase
        }
    }

    /// True while a phrase is waiting for the rain or part-written by it.
    /// The renderer stops throttling the rasteriser while this holds.
    var isWritingNow: Bool {
        if let clock = writtenClock, clock.isWriting { return true }
        guard isRainWritten else { return false }
        return active.contains { $0.isWriting }
    }

    private func isCursor(column: Int, row: Int) -> Bool {
        guard cursorColumns > 0 else { return false }
        let index = row * cursorColumns + column
        guard index >= 0, index < cursors.count else { return false }
        return cursors[index]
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
        let row = phrase.topRow + 1

        guard phrase.anchoredAt != nil else {
            // One row below the top cell: a character lights in the cell the
            // cursor has just *left*, so the drop's head stays the rain's own
            // and the text follows in its wake.
            let column: Int?
            if phrase.columnIsFixed {
                let fixed = Int(phrase.placement.centreColumn.rounded())
                column = isCursor(column: fixed, row: row) ? fixed : nil
            } else {
                // The height was chosen when the phrase became due; the column
                // is whichever drop reaches that height first, so the phrase
                // starts as near its due moment as the rain allows. Several
                // drops can arrive on the same frame, and taking the first
                // would line every phrase up against the left-hand edge.
                // Only columns where the whole phrase would have room. A drop
                // arriving over a message that has not finished leaving is not
                // an invitation to write on top of it.
                column = visibleColumns.clamped(to: 0..<max(1, cursorColumns))
                    .filter { candidate in
                        guard isCursor(column: candidate, row: row) else { return false }
                        return !(0..<count).contains { offset in
                            taken.contains(CellKey(column: candidate,
                                                   row: phrase.topRow + offset))
                        }
                    }
                    .randomElement()
            }
            guard let column else { return }
            phrase.placement.centreColumn = Double(column)
            phrase.anchoredAt = time
            phrase.writtenAt[0] = time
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
            if isCursor(column: column, row: phrase.topRow + offset + 1) { reached = offset }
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
            if isCursor(column: cell.column, row: cell.row + 1) {
                phrase.writtenAt[offset] = time
            }
        }
    }

    /// Start the display timer, and with it the gap before the next phrase.
    ///
    /// The gap is measured from the end of the display rather than from the
    /// phrase leaving, so a phrase that is still corrupting and fading does not
    /// hold up the next one.
    private func startDisplayTimer(_ phrase: inout ActivePhrase, at time: Double) {
        let ends = time + max(0, config.messageHold)
        phrase.displayEndsAt = ends
        nextDueAt = ends + max(0, config.messageEvery)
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

        guard phrase.vertical else {
            let fades = (0..<count).map { index -> Double in
                if mode != "fade", index < phrase.wiped.count, phrase.wiped[index] { return 0 }
                // Still a character, or set to wait for a drop: fully lit.
                guard corrupted[index], mode != "wiped" else { return 1 }
                return max(0, min(1, 1 - (time - phrase.corruptAt[index]) / fadeTime))
            }
            return (fades, corrupted)
        }

        // Still holding, or still corrupting: full brightness throughout.
        guard corrupted.allSatisfy({ $0 }) else {
            return ([Double](repeating: 1, count: count), corrupted)
        }

        // Everything is code again, so the block may leave.
        let since = time - (phrase.corruptAt.max() ?? time)

        let fades = (0..<count).map { index -> Double in
            // Wiped by a drop, if that is allowed to end it.
            if mode != "fade", index < phrase.wiped.count, phrase.wiped[index] { return 0 }
            guard mode != "wiped" else { return 1 }

            // Top-first: each character starts fading a little after the one
            // before it, so the phrase empties from its head rather than all
            // at once. The stagger shares the fade time rather than adding to
            // it, or a long phrase would take far longer than the slider says.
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
        if phrase.vertical, !phrase.corruptAt.allSatisfy({ time >= $0 }) { return }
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
                       wiped: phrase.wiped)
    }

    /// The parts of an active phrase the fade calculation needs. Named so the
    /// method above can be exercised by tests without a live director.
    struct ActiveWordView {
        var vertical: Bool = true
        var writtenAt: [Double?]
        var finishedAt: Double?
        var corruptAt: [Double] = []
        var wiped: [Bool] = []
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
        style == "letters" ? config.rainTrailSeconds : max(0.01, shapeFade)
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

    private func placementForClock(in seen: GridText.Visible, heightScale: Double,
                                   time: Double) -> GridText.Placement {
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
        // Only ever one phrase on its way in. The gap timer does not even start
        // until the one before it has been read, so the only overlap possible
        // is with phrases that are already on their way out.
        guard !active.contains(where: { $0.displayEndsAt == nil }) else { return }
        guard time >= nextDueAt else { return }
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

    /// Has this phrase finished leaving?
    private func hasLeft(_ phrase: ActivePhrase, time: Double) -> Bool {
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

    private func occupiedCells(of phrases: [ActivePhrase],
                               excluding index: Int?) -> Set<CellKey> {
        var taken: Set<CellKey> = []
        for (position, phrase) in phrases.enumerated() where position != index {
            // A phrase still waiting for its rain holds its place too:
            // otherwise the one after it could be given the same cells before
            // either had been written.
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
        let vertical = config.messageOrientation == "vertical"
        let centred = config.messagePlacement == "centre" || config.messagePlacement == "center"
        let taken = occupiedCells()

        var placement = GridText.Placement(centreColumn: 0, centreRow: 0)
        var clear = false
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
        guard clear else { return false }

        if vertical, !centred {
            // The height is chosen now and the column later, so pick a top row
            // that leaves room for the whole phrase below it.
            let lowest = max(0, seen.rows - count - 1)
            let top = seen.firstRow + (lowest > 0 ? Int.random(in: 0...lowest) : 0)
            placement.centreRow = Double(top) + Double(count - 1) / 2
        }

        var topRow = Int((placement.centreRow
                          - (vertical ? Double(count - 1) / 2 : 0)).rounded())
        if isRainWritten {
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
                                  topRow: topRow, columnIsFixed: centred || !vertical,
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
            if config.messageStyle == "letters" {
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
        if style == "letters" {
            GridText.letters(text, in: &grid, placement: placement, vertical: vertical,
                             fade: fade, indexOfCharacter: indexOfCharacter)
        } else {
            GridText.shape(text, in: &grid, fontNamed: config.resolvedMessageFont,
                           heightFraction: size, placement: placement,
                           screenAspect: screenAspect, fade: fade)
        }
    }
}
