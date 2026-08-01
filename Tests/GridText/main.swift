import CoreGraphics
import CoreText
import Foundation

// Tests for words and a clock written into the rain's grid.
//
// The rasteriser is checked against what the letters actually are — a "1" is
// narrow, an "8" is wide and closed, and both sit where they were put. The
// clock is checked against a *fixed* date rather than the system's, so it can
// be asked what it says at ten to midnight without waiting until then.
//
//   make test-gridtext

var failures = 0
var checks = 0

func check(_ label: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if condition {
        print("✓ \(label)")
    } else {
        failures += 1
        let extra = detail()
        print("✗ \(label)\(extra.isEmpty ? "" : "  — \(extra)")")
    }
}

/// Cells that are inside a letterform.
func lit(_ grid: GridText.Grid, threshold: Float = 0.35) -> Int {
    grid.cells.filter { $0.emphasis > threshold }.count
}

/// The box the marked cells fall in, as (columns, rows) from the top-left.
func bounds(_ grid: GridText.Grid,
            threshold: Float = 0.35) -> (minColumn: Int, maxColumn: Int,
                                         minRow: Int, maxRow: Int)? {
    var minColumn = grid.columns, maxColumn = -1, minRow = grid.rows, maxRow = -1
    for row in 0..<grid.rows {
        for column in 0..<grid.columns where grid[column, row].emphasis > threshold {
            minColumn = min(minColumn, column); maxColumn = max(maxColumn, column)
            minRow = min(minRow, row); maxRow = max(maxRow, row)
        }
    }
    guard maxColumn >= 0 else { return nil }
    return (minColumn, maxColumn, minRow, maxRow)
}

// MARK: - Shape

print("— text drawn as a shape —")

var grid = GridText.Grid(columns: 60, rows: 60)
GridText.shape("8", in: &grid, fontNamed: nil, heightFraction: 0.5,
               placement: .init(centreColumn: 30, centreRow: 30),
               screenAspect: 1, fade: 1)
check("a letter marks cells", lit(grid) > 20, "\(lit(grid)) cells")

if let box = bounds(grid) {
    let centreColumn = Double(box.minColumn + box.maxColumn) / 2
    let centreRow = Double(box.minRow + box.maxRow) / 2
    check("it lands where it was placed",
          abs(centreColumn - 30) < 3 && abs(centreRow - 30) < 3,
          "centred on (\(centreColumn), \(centreRow))")

    // Half the grid's height was asked for; type is measured to its cap
    // height, so a digit comes out a little under that.
    let height = box.maxRow - box.minRow + 1
    check("it is about the size that was asked for",
          height > 15 && height < 36, "\(height) rows of 60")
}

// An empty grid stays empty: nothing to draw is not the same as a blank
// rectangle of emphasis.
var blank = GridText.Grid(columns: 40, rows: 40)
GridText.shape("   ", in: &blank, fontNamed: nil, heightFraction: 0.4,
               placement: .init(centreColumn: 20, centreRow: 20),
               screenAspect: 1, fade: 1)
check("whitespace draws nothing", blank.isEmpty)

var faded = GridText.Grid(columns: 40, rows: 40)
GridText.shape("8", in: &faded, fontNamed: nil, heightFraction: 0.5,
               placement: .init(centreColumn: 20, centreRow: 20),
               screenAspect: 1, fade: 0)
check("a fade of zero draws nothing", faded.isEmpty)

// A "1" is narrower than an "8". If the rasteriser were drawing boxes rather
// than letters this would not hold.
func widthOf(_ text: String) -> Int {
    var g = GridText.Grid(columns: 60, rows: 60)
    GridText.shape(text, in: &g, fontNamed: "Helvetica", heightFraction: 0.5,
                   placement: .init(centreColumn: 30, centreRow: 30),
                   screenAspect: 1, fade: 1)
    guard let box = bounds(g) else { return 0 }
    return box.maxColumn - box.minColumn + 1
}
check("the letters are really letters", widthOf("1") < widthOf("8"),
      "'1' is \(widthOf("1")) cells wide, '8' is \(widthOf("8"))")

