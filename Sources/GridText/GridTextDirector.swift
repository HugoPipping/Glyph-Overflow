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
        var startedAt: Double
    }
    private var activeWord: ActiveWord?
    private var nextWordAt: Double = 0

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
                    let written = cursorReveal(active.text, age: age)
                    if written.cursor != nil || written.fades.contains(where: { $0 > 0 }) {
                        GridText.letters(active.text, in: &grid, placement: active.placement,
                                         vertical: vertical, fades: written.fades,
                                         cursorAt: written.cursor,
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
                // The cursor's position is what changes here, so that is what
                // the signature has to carry.
                let written = cursorReveal(active.text, age: age)
                let shown = written.fades.filter { $0 > 0 }.count
                if shown > 0 || written.cursor != nil {
                    parts.append("w:\(active.text):\(active.startedAt):"
                                 + "\(shown):\(written.cursor ?? -1)")
                }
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

    // MARK: - Writing with a cursor

    /// How long a cursor takes to travel the length of a word.
    ///
    /// Tied to the number of characters rather than to the fade setting, so a
    /// long phrase does not have to be written at a sprint. The fade setting
    /// still scales it, which is what makes it adjustable at all.
    private func cursorDuration(_ text: String) -> Double {
        let characters = Double(max(1, text.trimmingCharacters(in: .whitespaces).count))
        return max(0.2, config.textFade) * max(1, characters / 6)
    }

    /// How long a cursor-written word is up altogether: written, held, erased.
    func cursorTotal(_ text: String) -> Double {
        cursorDuration(text) * 2 + config.wordHold
    }

    /// A fade per character, and where the cursor is.
    ///
    /// The cinematic version: a cursor falls down the column leaving letters
    /// behind it, the phrase holds, then the cursor falls again and takes them
    /// away. Timings become approximate once the length of the text is part of
    /// them, which is the right trade — a phrase written at a readable pace
    /// matters more than one written in exactly the time it was told to.
    func cursorReveal(_ text: String, age: Double) -> (fades: [Double], cursor: Int?) {
        let characters = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let count = characters.count
        guard count > 0 else { return ([], nil) }

        let travel = cursorDuration(text)
        var fades = [Double](repeating: 0, count: count)

        if age < 0 { return (fades, nil) }

        if age < travel {
            // Writing. Everything the cursor has passed is up.
            let reached = age / travel * Double(count)
            let cursor = min(count - 1, Int(reached))
            for i in 0..<count where Double(i) < reached { fades[i] = 1 }
            return (fades, cursor)
        }

        if age < travel + config.wordHold {
            return ([Double](repeating: 1, count: count), nil)
        }

        let erasing = age - travel - config.wordHold
        if erasing < travel {
            // Erasing, the same way: gone behind the cursor, still there ahead.
            let reached = erasing / travel * Double(count)
            let cursor = min(count - 1, Int(reached))
            for i in 0..<count where Double(i) >= reached { fades[i] = 1 }
            return (fades, cursor)
        }

        return (fades, nil)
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

    private func wordTotal(_ text: String) -> Double {
        config.wordStyle == "letters" && config.wordReveal == "cursor"
            ? cursorTotal(text)
            : config.wordHold + config.textFade * 2
    }

    private func updateWord(words: [String], columns: Int, rows: Int, time: Double) {
        let total = activeWord.map { wordTotal($0.text) }
            ?? (config.wordHold + config.textFade * 2)
        let cycle = total + max(0, config.wordEvery)

        if let active = activeWord {
            if time < active.startedAt + total { return }
            nextWordAt = active.startedAt + cycle
            activeWord = nil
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
        activeWord = ActiveWord(text: text,
                                placement: placementForWord(text, columns: columns, rows: rows),
                                startedAt: nextWordAt)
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
