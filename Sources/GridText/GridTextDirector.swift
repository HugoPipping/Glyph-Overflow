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
        !config.clock && GridTextDirector.wordList(config.words).isEmpty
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
                    GridText.shape(lines: clockLines(), in: &grid, fontNamed: config.textFont,
                                   heightFraction: config.clockSize, placement: placement,
                                   screenAspect: screenAspect, fade: fade)
                }
            }
        }

        let words = GridTextDirector.wordList(config.words)
        if !words.isEmpty {
            updateWord(words: words, columns: columns, rows: rows, time: time)
            if let active = activeWord {
                let age = time - active.startedAt
                let fade = fadeCurve(age: age, hold: config.wordHold, fade: config.textFade)
                if fade > 0 {
                    draw(active.text, style: config.wordStyle, size: config.wordSize,
                         placement: active.placement,
                         vertical: config.wordOrientation == "vertical",
                         fade: fade, into: &grid, screenAspect: screenAspect,
                         indexOfCharacter: indexOfCharacter)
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
            let fade = (fadeCurve(age: time - active.startedAt,
                                  hold: config.wordHold, fade: config.textFade) * 32).rounded()
            if fade > 0 { parts.append("w:\(active.text):\(active.startedAt):\(fade)") }
        } else if !GridTextDirector.wordList(config.words).isEmpty, time >= nextWordAt {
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
        characters += GridTextDirector.wordList(config.words).joined()
        return characters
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

    private func updateWord(words: [String], columns: Int, rows: Int, time: Double) {
        let total = config.wordHold + config.textFade * 2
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
            // Keep the whole word on screen: in letters mode it is as wide as
            // it is long in cells, in shape mode as wide as it is tall.
            let vertical = config.wordOrientation == "vertical"
            let cells = Double(text.count)
            let horizontalMargin = config.wordStyle == "letters"
                ? (vertical ? 1 : cells / 2) / Double(columns)
                : config.wordSize * cells * 0.4
            let verticalMargin = config.wordStyle == "letters"
                ? (vertical ? cells / 2 : 1) / Double(rows)
                : config.wordSize / 2
            return randomPlacement(columns: columns, rows: rows,
                                   marginX: min(0.45, horizontalMargin),
                                   marginY: min(0.45, verticalMargin))
        }
    }

    private func randomPlacement(columns: Int, rows: Int,
                                 margin: Double) -> GridText.Placement {
        randomPlacement(columns: columns, rows: rows,
                        marginX: min(0.45, margin), marginY: min(0.45, margin))
    }

    private func randomPlacement(columns: Int, rows: Int,
                                 marginX: Double, marginY: Double) -> GridText.Placement {
        let x = Double.random(in: (0.5 + marginX)...(max(0.51 + marginX, 1 - marginX)))
        let y = Double.random(in: (0.5 + marginY)...(max(0.51 + marginY, 1 - marginY)))
        // Drawn in 0…1 above the midpoint, then reflected at random, so a
        // margin never squeezes the choice into one corner.
        let mirroredX = Bool.random() ? x : 1 - x
        let mirroredY = Bool.random() ? y : 1 - y
        return GridText.Placement(centreColumn: mirroredX * Double(columns),
                                  centreRow: mirroredY * Double(rows))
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
            GridText.shape(text, in: &grid, fontNamed: config.textFont,
                           heightFraction: size, placement: placement,
                           screenAspect: screenAspect, fade: fade)
        }
    }
}