// The grid is square in cells but the screen is not, so a wide screen has to
// be drawn into narrower.
let squareWidth = widthOf("8")
var wide = GridText.Grid(columns: 60, rows: 60)
GridText.shape("8", in: &wide, fontNamed: "Helvetica", heightFraction: 0.5,
               placement: .init(centreColumn: 30, centreRow: 30),
               screenAspect: 2, fade: 1)
if let box = bounds(wide) {
    let width = box.maxColumn - box.minColumn + 1
    check("a wide screen is drawn into narrower cells", width < squareWidth,
          "\(width) cells against \(squareWidth) on a square screen")
}

// Long text has to shrink rather than run off the sides.
var long = GridText.Grid(columns: 60, rows: 60)
GridText.shape("23:59:59", in: &long, fontNamed: nil, heightFraction: 0.6,
               placement: .init(centreColumn: 30, centreRow: 30),
               screenAspect: 1.6, fade: 1)
if let box = bounds(long, threshold: 0.2) {
    check("long text is shrunk to fit rather than clipped",
          box.minColumn >= 0 && box.maxColumn <= 59
            && box.minColumn > 0 && box.maxColumn < 59,
          "columns \(box.minColumn)…\(box.maxColumn) of 0…59")
} else {
    check("long text still draws", false)
}

// MARK: - Letters

print("")
print("— text written one character per cell —")

let alphabet = Array("0123456789: ABCDEFGHIJKLMNOPQRSTUVWXYZ")
func index(of character: Character) -> Int? { alphabet.firstIndex(of: character) }

var letters = GridText.Grid(columns: 40, rows: 40)
GridText.letters("HELLO", in: &letters, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fade: 1, indexOfCharacter: index)

let placed = letters.cells.enumerated().filter { $0.element.letter >= 0 }
check("one cell per character", placed.count == 5, "\(placed.count) cells")
check("the characters are the right ones",
      placed.sorted { $0.offset < $1.offset }.map { alphabet[$0.element.letter] } == ["H", "E", "L", "L", "O"],
      "got \(placed.map { alphabet[$0.element.letter] })")
check("they sit on one row",
      Set(placed.map { $0.offset / 40 }).count == 1)
check("centred on where they were placed",
      placed.map { $0.offset % 40 }.sorted() == [18, 19, 20, 21, 22],
      "columns \(placed.map { $0.offset % 40 }.sorted())")

var vertical = GridText.Grid(columns: 40, rows: 40)
GridText.letters("HELLO", in: &vertical, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: true, fade: 1, indexOfCharacter: index)
let down = vertical.cells.enumerated().filter { $0.element.letter >= 0 }
check("a vertical word runs down one column",
      Set(down.map { $0.offset % 40 }).count == 1 && down.count == 5)

var spaced = GridText.Grid(columns: 40, rows: 40)
GridText.letters("A B", in: &spaced, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fade: 1, indexOfCharacter: index)
check("a space keeps its place but draws nothing",
      spaced.cells.filter { $0.letter >= 0 }.count == 2)

var unknown = GridText.Grid(columns: 40, rows: 40)
GridText.letters("A€B", in: &unknown, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fade: 1, indexOfCharacter: index)
check("a character with no glyph is left out, not drawn wrong",
      unknown.cells.filter { $0.letter >= 0 }.count == 2)

// MARK: - The clock

print("")
print("— the clock —")

var config = MatrixConfig()
config.clock = true

/// A fixed moment, so the test can ask what the clock says without racing it.
///
/// In the machine's own time zone, because that is what a clock on the screen
/// shows: pinning this to UTC would test the formatter against a time nobody
/// is being shown.
let calendar = Calendar(identifier: .gregorian)
func moment(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 8, day: 1,
                                       hour: hour, minute: minute, second: second))!
}

func director(_ c: MatrixConfig, at date: Date) -> GridTextDirector {
    var configured = c
    configured.clock = c.clock
    return GridTextDirector(config: configured, now: { date })
}

