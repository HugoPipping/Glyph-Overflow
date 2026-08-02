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

    /// The current word, and when it started. Held rather than recomputed so
    /// it does not jump around while it is on screen.
    private struct ActiveWord {
        var text: String
        var placement: GridText.Placement
        /// When it became *eligible*. Not when it appears — that is up to the
        /// rain, and is recorded in `finishedAt`.
        var startedAt: Double
        /// When the rain's cursor reached each character, in order. A nil
        /// entry is a character the cursor has not got to yet.
        var writtenAt: [Double?]
        /// When the last character landed, which is when the hold begins.
        var finishedAt: Double?
        /// When each character gives up being a character and goes back to
        /// cycling matrix glyphs. Shuffled, so the phrase corrupts in no
        /// particular order rather than sweeping tidily along.
        var corruptAt: [Double] = []
        /// Cells a drop has wiped since the corruption finished.
        var wiped: [Bool] = []

        var isWriting: Bool { finishedAt == nil }
    }
    private var activeWord: ActiveWord?
    private var nextWordAt: Double = 0

    /// How long a phrase waits for rain before giving up its slot and letting
    /// the next one try somewhere else. Long enough not to fire in ordinary
    /// use; short enough that a phrase placed in a dead column is not a
    /// permanent stall.
    static let patience: Double = 25

    /// Where the clock sits when its position is random — chosen once per
    /// appearance, not per frame.
    private var clockPlacement: GridText.Placement?
    private var clockShownAt: Double = 0

    init(config: MatrixConfig, now: @escaping () -> Date = Date.init) {
        self.config = config
        self.now = now
    }

    /// True when nothing is configured to say anything, so the renderer can
    /// skip the whole path.
    var isIdle: Bool {
        !config.clock && phrases.isEmpty
    }

    /// The phrases to show right now: the list, unless it is switched off.
    ///
    /// Everything asks this rather than `wordList(config.words)` directly, so
    /// that the toggle cannot be honoured in one place and forgotten in
    /// another — the schedule, the atlas and the drawing all have to agree.
    var phrases: [String] {
        config.showWords ? GridTextDirector.wordList(config.words) : []
    }

    /// The words, split on newlines or vertical bars — a text box wants
    /// newlines, a pasted link wants something that survives a query string.
    static func wordList(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "|" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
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
            dateFormatter.dateFormat = "EEE d MMM"
            lines.append((dateFormatter.string(from: now()), 0.42))
        }
        return lines
    }

    /// What the clock reads right now.
    func clockText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var format = config.clock24 ? "HH:mm" : "h:mm"
        if config.clockSeconds { format += ":ss" }
        if !config.clock24 { format += " a" }
        formatter.dateFormat = format
        return formatter.string(from: now())
    }

    /// Builds the grid for this moment.
    ///
    /// `time` is the renderer's own clock in seconds, used for scheduling and
    /// fades; `now()` supplies the wall time the clock displays. Keeping those
    /// separate is what lets a test scrub through the schedule without the
    /// displayed time drifting underneath it.
    func grid(columns: Int, rows: Int, time: Double, screenAspect: Float,
              indexOfCharacter: (Character) -> Int?) -> GridText.Grid {

        var grid = GridText.Grid(columns: columns, rows: rows)

        if config.clock {
            let fade = clockFade(at: time)
            if fade > 0 {
                let placement = placementForClock(columns: columns, rows: rows, time: time)
                if config.clockStyle == "letters" {
                    var row = placement.centreRow
                    for line in clockLines() {
                        GridText.letters(line.text, in: &grid,
                                         placement: .init(centreColumn: placement.centreColumn,
                                                          centreRow: row),
                                         vertical: false, fade: fade,
                                         indexOfCharacter: indexOfCharacter)
                        row += 2
                    }
                } else {
                    GridText.shape(lines: clockLines(), in: &grid, fontNamed: config.resolvedTextFont,
                                   heightFraction: config.clockSize, placement: placement,
                                   screenAspect: screenAspect, fade: fade)
                }
            }
        }

        let words = phrases
        if !words.isEmpty {
            updateWord(words: words, columns: columns, rows: rows, time: time)
            if let active = activeWord {
                let age = time - active.startedAt
                let vertical = config.wordOrientation == "vertical"

                if config.wordStyle == "letters", config.wordReveal == "cursor" {
                    let written = rainWritten(view(of: active), time: time)
                    if written.fades.contains(where: { $0 > 0 }) {
                        // No `cursorAt`: the cursor drawn here used to be an
                        // invention of this file's own. The bright head of the
                        // phrase is now the rain's real drop, which is already
                        // on screen because it is the thing doing the writing.
                        GridText.letters(active.text, in: &grid, placement: active.placement,
                                         vertical: vertical, fades: written.fades,
                                         cursorAt: nil, corrupted: written.corrupted,
                                         indexOfCharacter: indexOfCharacter)
                    }
                } else {
                    let fade = fadeCurve(age: age, hold: config.wordHold, fade: config.textFade)
                    if fade > 0 {
                        draw(active.text, style: config.wordStyle, size: config.wordSize,
                             placement: active.placement, vertical: vertical,
                             fade: fade, into: &grid, screenAspect: screenAspect,
                             indexOfCharacter: indexOfCharacter)
                    }
                }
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
            let fade = (clockFade(at: time) * 32).rounded()
            if fade > 0 { parts.append("c:\(clockText()):\(fade)") }
        }
        if let active = activeWord {
            let age = time - active.startedAt
            if config.wordStyle == "letters", config.wordReveal == "cursor" {
                // How many characters the rain has reached is what changes, so
                // that is what the signature has to carry. It also has to keep
                // changing while the phrase is *waiting* to be written, or the
                // grid would stop being rebuilt and the cursor would never be
                // seen arriving.
                let reached = active.writtenAt.filter { $0 != nil }.count
                let written = rainWritten(view(of: active), time: time)
                let lit = (written.fades.reduce(0, +) * 8).rounded()
                let rotted = written.corrupted.filter { $0 }.count
                parts.append("w:\(active.text):\(active.startedAt):"
                             + "\(reached):\(lit):\(rotted)")
            } else {
                let fade = (fadeCurve(age: age, hold: config.wordHold,
                                      fade: config.textFade) * 32).rounded()
                if fade > 0 { parts.append("w:\(active.text):\(active.startedAt):\(fade)") }
            }
        } else if !phrases.isEmpty, time >= nextWordAt {
            // A word is due but has not started, because starting one happens
            // in grid(). Saying so here is what gets grid() called at all —
            // without it the schedule would stall the moment the signature
            // stopped changing.
            parts.append("due")
        }
        return parts.joined(separator: "|")
    }

    /// Every character anything might need to draw, so the message atlas can
    /// be built once with all of them in it.
    func requiredCharacters() -> String {
        var characters = ""
        if config.clock {
            // Every digit, not just the ones the clock happens to show now.
            characters += "0123456789:APM "
            if config.clockDate {
                characters += "MonTueWedThuFriSatSunJanFebMarAprMayJunJulAugSepOctNovDec"
                characters += "0123456789 "
            }
        }
        characters += phrases.joined()
        return characters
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
        guard config.wordStyle == "letters", config.wordReveal == "cursor",
              var active = activeWord else { return }
        if active.isWriting {
            advanceWriting(&active, time: time)
        } else {
            advanceWiping(&active, time: time)
        }
        activeWord = active
    }

    /// True while a phrase is waiting for the rain or part-written by it.
    /// The renderer stops throttling the rasteriser while this holds.
    var isWritingNow: Bool {
        guard config.wordStyle == "letters", config.wordReveal == "cursor",
              let active = activeWord else { return false }
        return active.isWriting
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
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = trimmed.count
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
    /// Horizontal phrases and vertical ones need no separate handling: each
    /// character simply waits for a cursor in its own cell. Down a column that
    /// is one drop writing in order; across a row it is a different drop per
    /// column, arriving raggedly, which is what a line of text picked out of
    /// falling rain actually looks like.
    private func advanceWriting(_ active: inout ActiveWord, time: Double) {
        let vertical = config.wordOrientation == "vertical"
        let positions = cells(for: active.text, placement: active.placement,
                              vertical: vertical)
        // The letter appears in the cell the cursor has just *left*, not the
        // one it is in. The drop's head stays the rain's own cursor the whole
        // way down, and the text follows in its wake — without this there is a
        // visible flicker as the bright cursor turns into a character.
        //
        // One row below, because that is where a cursor is when it has just
        // passed through this cell: drops fall, and row numbers grow downwards.
        for (offset, cell) in positions.enumerated() where offset < active.writtenAt.count {
            guard active.writtenAt[offset] == nil else { continue }
            if isCursor(column: cell.column, row: cell.row + 1) {
                active.writtenAt[offset] = time
            }
        }
        if active.writtenAt.allSatisfy({ $0 != nil }), active.finishedAt == nil {
            active.finishedAt = time
            // Each letter gets its own moment to go back to code, drawn now so
            // it does not change from frame to frame. Random rather than
            // ordered: the rain corrupts what it has already written in no
            // pattern, and a phrase that decayed left-to-right would read as a
            // second effect rather than as the code reclaiming it.
            let start = time + config.wordHold
            let spread = max(0, config.wordCorrupt)
            active.corruptAt = active.writtenAt.map { _ in
                start + (spread > 0 ? Double.random(in: 0...spread) : 0)
            }
            active.wiped = [Bool](repeating: false, count: active.writtenAt.count)
        }
    }

    // MARK: - How a phrase is lit

    /// How lit each character is, and whether it is still a character at all.
    ///
    /// Three stages, and the exit is the part worth reading twice.
    ///
    /// **Written** — a character lights from the moment the drop passed it.
    ///
    /// **Corrupting** — after the hold, each character reaches its own moment
    /// and stops being a character: `corrupted` goes true, the cell drops back
    /// to drawing the rain's own glyph and cycling with everything else, while
    /// keeping the phrase's brightness. The word is still there as a shape, now
    /// spelled in nonsense. It does not fade during this; a phrase half turned
    /// back into code is the whole point of the effect.
    ///
    /// **Gone** — only once every character has corrupted does the block leave,
    /// by fading from the top, or by a drop wiping cells as it falls through
    /// them, or whichever of those happens first.
    func rainWritten(_ active: ActiveWordView, time: Double)
        -> (fades: [Double], corrupted: [Bool]) {

        let count = active.writtenAt.count
        guard count > 0 else { return ([], []) }
        let fadeIn = max(0.01, config.textFade)

        guard let finished = active.finishedAt else {
            let fades = active.writtenAt.map { at -> Double in
                guard let at else { return 0 }
                return min(1, (time - at) / fadeIn)
            }
            return (fades, [Bool](repeating: false, count: count))
        }

        let corrupted = (0..<count).map { index -> Bool in
            guard index < active.corruptAt.count else { return false }
            return time >= active.corruptAt[index]
        }

        // Still holding, or still corrupting: full brightness throughout.
        guard corrupted.allSatisfy({ $0 }) else {
            return ([Double](repeating: 1, count: count), corrupted)
        }

        // Everything is code again, so the block may leave.
        let allCorruptedAt = active.corruptAt.max() ?? finished
        let since = time - allCorruptedAt
        let fadeTime = max(0.05, config.wordExitFade)
        let mode = config.wordExit

        let fades = (0..<count).map { index -> Double in
            // Wiped by a drop, if that is allowed to end it.
            if mode != "fade", index < active.wiped.count, active.wiped[index] { return 0 }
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

    /// A drop falling through a corrupted phrase takes it away.
    ///
    /// Only once everything has corrupted — a drop passing through a phrase
    /// that is still being read should not delete it.
    private func advanceWiping(_ active: inout ActiveWord, time: Double) {
        guard config.wordExit != "fade", let _ = active.finishedAt,
              !active.corruptAt.isEmpty,
              active.corruptAt.allSatisfy({ time >= $0 }) else { return }
        let vertical = config.wordOrientation == "vertical"
        let positions = cells(for: active.text, placement: active.placement, vertical: vertical)
        for (offset, cell) in positions.enumerated() where offset < active.wiped.count {
            if !active.wiped[offset], isCursor(column: cell.column, row: cell.row) {
                active.wiped[offset] = true
            }
        }
    }

    private func view(of active: ActiveWord) -> ActiveWordView {
        ActiveWordView(writtenAt: active.writtenAt, finishedAt: active.finishedAt,
                       corruptAt: active.corruptAt, wiped: active.wiped)
    }

    /// The parts of an active phrase the fade calculation needs. Named so the
    /// method above can be exercised by tests without a live director.
    struct ActiveWordView {
        var writtenAt: [Double?]
        var finishedAt: Double?
        var corruptAt: [Double] = []
        var wiped: [Bool] = []
    }

    /// How long a phrase stays once it has been written.
    ///
    /// Only the part after the last character lands is on a clock; getting
    /// written is the rain's business and takes as long as it takes.
    func wordLifetime() -> Double {
        config.wordHold + max(0, config.wordCorrupt) + max(0.05, config.wordExitFade)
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
        return fadeCurve(age: phase, hold: config.clockHold, fade: config.textFade)
    }

    private func placementForClock(columns: Int, rows: Int, time: Double) -> GridText.Placement {
        switch config.clockPosition {
        case "top":
            return GridText.Placement(centreColumn: Double(columns) / 2,
                                      centreRow: Double(rows) * 0.22)
        case "bottom":
            return GridText.Placement(centreColumn: Double(columns) / 2,
                                      centreRow: Double(rows) * 0.78)
        case "random":
            // Re-rolled once per appearance rather than per frame, or the
            // clock would scatter itself across the screen.
            let cycle = max(1, config.clockEvery > 0 ? config.clockEvery : 3600)
            let appearance = (time / cycle).rounded(.down)
            if clockPlacement == nil || clockShownAt != appearance {
                clockShownAt = appearance
                clockPlacement = randomPlacement(columns: columns, rows: rows,
                                                 margin: config.clockSize)
            }
            return clockPlacement ?? GridText.Placement(centreColumn: Double(columns) / 2,
                                                        centreRow: Double(rows) / 2)
        default:
            return GridText.Placement(centreColumn: Double(columns) / 2,
                                      centreRow: Double(rows) / 2)
        }
    }

    /// How long a phrase occupies its slot.
    ///
    /// For a rain-written phrase this only covers the part that is on a clock.
    /// Waiting for a drop and being written take as long as the rain takes,
    /// and `updateWord` keeps the phrase alive until it has finished rather
    /// than retiring it on a timer.
    private func wordTotal(_ text: String) -> Double {
        config.wordStyle == "letters" && config.wordReveal == "cursor"
            ? wordLifetime()
            : config.wordHold + config.textFade * 2
    }

    private func updateWord(words: [String], columns: Int, rows: Int, time: Double) {
        let total = activeWord.map { wordTotal($0.text) }
            ?? (config.wordHold + config.textFade * 2)
        let cycle = total + max(0, config.wordEvery)

        if let active = activeWord {
            if config.wordStyle == "letters", config.wordReveal == "cursor" {
                // A rain-written phrase retires when the rain has finished
                // with it, not when a timer says so. Until the last character
                // has been reached there is nothing to count down.
                guard let finished = active.finishedAt else {
                    // One exception, or a phrase placed where the rain never
                    // falls would hold the slot forever.
                    if time - active.startedAt < GridTextDirector.patience { return }
                    nextWordAt = time
                    activeWord = nil
                    return
                }
                if time < finished + wordLifetime() { return }
                nextWordAt = time + max(0, config.wordEvery)
                activeWord = nil
            } else {
                if time < active.startedAt + total { return }
                nextWordAt = active.startedAt + cycle
                activeWord = nil
            }
        }

        // The schedule runs on its own clock rather than starting whenever it
        // is first asked. Otherwise a word's fade-in would begin at the moment
        // of the first frame, and the same question asked twice would give
        // different answers.
        if time - nextWordAt > cycle {
            nextWordAt += ((time - nextWordAt) / cycle).rounded(.down) * cycle
        }
        guard time >= nextWordAt else { return }

        let text = words.randomElement() ?? words[0]
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        activeWord = ActiveWord(text: text,
                                placement: placementForWord(text, columns: columns, rows: rows),
                                startedAt: nextWordAt,
                                writtenAt: [Double?](repeating: nil, count: count),
                                finishedAt: nil)
    }

    private func placementForWord(_ text: String,
                                  columns: Int, rows: Int) -> GridText.Placement {
        switch config.wordPlacement {
        case "centre", "center":
            return GridText.Placement(centreColumn: Double(columns) / 2,
                                      centreRow: Double(rows) / 2)
        default:
            // Half the word's extent, as a share of the grid, so the centre
            // can be placed anywhere that keeps all of it on screen.
            let vertical = config.wordOrientation == "vertical"
            let cells = Double(text.count)
            let horizontalMargin: Double
            let verticalMargin: Double
            if config.wordStyle == "letters" {
                horizontalMargin = (vertical ? 1 : cells / 2) / Double(columns)
                verticalMargin = (vertical ? cells / 2 : 1) / Double(rows)
            } else {
                // Shape style is drawn to fit the width, so its own size is
                // the only thing that can push it off the top or bottom.
                horizontalMargin = 0.5
                verticalMargin = config.wordSize / 2
            }
            return randomPlacement(columns: columns, rows: rows,
                                   marginX: horizontalMargin, marginY: verticalMargin)
        }
    }

    private func randomPlacement(columns: Int, rows: Int,
                                 margin: Double) -> GridText.Placement {
        randomPlacement(columns: columns, rows: rows, marginX: margin, marginY: margin)
    }

    /// A centre far enough from the edges that the whole thing fits.
    ///
    /// The margins are half the text's extent, so the centre has to land
    /// between them. An earlier version drew from the wrong range entirely and
    /// pushed long phrases off the top of the screen, where the cells simply
    /// did not exist — which looked like a word failing to appear.
    private func randomPlacement(columns: Int, rows: Int,
                                 marginX: Double, marginY: Double) -> GridText.Placement {
        func centre(_ margin: Double) -> Double {
            let low = min(margin, 0.5)
            let high = max(1 - margin, 0.5)
            // Text taller or wider than the screen has nowhere to go but the
            // middle, where at least it loses the same amount at both ends.
            return low < high ? Double.random(in: low...high) : 0.5
        }
        return GridText.Placement(centreColumn: centre(marginX) * Double(columns),
                                  centreRow: centre(marginY) * Double(rows))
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
            GridText.shape(text, in: &grid, fontNamed: config.resolvedTextFont,
                           heightFraction: size, placement: placement,
                           screenAspect: screenAspect, fade: fade)
        }
    }
}
