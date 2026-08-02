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
// A space belongs to the word and holds its cell blank. Leaving it to the
// rain — which is what this used to do — puts code falling through the gaps
// between words.
check("a space holds its cell blank rather than leaving it to the rain",
      spaced.cells.filter { $0.letter == GridText.Cell.blank }.count == 1
        && spaced.cells.filter { $0.letter >= 0 && $0.letter != GridText.Cell.blank }.count == 2,
      "\(spaced.cells.filter { $0.letter >= 0 }.count) cells claimed")

var unknown = GridText.Grid(columns: 40, rows: 40)
GridText.letters("A€B", in: &unknown, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fade: 1, indexOfCharacter: index)
check("a character with no glyph is left out, not drawn wrong",
      unknown.cells.filter { $0.letter >= 0 }.count == 2)

// A long phrase used to be placed with its centre so near the edge that half
// of it fell outside the grid, where the cells do not exist — which looked
// like a word failing to appear at all.
let longPhrase = "FOLLOW THE WHITE RABBIT AND SEE HOW DEEP IT GOES"
var config0 = MatrixConfig()
config0.words = longPhrase
config0.wordStyle = "letters"
config0.wordOrientation = "vertical"
config0.wordReveal = "fade"
config0.wordPlacement = "random"
config0.wordEvery = 0
config0.wordHold = 30

var everyPlacementFits = true
for attempt in 0..<40 {
    let d = GridTextDirector(config: config0, now: { Date() })
    let g = d.grid(columns: 60, rows: 60, time: Double(attempt) * 0.1 + 1,
                   screenAspect: 1.6, indexOfCharacter: index)
    let shown = g.cells.filter { $0.letter >= 0 }.count
    // One cell per character, spaces included, in a grid 60 tall: every one
    // of them has to land somewhere that exists.
    if shown != longPhrase.count { everyPlacementFits = false }
}
check("a long vertical phrase is never placed off the edge", everyPlacementFits,
      "some placements lost characters off the grid")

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
// Fixed timings for the schedule checks. Cursor writing takes as long as the
// word is long, which is right for the effect and useless for arithmetic —
// it has its own section below.
wordConfig.wordReveal = "fade"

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

// MARK: - Writing with a cursor

print("")
print("— written by the rain's own cursor —")

// The phrase is no longer written by a cursor this file invents. It waits for
// one of the rain's real drops, and a character lights when a drop is actually
// in its cell. Here the "rain" is supplied by hand, so the behaviour can be
// driven exactly.

var cursorConfig = MatrixConfig()
cursorConfig.words = "WAKE"
cursorConfig.wordStyle = "letters"
cursorConfig.wordOrientation = "vertical"
cursorConfig.wordReveal = "cursor"
cursorConfig.wordPlacement = "centre"
cursorConfig.wordEvery = 0
cursorConfig.wordHold = 4
cursorConfig.textFade = 0.5

let gridSize = 40
let cursorDirector = GridTextDirector(config: cursorConfig, now: { moment(12, 0) })

/// A frame of "rain" with a cursor in exactly one cell.
func rain(cursorAt cell: (column: Int, row: Int)?) -> [Bool] {
    var flags = [Bool](repeating: false, count: gridSize * gridSize)
    if let cell, cell.row >= 0, cell.row < gridSize, cell.column >= 0, cell.column < gridSize {
        flags[cell.row * gridSize + cell.column] = true
    }
    return flags
}

func gridNow(_ t: Double) -> GridText.Grid {
    cursorDirector.grid(columns: gridSize, rows: gridSize, time: t,
                        screenAspect: 1.6, indexOfCharacter: index)
}

// Bring the phrase into being, with no rain at all.
cursorDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
_ = gridNow(0)
check("a phrase waits, unwritten, while no drop comes by",
      lit(gridNow(1)) == 0, "\(lit(gridNow(1))) cells lit")
check("and it is still waiting several seconds later",
      lit(gridNow(6)) == 0)
check("the director says it is mid-write while it waits",
      cursorDirector.isWritingNow)