check("24-hour time", director(config, at: moment(23, 5)).clockText() == "23:05",
      "got '\(director(config, at: moment(23, 5)).clockText())'")

var twelve = config
twelve.clock24 = false
check("12-hour time", director(twelve, at: moment(13, 5)).clockText() == "1:05 PM",
      "got '\(director(twelve, at: moment(13, 5)).clockText())'")
check("noon and midnight are not confused",
      director(twelve, at: moment(0, 30)).clockText() == "12:30 AM",
      "got '\(director(twelve, at: moment(0, 30)).clockText())'")

var seconds = config
seconds.clockSeconds = true
check("seconds", director(seconds, at: moment(9, 8, 7)).clockText() == "09:08:07",
      "got '\(director(seconds, at: moment(9, 8, 7)).clockText())'")

var dated = config
dated.clockDate = true
let lines = director(dated, at: moment(9, 0)).clockLines()
check("the date is a second, smaller line",
      lines.count == 2 && lines[1].scale < 0.6 && lines[1].text.contains("Aug"),
      "got \(lines.map { $0.text })")

// Every digit has to be in the atlas, not just the ones showing now.
let needed = director(seconds, at: moment(9, 8, 7)).requiredCharacters()
check("the message atlas is asked for every digit",
      "0123456789:".allSatisfy { needed.contains($0) })

// MARK: - What is on screen

print("")
print("— what the rain says —")

var wordConfig = MatrixConfig()
wordConfig.words = "WAKE UP|FOLLOW THE RABBIT"
wordConfig.wordStyle = "letters"
// A long gap and a short stay, so "shown" and "gone" are far enough apart to
// be told from each other without the schedule being raced.
wordConfig.wordEvery = 30
wordConfig.wordHold = 4
wordConfig.textFade = 0.5

let wordDirector = GridTextDirector(config: wordConfig, now: { moment(12, 0) })
check("both words are offered",
      GridTextDirector.wordList(wordConfig.words) == ["WAKE UP", "FOLLOW THE RABBIT"])

// A word starts faded out and ramps up, so this asks once the fade is done.
func letters(at time: Double) -> [Int] {
    wordDirector.grid(columns: 60, rows: 60, time: time, screenAspect: 1.6,
                      indexOfCharacter: index)
        .cells.filter { $0.letter >= 0 }.map { $0.letter }
}

let first = letters(at: 1.5)
check("a word appears", !first.isEmpty)

// The same word a moment later, not a new one every frame.
check("it stays the same word while it is up", letters(at: 2.0) == first)

// Gone once its time is up: half a second of fade, four of holding, half of
// fading out again.
check("a word does not stay forever", letters(at: 8).isEmpty)

// And another one along later: the gap is thirty seconds, so the next word is
// up around thirty-five.
check("another word comes along", !letters(at: 36).isEmpty)

var idle = MatrixConfig()
check("nothing configured means nothing to do",
      GridTextDirector(config: idle, now: { moment(12, 0) }).isIdle)
idle.clock = true
check("a clock alone is enough to have something to say",
      !GridTextDirector(config: idle, now: { moment(12, 0) }).isIdle)

// Fades ramp rather than switching on.
var fading = MatrixConfig()
fading.clock = true
fading.clockEvery = 20
fading.clockHold = 5
fading.textFade = 1
let fadingDirector = GridTextDirector(config: fading, now: { moment(12, 0) })
let atStart = lit(fadingDirector.grid(columns: 60, rows: 60, time: 0.5, screenAspect: 1.6,
                                      indexOfCharacter: index), threshold: 0.9)
let atFull = lit(fadingDirector.grid(columns: 60, rows: 60, time: 3, screenAspect: 1.6,
                                     indexOfCharacter: index), threshold: 0.9)
let atRest = lit(fadingDirector.grid(columns: 60, rows: 60, time: 15, screenAspect: 1.6,
                                     indexOfCharacter: index), threshold: 0.9)
check("a periodic clock fades in, holds, and goes away",
      atStart < atFull && atRest == 0,
      "half-faded \(atStart), full \(atFull), gone \(atRest)")

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