// Sweep a line of cursors down the whole grid, a row at a time. Sweeping
// rather than aiming at particular cells keeps the test from re-deriving
// `GridText.letters`' placement arithmetic — if it did, the two copies could
// agree with each other and both be wrong.
func rainAcross(row: Int) -> [Bool] {
    var flags = [Bool](repeating: false, count: gridSize * gridSize)
    guard row >= 0, row < gridSize else { return flags }
    for column in 0..<gridSize { flags[row * gridSize + column] = true }
    return flags
}

var t = 6.0
var litAlong: [Int] = []
for row in 0..<gridSize {
    t += 0.05
    cursorDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: t)
    litAlong.append(lit(gridNow(t), threshold: 0.01))
}
check("the phrase writes itself as the drop passes down it",
      litAlong == litAlong.sorted(), "lit along the way: \(litAlong)")
check("every character is up once the drop has passed",
      litAlong.last == 4, "\(litAlong.last ?? -1) of 4")
check("and the phrase is no longer mid-write", !cursorDirector.isWritingNow)

// The exit has three stages: hold, corrupt, go.
//
// Corrupting means each letter stops being a letter and goes back to cycling
// matrix glyphs — `letter == -1` — while keeping the phrase's brightness. The
// word stays visible as a shape while it turns back into code.

func stillCharacters(_ g: GridText.Grid) -> Int {
    g.cells.filter { $0.emphasis > 0.01 && $0.letter >= 0 && $0.letter != GridText.Cell.blank }
        .count
}
func corruptedCells(_ g: GridText.Grid) -> Int {
    g.cells.filter { $0.emphasis > 0.01 && $0.letter == -1 }.count
}

check("it holds as text after being written",
      stillCharacters(gridNow(t + 2)) == 4 && corruptedCells(gridNow(t + 2)) == 0,
      "\(stillCharacters(gridNow(t + 2))) characters, "
        + "\(corruptedCells(gridNow(t + 2))) corrupted")

// wordHold is 4 and wordCorrupt defaults to 2, so somewhere after the hold
// every character has gone back to code while the block is still fully lit.
//
// Scanned from the moment writing ended rather than from a computed instant.
// Each letter corrupts at its own random time, and the hold is measured from
// when the *last* character landed — which is somewhere inside the sweep
// above, not at `t`. Anchoring to `t` made this pass or fail by luck; it took
// a run that failed with the code correct to notice.
let corruptionWindow = (0...240).map { step -> (Int, Int, Int) in
    let g = gridNow(t + Double(step) * 0.05)
    return (stillCharacters(g), corruptedCells(g), lit(g, threshold: 0.9))
}
check("every letter turns back into a matrix glyph",
      corruptionWindow.contains { $0.0 == 0 && $0.1 == 4 },
      "best was \(corruptionWindow.max { $0.1 < $1.1 } ?? (0, 0, 0))")
check("and the phrase is still fully lit while it is corrupt",
      corruptionWindow.contains { $0.0 == 0 && $0.1 == 4 && $0.2 == 4 })

// Corruption is scattered, not a tidy sweep: somewhere in the window the
// phrase is part letters and part code. Read from the same single pass above —
// the director is stateful, so a second scan would be sampling a phrase that
// has already gone.
check("it corrupts a letter at a time rather than all at once",
      corruptionWindow.contains { $0.0 > 0 && $0.1 > 0 },
      "letters/corrupted/lit over the window: \(corruptionWindow)")

// Only then does the block leave, over wordExitFade.
check("it is gone once the fade is over",
      corruptionWindow.last?.2 == 0 && corruptionWindow.last?.0 == 0,
      "ended at \(corruptionWindow.last ?? (0, 0, 0))")

// The other way out: a drop falls through a corrupted phrase and wipes it.
var wipeConfig = cursorConfig
wipeConfig.wordExit = "wiped"
wipeConfig.wordCorrupt = 0.5
// Long enough that the fade can never be what ends it, and long enough that
// the phrase is not retired and replaced underneath the test.
wipeConfig.wordExitFade = 120
let wipeDirector = GridTextDirector(config: wipeConfig, now: { moment(12, 0) })
func wipeGrid(_ time: Double) -> GridText.Grid {
    wipeDirector.grid(columns: gridSize, rows: gridSize, time: time,
                      screenAspect: 1.6, indexOfCharacter: index)
}
var wt = 0.0
for row in 0..<gridSize {
    wt += 0.05
    wipeDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: wt)
    _ = wipeGrid(wt)
}
check("a wiped phrase is written the same way", corruptedCells(wipeGrid(wt)) == 0
        && stillCharacters(wipeGrid(wt)) == 4)

// Hold, corrupt, and then send a drop through it. Stepped until everything has
// corrupted rather than jumping to a computed time, for the same reason.
var corrupt = wt
var fullyCorrupt = false
for _ in 0..<300 {
    corrupt += 0.05
    if corruptedCells(wipeGrid(corrupt)) == 4 { fullyCorrupt = true; break }
}
check("it corrupts before any drop can take it", fullyCorrupt)
check("and a drop passing through it before that leaves it alone",
      { wipeDirector.observe(cursors: rainAcross(row: 0), columns: gridSize, time: wt + 1)
        return lit(wipeGrid(wt + 1), threshold: 0.9) == 4 }())

var wipeTime = corrupt
for row in 0..<gridSize {
    wipeTime += 0.05
    wipeDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: wipeTime)
    _ = wipeGrid(wipeTime)
}
check("a drop through a corrupted phrase wipes it away",
      lit(wipeGrid(wipeTime), threshold: 0.01) == 0,
      "\(lit(wipeGrid(wipeTime), threshold: 0.01)) cells still lit")

// A phrase placed where no rain ever falls must not hold its slot for ever.
var patient = MatrixConfig()
patient.words = "WAKE"
patient.wordStyle = "letters"
patient.wordReveal = "cursor"
patient.wordEvery = 0
let patientDirector = GridTextDirector(config: patient, now: { moment(12, 0) })
patientDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
_ = patientDirector.grid(columns: gridSize, rows: gridSize, time: 0,
                         screenAspect: 1.6, indexOfCharacter: index)
check("a phrase in a dead column gives up its slot eventually",
      { _ = patientDirector.grid(columns: gridSize, rows: gridSize,
                                 time: GridTextDirector.patience + 1,
                                 screenAspect: 1.6, indexOfCharacter: index)
        return !patientDirector.isWritingNow }())

// MARK: - The phrases toggle
//
// Switching phrases off used to mean emptying the list, which threw the
// phrases away. The toggle has to reach every place that consults the list —
// the schedule, the atlas's character set, and the drawing — or it would look
// switched off while still costing work, or worse, still draw.

var toggled = MatrixConfig()
toggled.words = "WAKE UP|FOLLOW THE WHITE RABBIT"
toggled.wordEvery = 0
toggled.wordHold = 3600
toggled.wordReveal = "fade"

let showing = GridTextDirector(config: toggled, now: { moment(12, 0) })
let shown = lit(showing.grid(columns: 60, rows: 60, time: 4, screenAspect: 1.6,
                             indexOfCharacter: index))
check("phrases draw when they are switched on", shown > 0, "\(shown) cells")

toggled.showWords = false
let hidden = GridTextDirector(config: toggled, now: { moment(12, 0) })
check("and nothing at all when switched off",
      lit(hidden.grid(columns: 60, rows: 60, time: 4, screenAspect: 1.6,
                      indexOfCharacter: index)) == 0)
check("the list itself is untouched", toggled.words.contains("WAKE UP"))
check("switched-off phrases are idle work nobody has to do", hidden.isIdle)
check("and their characters stay out of the atlas",
      !hidden.requiredCharacters().contains("W"))

// A clock still works with the phrases off — the toggle is theirs alone.
toggled.clock = true
let clockOnly = GridTextDirector(config: toggled, now: { moment(12, 0) })
check("a clock is unaffected by the phrases being off", !clockOnly.isIdle)

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
