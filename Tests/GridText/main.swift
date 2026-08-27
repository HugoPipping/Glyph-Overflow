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

// The full stop is on the end so the indices before it stay put. The clock's
// own atlas has one, and a date without its separators is not a date.
let alphabet = Array("0123456789: ABCDEFGHIJKLMNOPQRSTUVWXYZ.")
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
config0.messages = longPhrase
config0.messageStyle = "glyphs"
config0.messageOrientation = "vertical"
config0.messageReveal = "fade"
config0.messagePlacement = "random"
config0.messageEvery = 0
config0.messageHold = 30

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
// Numerals only, European order, no leading zeros — a clock made of code has
// no business spelling "Mar", and month names would drag most of the alphabet
// into an atlas that otherwise needs ten digits and two marks.
check("the date is a second, smaller line, in numerals",
      lines.count == 2 && lines[1].scale < 0.6 && lines[1].text == "1.8.2026",
      "got \(lines.map { $0.text })")
check("and the atlas is not asked for month names",
      !director(dated, at: moment(9, 0)).clockCharacters().contains("M")
        || !director(dated, at: moment(9, 0)).clockCharacters().contains("Jan"),
      "\(director(dated, at: moment(9, 0)).clockCharacters())")

// Every digit has to be in the atlas, not just the ones showing now.
let needed = director(seconds, at: moment(9, 8, 7)).requiredCharacters()
check("the message atlas is asked for every digit",
      "0123456789:".allSatisfy { needed.contains($0) })

// MARK: - What is on screen

print("")
print("— what the rain says —")

// Glyph-space text has no fade setting: it lights the instant the drop leaves
// the cell and dies away over the rain's own trail. So the trail has to be read
// out of the rain's numbers rather than guessed at.
var trail = MatrixConfig()
check("the rain's trail comes from the rain's own numbers",
      abs(trail.rainTrailSeconds - 10.0 / 3) < 0.01, "\(trail.rainTrailSeconds)s")
var quicker = trail
quicker.fallSpeed = trail.fallSpeed * 2
check("rain that falls twice as fast fades twice as quickly",
      abs(quicker.rainTrailSeconds - trail.rainTrailSeconds / 2) < 0.01)
var longer = trail
longer.raindropLength = trail.raindropLength * 2
check("a drop twice as long takes twice as long to go",
      abs(longer.rainTrailSeconds - trail.rainTrailSeconds * 2) < 0.01)
var hurried = trail
hurried.animationSpeed = 2
check("and the whole simulation running at double speed halves it",
      abs(hurried.rainTrailSeconds - trail.rainTrailSeconds / 2) < 0.01)

var wordConfig = MatrixConfig()
wordConfig.messages = "WAKE UP|FOLLOW THE RABBIT"
wordConfig.messageStyle = "glyphs"
// A long gap and a short stay, so "shown" and "gone" are far enough apart to
// be told from each other without the schedule being raced.
wordConfig.messageEvery = 30
wordConfig.messageHold = 4
// Glyph-space text fades at the rain's pace, so the rain is what sets it. This
// gives a trail of half a second: raindropLength / (fallSpeed x 0.75).
wordConfig.fallSpeed = 2.0
// Fixed timings for the schedule checks. Cursor writing takes as long as the
// word is long, which is right for the effect and useless for arithmetic —
// it has its own section below.
wordConfig.messageReveal = "fade"

let wordDirector = GridTextDirector(config: wordConfig, now: { moment(12, 0) })
check("both words are offered",
      GridTextDirector.messageList(wordConfig.messages) == ["WAKE UP", "FOLLOW THE RABBIT"])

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

// And another one along later. The gap is a *rate*: the next phrase is due
// thirty seconds after the last one was, not thirty seconds after it finished
// being read. So the second word is up at about thirty-one.
check("another word comes along", !letters(at: 31.5).isEmpty)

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
fading.clockFade = 1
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

// Written the instant the drop leaves the cell. These tests place cursors by
// hand at exact rows, so they pin the delay rather than inheriting whatever
// the default look happens to be — `messageWriteDelay` has a test of its own.
var cursorConfig = MatrixConfig()
cursorConfig.messageWriteDelay = 0
cursorConfig.messages = "WAKE"
cursorConfig.messageStyle = "glyphs"
cursorConfig.messageOrientation = "vertical"
cursorConfig.messageReveal = "cursor"
cursorConfig.messagePlacement = "centre"
// A long gap. The gap timer now starts when the display timer runs out rather
// than when the phrase leaves, so with a gap of zero a second phrase would be
// laid over the first — at the same centred cells — while these checks are
// still reading the first one.
cursorConfig.messageEvery = 600
cursorConfig.messageHold = 4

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

// MARK: - How far behind the drop a letter lands
//
// The drop passes over a cell, the cell goes on cycling as ordinary code for a
// moment, and only then does the letter appear. The delay is what makes the
// rain look like it is leaving the message behind rather than carrying it.

/// The sweep row at which the first character of a phrase lights, for a given
/// delay. Everything else about the two runs is identical.
func firstLitRow(writeDelay: Double) -> Int? {
    var config = cursorConfig
    config.messageWriteDelay = writeDelay
    // The clock writes letters of its own, and this counts letters.
    config.clock = false
    let director = GridTextDirector(config: config, now: { moment(12, 0) })
    director.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
    var time = 6.0
    for row in 0..<gridSize {
        time += 0.05
        director.observe(cursors: rainAcross(row: row), columns: gridSize, time: time)
        // Read the grid with the rain gone. A drop lights every cell it passes
        // over, written or not — legibility, not writing — so counting while
        // the sweep is on the phrase counts the sweep. What survives its
        // leaving is what was actually written.
        time += 0.01
        director.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: time)
        let grid = director.grid(columns: gridSize, rows: gridSize, time: time,
                                 screenAspect: 1.6, indexOfCharacter: index)
        let written = grid.cells.filter {
            $0.emphasis > 0.01 && $0.letter >= 0 && $0.letter != GridText.Cell.blank
        }.count
        if written > 0 { return row }
    }
    return nil
}

let promptRow = firstLitRow(writeDelay: 0)
let patientRow = firstLitRow(writeDelay: 3)
check("with no delay the letter lands as soon as the drop has left the cell",
      promptRow != nil, "never lit")
check("and each cell of delay holds it back by exactly one more row",
      promptRow != nil && patientRow != nil && patientRow! - promptRow! == 3,
      "first lit at \(promptRow.map(String.init) ?? "never") with no delay, "
        + "\(patientRow.map(String.init) ?? "never") with three")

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

// messageHold is 4 and messageCorrupt defaults to 2, so somewhere after the hold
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

// Only then does the block leave, over the rain's own trail time.
check("it is gone once the fade is over",
      corruptionWindow.last?.2 == 0 && corruptionWindow.last?.0 == 0,
      "ended at \(corruptionWindow.last ?? (0, 0, 0))")

// The other way out: a drop falls through a corrupted phrase and wipes it.
var wipeConfig = cursorConfig
wipeConfig.messageExit = "wiped"
wipeConfig.messageCorrupt = 0.5
// The fade follows the rain, so slowing the rain right down is what makes the
// fade long enough that it can never be what ends the phrase — leaving the drop
// as the only thing that can.
wipeConfig.fallSpeed = 0.01
wipeConfig.raindropLength = 1.2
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

// A phrase waits for its rain as long as it takes. There used to be a patience
// timer that gave up the slot after twenty-five seconds; it existed because a
// vertical phrase's column was picked in advance and could be a dead one. The
// column is now whichever drop turns up first, so there is nothing to give up
// on, and a phrase that waited its turn should get it however long that takes.
var patient = MatrixConfig()
patient.messages = "WAKE"
patient.messageStyle = "glyphs"
patient.messageReveal = "cursor"
patient.messageEvery = 0
let patientDirector = GridTextDirector(config: patient, now: { moment(12, 0) })
patientDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
_ = patientDirector.grid(columns: gridSize, rows: gridSize, time: 0,
                         screenAspect: 1.6, indexOfCharacter: index)
check("a phrase with no rain to write it keeps waiting",
      { _ = patientDirector.grid(columns: gridSize, rows: gridSize, time: 600,
                                 screenAspect: 1.6, indexOfCharacter: index)
        return patientDirector.isWritingNow }())

// MARK: - Only where the screen actually reaches
//
// Most of the grid is off screen, and not the part you would guess. The rain is
// drawn on a quad scaled by the aspect ratio, so on a wide screen the quad is
// taller than the viewport and only its middle band is ever sampled — the band
// is *centred*, which means row 0 is exactly as invisible as the last row.
// glyphHeightToWidth narrows it further. Text placed outside it is written
// where nobody can see it.

var bandConfig = MatrixConfig()
bandConfig.messages = "ABCDEFGH"
bandConfig.messageStyle = "glyphs"
bandConfig.messageOrientation = "vertical"
bandConfig.messageReveal = "fade"
bandConfig.messagePlacement = "random"
bandConfig.clock = true
bandConfig.clockStyle = "glyphs"
bandConfig.clockPosition = "bottom"

// A 16:9 screen on a forty-cell grid: rows 7 to 32, centred.
let band = GridText.Visible(firstColumn: 0, lastColumn: 39, firstRow: 7, lastRow: 32)
var lowestRow = 0
var highestRow = 99
for _ in 0..<200 {
    // A fresh director each time, so each one places its phrase afresh.
    let banded = GridTextDirector(config: bandConfig, now: { moment(12, 0) })
    let g = banded.grid(columns: 40, rows: 40, visible: band, time: 1,
                        screenAspect: 1.6, indexOfCharacter: index)
    let rows = g.cells.indices.filter { g.cells[$0].letter >= 0 }.map { $0 / 40 }
    lowestRow = max(lowestRow, rows.max() ?? 0)
    highestRow = min(highestRow, rows.min() ?? 99)
}
check("nothing is placed below the rows the screen shows",
      lowestRow <= band.lastRow, "reached row \(lowestRow), last visible is \(band.lastRow)")
// The half that was missed the first time round: the band does not start at
// row 0, so text can be placed above the screen just as easily as below it.
check("and nothing above them either",
      highestRow >= band.firstRow,
      "reached row \(highestRow), first visible is \(band.firstRow)")

// MARK: - Never starting mid-word
//
// The bug this replaced: any drop crossing a vertical phrase lit the characters
// it happened to pass, so a phrase could appear with its beginning missing and
// stay that way until some later drop filled the gap in. Nothing may be drawn
// until a drop reaches the phrase's first cell, and after that each character
// can only light once the one above it has — which is the same thing as saying
// that one drop, falling, writes the phrase in order.

let midDirector = GridTextDirector(config: cursorConfig, now: { moment(12, 0) })
func midGrid(_ time: Double) -> GridText.Grid {
    midDirector.grid(columns: gridSize, rows: gridSize, time: time,
                     screenAspect: 1.6, indexOfCharacter: index)
}
_ = midGrid(0)

// Centre placement on a forty-row grid puts "WAKE" on rows 19 to 22. Start the
// sweep below the top of it, so every character but the first is passed over.
var mt = 0.0
for row in 21..<gridSize {
    mt += 0.05
    midDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: mt)
    _ = midGrid(mt)
}
check("a drop through the middle of a vertical phrase writes none of it",
      lit(midGrid(mt), threshold: 0.01) == 0,
      "\(lit(midGrid(mt), threshold: 0.01)) cells lit")

for row in 0..<gridSize {
    mt += 0.05
    midDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: mt)
    _ = midGrid(mt)
}
check("and a drop from the top writes all of it",
      lit(midGrid(mt), threshold: 0.01) == 4,
      "\(lit(midGrid(mt), threshold: 0.01)) of 4")

// Placed at random, the column is not chosen in advance either: the phrase goes
// down whichever column the rain reaches first at the height it picked.
var freeConfig = cursorConfig
freeConfig.messagePlacement = "random"
let freeDirector = GridTextDirector(config: freeConfig, now: { moment(12, 0) })
func freeGrid(_ time: Double) -> GridText.Grid {
    freeDirector.grid(columns: gridSize, rows: gridSize, time: time,
                      screenAspect: 1.6, indexOfCharacter: index)
}
_ = freeGrid(0)

// One drop, down column seven, and nothing anywhere else.
var ft = 0.0
var wroteColumns: Set<Int> = []
sweep: for _ in 0..<3 {
    for row in 0..<gridSize {
        ft += 0.05
        freeDirector.observe(cursors: rain(cursorAt: (7, row)), columns: gridSize, time: ft)
        let g = freeGrid(ft)
        let lit = g.cells.indices.filter { g.cells[$0].emphasis > 0.01 }
        if lit.count == 4 {
            wroteColumns = Set(lit.map { $0 % gridSize })
            break sweep
        }
    }
}
check("a vertical phrase placed at random uses whichever column the rain reaches first",
      wroteColumns == [7], "wrote in columns \(wroteColumns.sorted())")

// MARK: - A horizontal phrase is not a block
//
// Its characters wait for a drop down their own column, so they arrive
// separately and raggedly. Two things follow. The display timer cannot start
// until the last of them lands, or a long line would spend its stay
// half-written. And they leave separately too, each fading from the moment it
// corrupts, rather than the whole block going once every character has.

// Written the instant the drop leaves the cell. These tests place cursors by
// hand at exact rows, so they pin the delay rather than inheriting whatever
// the default look happens to be — `messageWriteDelay` has a test of its own.
var rowConfig = MatrixConfig()
rowConfig.messageWriteDelay = 0
rowConfig.messages = "WAKE"
rowConfig.messageStyle = "glyphs"
rowConfig.messageOrientation = "horizontal"
rowConfig.messageReveal = "cursor"
rowConfig.messagePlacement = "centre"
rowConfig.messageEvery = 600
rowConfig.messageHold = 4
rowConfig.messageCorrupt = 1
rowConfig.messageExit = "fade"
// A brisk rain, so the fade it sets the pace for is short enough to scan.
// A trail of one second, so a character part-way through its fade can be
// caught between the one already gone and the one not yet corrupted.
rowConfig.fallSpeed = 1.0

let rowDirector = GridTextDirector(config: rowConfig, now: { moment(12, 0) })
func rowGrid(_ time: Double) -> GridText.Grid {
    rowDirector.grid(columns: gridSize, rows: gridSize, time: time,
                     screenAspect: 1.6, indexOfCharacter: index)
}
_ = rowGrid(0)

// Centred on a forty-column grid, "WAKE" sits in columns 19 to 22 on row 20.
// One column a second, so the arrivals are far apart in time.
var rt = 0.0
for column in [19, 20, 21] {
    rt += 1.0
    rowDirector.observe(cursors: rain(cursorAt: (column, 21)), columns: gridSize, time: rt)
    _ = rowGrid(rt)
}
// Read a moment later than the last arrival: a character ramps up over the
// fade, so at the instant it lands it is not lit yet.
check("a horizontal phrase fills in a column at a time",
      stillCharacters(rowGrid(rt + 0.4)) == 3,
      "\(stillCharacters(rowGrid(rt + 0.4))) of 4")

rt += 1.0
rowDirector.observe(cursors: rain(cursorAt: (22, 21)), columns: gridSize, time: rt)
_ = rowGrid(rt)
check("and is only complete when the last column lands",
      stillCharacters(rowGrid(rt + 0.4)) == 4)

// The hold is four seconds. Had it started with the first character — three
// seconds earlier — the phrase would be corrupting by now.
// Asks that it is still *letters*, not merely that nothing has corrupted:
// a phrase that had already been and gone would read as uncorrupted too.
check("its display timer starts at the last character, not the first",
      stillCharacters(rowGrid(rt + 3.5)) == 4 && corruptedCells(rowGrid(rt + 3.5)) == 0,
      "\(stillCharacters(rowGrid(rt + 3.5))) letters, "
        + "\(corruptedCells(rowGrid(rt + 3.5))) corrupt")
check("and it does corrupt once that timer has run",
      { (0...60).contains { corruptedCells(rowGrid(rt + 4 + Double($0) * 0.05)) > 0 } }())

// How the two directions leave, read straight from the maths rather than from a
// scan: each character's corruption moment is drawn at random, so a scan could
// only ever say "probably".
let exitDirector = GridTextDirector(config: rowConfig, now: { moment(12, 0) })
let staggered: [Double] = [1, 2, 3, 4]
let acrossView = GridTextDirector.ActiveWordView(
    vertical: false, writtenAt: [0, 0, 0, 0], finishedAt: 0,
    corruptAt: staggered, wiped: [Bool](repeating: false, count: 4))
// Corrupt first, and only then leave. A horizontal phrase used to start each
// character fading at the very moment that character turned back into code, so
// corruption and departure were one event and the line read as a quick fade
// rather than as the rain reclaiming it. Half way through the corrupt window
// the whole line should be standing there in full, as code.
let midway = exitDirector.rainWritten(acrossView, time: 2.5)
check("a horizontal phrase stands as code while it is still corrupting",
      midway.fades.allSatisfy { $0 == 1 }
        && midway.corrupted == [true, true, false, false],
      "\(midway.fades) corrupted \(midway.corrupted)")

// And then empties from its beginning, along the line.
let leaving = exitDirector.rainWritten(acrossView, time: 4.8).fades
check("and then empties from its beginning, one character behind the next",
      leaving[0] < leaving[3] && leaving[0] < 1 && leaving.allSatisfy { $0 >= 0 },
      "\(leaving)")
check("and is gone once the fade has run",
      exitDirector.rainWritten(acrossView, time: 60).fades.allSatisfy { $0 == 0 },
      "\(exitDirector.rainWritten(acrossView, time: 60).fades)")

let downView = GridTextDirector.ActiveWordView(
    vertical: true, writtenAt: [0, 0, 0, 0], finishedAt: 0,
    corruptAt: staggered, wiped: [Bool](repeating: false, count: 4))
check("a vertical one waits for all of itself, then leaves as a block",
      exitDirector.rainWritten(downView, time: 2.5).fades.allSatisfy { $0 == 1 },
      "\(exitDirector.rainWritten(downView, time: 2.5).fades)")

// MARK: - A clock the rain writes
//
// In letters style the clock arrives the way a message does — it waits for one
// of the rain's own drops and is written in its wake — and after that it is not
// rewritten: the digits change where they stand. A clock that had to wait for
// rain every minute would spend most of its life telling you nothing.

var vClock = MatrixConfig()
vClock.clock = true
vClock.clockStyle = "glyphs"
vClock.clockOrientation = "vertical"
vClock.clockPosition = "centre"
vClock.clockDate = true
vClock.clockSeconds = true
let vDirector = GridTextDirector(config: vClock, now: { moment(9, 5, 7) })
func vGrid(_ time: Double) -> GridText.Grid {
    vDirector.grid(columns: gridSize, rows: gridSize, time: time,
                   screenAspect: 1.6, indexOfCharacter: index)
}
vDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
_ = vGrid(0)
check("a written clock shows nothing until a drop comes by",
      lit(vGrid(1), threshold: 0.01) == 0, "\(lit(vGrid(1), threshold: 0.01)) cells")

var vt = 1.0
for row in 0..<gridSize {
    vt += 0.05
    vDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: vt)
    _ = vGrid(vt)
}
let written = vGrid(vt)
let claimed = written.cells.indices.filter { written.cells[$0].emphasis > 0.01 }
check("and is written down a single column once one has",
      Set(claimed.map { $0 % gridSize }).count == 1,
      "columns \(Set(claimed.map { $0 % gridSize }).sorted())")
// "09:05:07" and "5.8.2026" with a blank between them: seventeen cells.
check("with the date carried on down the same column below the time",
      claimed.count == 17, "\(claimed.count) cells")
check("every one of them is the clock's, not a message's",
      claimed.allSatisfy { written.cells[$0].fromClock })

// And then it lives a message's life: it stands for its while, corrupts back
// into code a cell at a time, and goes.
let clockLife = (0...500).map { step -> (letters: Int, corrupt: Int, lit: Int) in
    let g = vGrid(vt + Double(step) * 0.05)
    return (stillCharacters(g), corruptedCells(g), lit(g, threshold: 0.01))
}
check("it holds as a clock after being written",
      clockLife.first?.letters ?? 0 > 10, "\(clockLife.first?.letters ?? -1) characters")
check("then goes back to code a cell at a time",
      clockLife.contains { $0.letters > 0 && $0.corrupt > 0 },
      "best mixed frame \(clockLife.max { $0.corrupt < $1.corrupt } ?? (0, 0, 0))")
check("and leaves, the way a message does",
      clockLife.contains { $0.lit == 0 },
      "least lit was \(clockLife.map { $0.lit }.min() ?? -1)")

// Nought is forever. "Stay for no time at all" is not a thing anyone wants
// from a clock, so a written one asked to hold for nothing simply never leaves
// — it is given no moment to corrupt at, which is what a fade and a wipe both
// need. Run it far past where a ten-second stay would have taken it away.
var foreverClock = MatrixConfig()
foreverClock.clock = true
foreverClock.clockStyle = "glyphs"
foreverClock.clockPosition = "centre"
foreverClock.clockHold = 0
let foreverDirector = GridTextDirector(config: foreverClock, now: { moment(9, 5, 7) })
var foreverTime = 0.0
var foreverRow = 0
var everWentDark = false
var litOnce = false
while foreverTime < 120 {
    foreverTime += 0.25
    foreverDirector.observe(cursors: rainAcross(row: foreverRow % gridSize),
                            columns: gridSize, time: foreverTime)
    let g = foreverDirector.grid(columns: gridSize, rows: gridSize, time: foreverTime,
                                 screenAspect: 1.6, indexOfCharacter: index)
    let lit = g.cells.contains { $0.fromClock && $0.emphasis > 0.01 }
    if lit { litOnce = true } else if litOnce { everWentDark = true }
    foreverRow += 1
}
check("a written clock told to hold for nothing never leaves",
      litOnce && !everWentDark)
check("and there is still only the one of it",
      foreverDirector.writtenClockCountForTesting == 1,
      "\(foreverDirector.writtenClockCountForTesting) clocks")

// MARK: - More than one clock at a time
//
// `clockEvery` is a rate, the way `messageEvery` is: a clock becomes due every
// so many seconds whatever became of the last one. It used to be a wait — the
// timer did not start until the previous clock had finished fading — so a long
// stay and a short gap gave you one clock rather than the screenful they ask
// for. Nought is not a rate and never was: it means one clock, always on.

/// Runs a written clock through a sweep of rain and reports what was up at
/// once: the most clocks the director held, and the most distinct columns the
/// clock's own cells occupied in any single frame. Two columns in one frame is
/// two clocks side by side, which a scan of lit cells alone could not tell from
/// one clock that had moved.
let clockBand = GridText.Visible(firstColumn: 0, lastColumn: gridSize - 1,
                                 firstRow: 5, lastRow: 34)

func clockRun(_ c: MatrixConfig, seconds: Double) -> (most: Int, columns: Int, tops: Int) {
    let director = GridTextDirector(config: c, now: { moment(9, 5, 7) })
    var time = 0.0, most = 0, widest = 0, row = 0
    var tops = Set<Int>()
    while time < seconds {
        time += 0.05
        director.observe(cursors: rainAcross(row: row % gridSize),
                         columns: gridSize, time: time)
        // With a visible band, as the renderer hands it: the shader divides the
        // vertical coordinate by `glyphHeightToWidth`, so the screen shows
        // about three quarters of the grid's rows. That ratio is exactly what
        // made the placement margin overflow into "dead centre only", so a test
        // that leaves it out cannot see the bug at all.
        let g = director.grid(columns: gridSize, rows: gridSize, visible: clockBand,
                              time: time, screenAspect: 1.6, indexOfCharacter: index)
        most = max(most, director.writtenClockCountForTesting)
        var columns = Set<Int>()
        // The topmost clock cell in each column, which for a vertical clock is
        // where that clock begins.
        var topOfColumn: [Int: Int] = [:]
        for cell in g.cells.indices
        where g.cells[cell].fromClock && g.cells[cell].emphasis > 0.01 {
            let column = cell % gridSize, line = cell / gridSize
            columns.insert(column)
            topOfColumn[column] = min(topOfColumn[column] ?? line, line)
        }
        widest = max(widest, columns.count)
        tops.formUnion(topOfColumn.values)
        row += 1
    }
    return (most, widest, (tops.max() ?? 0) - (tops.min() ?? 0))
}

var manyClocks = MatrixConfig()
manyClocks.clock = true
manyClocks.clockStyle = "glyphs"
manyClocks.clockOrientation = "vertical"
manyClocks.clockPosition = "random"
manyClocks.clockSeconds = true
manyClocks.clockEvery = 3
manyClocks.clockHold = 40

let crowd = clockRun(manyClocks, seconds: 25)
check("a clock every few seconds gives several clocks at once",
      crowd.most >= 3, "most at once was \(crowd.most)")
check("and they stand in columns of their own, not on top of each other",
      crowd.columns >= 3, "widest frame used \(crowd.columns) columns")
// They were all placed dead centre once, in a neat line across the screen: the
// random placement was given `clockSize` as its margin, which for a written
// clock is past a half, and a margin past a half leaves only the middle.
check("and at heights of their own, not in a line",
      crowd.tops >= 10, "they began within \(crowd.tops) rows of each other")

var oneClock = manyClocks
oneClock.clockEvery = 0
check("nought still means one clock, always on",
      clockRun(oneClock, seconds: 25).most == 1,
      "most at once was \(clockRun(oneClock, seconds: 25).most)")

// A clock whose position is settled in advance has exactly one place to be, so
// asking for another every three seconds cannot mean another on top of it. The
// new one stays due instead, and goes up when the old one has gone.
var pinned = manyClocks
pinned.clockPosition = "centre"
check("one that is pinned in place stays one at a time",
      clockRun(pinned, seconds: 25).most == 1,
      "most at once was \(clockRun(pinned, seconds: 25).most)")

// The signature is what gets the grid rebuilt, and making a clock happens
// during that rebuild. So it has to keep saying "due" while a clock is already
// up — it used to say it only when there was none, which was harmless when
// there could only ever be one and fatal now.
let dueDirector = GridTextDirector(config: manyClocks, now: { moment(9, 5, 7) })
var dueTime = 0.0
for row in 0..<80 {
    dueTime += 0.05
    dueDirector.observe(cursors: rainAcross(row: row % gridSize),
                        columns: gridSize, time: dueTime)
    _ = dueDirector.grid(columns: gridSize, rows: gridSize, time: dueTime,
                         screenAspect: 1.6, indexOfCharacter: index)
}
check("a clock is up to be asked about", dueDirector.writtenClockCountForTesting >= 1,
      "\(dueDirector.writtenClockCountForTesting) clocks")
check("and the signature still says another is due while it stands",
      dueDirector.signature(time: dueTime + 4).contains("c:due"),
      dueDirector.signature(time: dueTime + 4))

// MARK: - Punctuation for a clock written downward
//
// Both of the clock's marks are drawn for a line and are wrong in a column. A
// full stop sits on the baseline, which down a column puts it under the digit
// above rather than between two — 54 of 64 against the digits' own 31.5, which
// the atlas audit measures. A colon's stacked dots are two more things in a
// stack of digits. Unicode keeps a block for this (Vertical Forms, U+FE10–FE1F)
// and its vertical colon lays the dots side by side; these are the same two
// substitutions in the film's own code.

/// Runs a written clock to completion and reports which marks the atlas was
/// asked for. Asking is the observable act: the substitution happens in the
/// layout, and what reaches the atlas is the only evidence of it from outside.
func clockMarks(vertical: Bool, alphabet: [Character]) -> (asked: Set<Character>, lit: Int) {
    var c = MatrixConfig()
    c.clock = true
    c.clockStyle = "glyphs"
    c.clockOrientation = vertical ? "vertical" : "horizontal"
    c.messageWriteDelay = 0
    c.clockPosition = "centre"
    c.clockDate = true
    c.clockSeconds = true
    let director = GridTextDirector(config: c, now: { moment(9, 5, 7) })
    var asked = Set<Character>()
    func ask(_ character: Character) -> Int? {
        asked.insert(character)
        return alphabet.firstIndex(of: character)
    }
    var time = 0.0
    var grid = GridText.Grid(columns: gridSize, rows: gridSize)
    for row in 0..<(gridSize * 3) {
        time += 0.05
        director.observe(cursors: rainAcross(row: row % gridSize),
                         columns: gridSize, time: time)
        grid = director.grid(columns: gridSize, rows: gridSize, time: time,
                             screenAspect: 1.6, indexOfCharacter: ask)
    }
    return (asked, grid.cells.filter { $0.fromClock && $0.emphasis > 0.01 }.count)
}

let wholeAlphabet = Array("0123456789:.·︓ ")
let downward = clockMarks(vertical: true, alphabet: wholeAlphabet)
check("written downward, the clock asks for the vertical marks",
      downward.asked.contains("·") && downward.asked.contains("︓"),
      "asked for \(downward.asked.sorted())")
check("and never for the ones drawn for a line",
      !downward.asked.contains(".") && !downward.asked.contains(":"),
      "asked for \(downward.asked.sorted())")

let along = clockMarks(vertical: false, alphabet: wholeAlphabet)
check("along a line it asks for the marks it always did",
      along.asked.contains(".") && along.asked.contains(":"),
      "asked for \(along.asked.sorted())")
check("and never for the vertical ones",
      !along.asked.contains("·") && !along.asked.contains("︓"),
      "asked for \(along.asked.sorted())")

// One character stands in for one, so nothing downstream shifts: the block is
// the same seventeen cells it was, and every offset into it still lines up.
check("the substitution costs no cells", downward.lit == 17, "\(downward.lit) cells")

// Only the clock's own code atlas is built with the vertical forms. A typeface
// named in `clockFont` will have the middle dot — every Mac font does — and
// almost certainly not the turned colon. Drawing nothing there would leave a
// hole in the middle of the time, so it falls back to the upright one.
let poorAlphabet = Array("0123456789:. ")
let fallback = clockMarks(vertical: true, alphabet: poorAlphabet)
check("a face without the vertical marks still draws a whole clock",
      fallback.lit == 17, "\(fallback.lit) of 17 cells lit")
check("having asked for the vertical form first and settled for the plain one",
      fallback.asked.contains("︓") && fallback.asked.contains(":"),
      "asked for \(fallback.asked.sorted())")

// MARK: - "letters" became "glyphs"

// The style that writes one character per cell is called glyphs now, because
// that is what the rain is made of and what these are. Links and presets
// already saved say the old word, so it has to keep meaning the same thing.
let oldStyle = ConfigParams.build(link: "clockStyle=letters&messageStyle=letters").config
check("a link saying letters still means glyphs",
      oldStyle.clockStyle == "glyphs" && oldStyle.messageStyle == "glyphs",
      "clock \(oldStyle.clockStyle), messages \(oldStyle.messageStyle)")
let newStyle = ConfigParams.build(link: "clockStyle=glyphs&messageStyle=glyphs").config
check("and so does one saying glyphs",
      newStyle.clockStyle == "glyphs" && newStyle.messageStyle == "glyphs",
      "clock \(newStyle.clockStyle), messages \(newStyle.messageStyle)")
check("while shape is left alone",
      ConfigParams.build(link: "clockStyle=shape").config.clockStyle == "shape")

// MARK: - The older spellings still work
//
// This feature was called "words" until it was called messages. Renaming the
// settings would have quietly broken every link and preset already saved, so
// the old names are still accepted and mean exactly what they meant.

let oldLink = "words=WAKE UP&showWords=true&wordStyle=letters&wordEvery=7"
    + "&wordHold=3&wordFont=Helvetica&wordLegibility=0.25&wordOrientation=vertical"
let fromOld = ConfigParams.build(link: oldLink).config
let fromNew = ConfigParams.build(link:
    "messages=WAKE UP&showMessages=true&messageStyle=letters&messageEvery=7"
    + "&messageHold=3&messageFont=Helvetica&messageLegibility=0.25"
    + "&messageOrientation=vertical").config
check("a link written before the rename still says the same thing",
      fromOld.messages == fromNew.messages
        && fromOld.messageStyle == fromNew.messageStyle
        && fromOld.messageEvery == fromNew.messageEvery
        && fromOld.messageHold == fromNew.messageHold
        && fromOld.messageFont == fromNew.messageFont
        && fromOld.messageLegibility == fromNew.messageLegibility
        && fromOld.messageOrientation == fromNew.messageOrientation,
      "old: \(fromOld.messages)/\(fromOld.messageEvery)/\(fromOld.messageFont)")
check("and every old name has a new one to point at",
      ConfigParams.renamed.count == 17, "\(ConfigParams.renamed.count) names")

// A configuration saved before the rename holds *both* spellings the moment
// anything is changed, and one of them has to win. The parameters used to be
// applied in alphabetical order, which put messageCorrupt before wordCorrupt
// and messageLegibility before textLegibility — so the old value overwrote the
// new one every time and the slider snapped back on every drag. It read as a
// frozen control rather than as a link disagreeing with itself.
let contradictory = ConfigParams.build(link:
    "wordCorrupt=2&messageCorrupt=5&textLegibility=0.1&messageLegibility=0.9"
    + "&wordHold=3&messageHold=8").config
check("when both spellings are present the modern one wins",
      contradictory.messageCorrupt == 5 && contradictory.messageLegibility == 0.9
        && contradictory.messageHold == 8,
      "corrupt \(contradictory.messageCorrupt), legibility "
        + "\(contradictory.messageLegibility), hold \(contradictory.messageHold)")

// And changing anything settles the whole set on today's names, so the two
// spellings cannot go on arguing.
let upgraded = ConfigParams.upgrade(ConfigParams.parameters(
    from: "wordCorrupt=2&textLegibility=0.1&wordFont=Impact"))
check("touching the settings upgrades the older names",
      upgraded["wordCorrupt"] == nil && upgraded["textLegibility"] == nil
        && upgraded["messageCorrupt"] == "2" && upgraded["messageFont"] == "Impact",
      "\(upgraded.sorted { $0.key < $1.key })")
check("and a name that meant two things still means both",
      upgraded["clockLegibility"] == "0.1" && upgraded["messageLegibility"] == "0.1")

// MARK: - Spaces are part of the message
//
// A space holds its cell blank, which clears the rain around the words. That
// makes a space at either end of a message meaningful — it is how you stop code
// falling right up against the first letter — so the list is no longer trimmed.

check("a message keeps the spaces around it",
      GridTextDirector.messageList(" WAKE UP ") == [" WAKE UP "],
      "\(GridTextDirector.messageList(" WAKE UP "))")
check("and a line of nothing but spaces is a message like any other",
      GridTextDirector.messageList("A|   |B") == ["A", "   ", "B"],
      "\(GridTextDirector.messageList("A|   |B"))")

var padded = GridText.Grid(columns: 40, rows: 40)
GridText.letters(" A ", in: &padded, placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fade: 1, indexOfCharacter: index)
check("the padding claims its cells rather than being dropped",
      padded.cells.filter { $0.letter == GridText.Cell.blank }.count == 2,
      "\(padded.cells.filter { $0.letter == GridText.Cell.blank }.count) blank cells")

// A space draws nothing, so there is nothing for a drop to reveal. Waiting for
// one before the message counts as complete leaves it apparently finished with
// its display timer refusing to start.
var spacedConfig = rowConfig
spacedConfig.messages = "A B"
let spacedDirector = GridTextDirector(config: spacedConfig, now: { moment(12, 0) })
func spacedGrid(_ time: Double) -> GridText.Grid {
    spacedDirector.grid(columns: gridSize, rows: gridSize, time: time,
                        screenAspect: 1.6, indexOfCharacter: index)
}
_ = spacedGrid(0)
// Centred on forty columns, "A B" sits in columns 19, 20, 21 on row 20 — and
// column 20 is the space. Give the two letters their drops and nothing else.
var st = 0.0
for column in [19, 21] {
    st += 1.0
    spacedDirector.observe(cursors: rain(cursorAt: (column, 21)), columns: gridSize, time: st)
    _ = spacedGrid(st)
}
check("a message is complete once its letters have landed, spaces or no",
      !spacedDirector.isWritingNow)

// ...but a space still waits for its drop before it is *shown*. A space is a
// hole in the rain, so showing one before the drop has passed puts a gap in
// the falling code beside a drop that is still standing there — which reads as
// the rain breaking, not as a phrase being written. Worst at the end of a
// phrase, where a trailing space blanked its own cell under the drop.
let unwrittenSpace = GridTextDirector.ActiveWordView(
    vertical: true,
    writtenAt: [1.0, nil],
    finishedAt: nil,
    corruptAt: [],
    wiped: [],
    spaces: [false, true])
let spacedDirectorView = GridTextDirector(config: spacedConfig, now: { moment(12, 0) })
let spaceFades = spacedDirectorView.rainWritten(unwrittenSpace, time: 2).fades
// And once the phrase corrupts, a space goes back to being rain like every
// other cell. Held blank while the phrase is being read; falling code again
// when it stops being one.
var corruptSpaceGrid = GridText.Grid(columns: 40, rows: 40)
GridText.letters("A B", in: &corruptSpaceGrid,
                 placement: .init(centreColumn: 20, centreRow: 20),
                 vertical: false, fades: [1, 1, 1], cursorAt: nil,
                 corrupted: [true, true, true], indexOfCharacter: index)
check("a corrupted space is given back to the rain, not held blank",
      !corruptSpaceGrid.cells.contains { $0.letter == GridText.Cell.blank },
      "blanks: \(corruptSpaceGrid.cells.filter { $0.letter == GridText.Cell.blank }.count)")
check("and the phrase is all rain glyphs while it corrupts",
      corruptSpaceGrid.cells.filter { $0.emphasis > 0.01 && $0.letter == -1 }.count == 3,
      "code cells: \(corruptSpaceGrid.cells.filter { $0.emphasis > 0.01 && $0.letter == -1 }.count)")

// The message is the whole line, spaces included — so the gaps at its ends
// have to arrive, and a phrase finishes as soon as its *letters* land. The
// trailing space is always the one still under the drop at that moment, so it
// is settled afterwards: once the drop has moved off it, never while it is
// standing there.
var trailingConfig = cursorConfig
trailingConfig.messages = "AB "
let trailingDirector = GridTextDirector(config: trailingConfig, now: { moment(12, 0) })
trailingDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: 0)
var tt = 6.0
for row in 0..<gridSize {
    tt += 0.05
    trailingDirector.observe(cursors: rainAcross(row: row), columns: gridSize, time: tt)
    _ = trailingDirector.grid(columns: gridSize, rows: gridSize, time: tt,
                              screenAspect: 1.6, indexOfCharacter: index)
}
// The sweep has gone; nothing is standing on the trailing space now.
tt += 0.05
trailingDirector.observe(cursors: rain(cursorAt: nil), columns: gridSize, time: tt)
let settled = trailingDirector.grid(columns: gridSize, rows: gridSize, time: tt,
                                    screenAspect: 1.6, indexOfCharacter: index)
check("a trailing space clears its cell once the drop has left it",
      settled.cells.contains { $0.emphasis > 0.01 && $0.letter == GridText.Cell.blank },
      "no blank cell in a phrase that ends in a space")

check("a space no drop has reached yet shows nothing",
      spaceFades.count == 2 && spaceFades[0] == 1 && spaceFades[1] == 0,
      "showing \(spaceFades)")

// MARK: - Two at once, but never in the same place
//
// The gap runs from the end of a message's stay, so the next one can be looking
// for somewhere to go while the last is still corrupting and fading. Two at
// once is fine; two in the same cells is not.

// Written the instant the drop leaves the cell. These tests place cursors by
// hand at exact rows, so they pin the delay rather than inheriting whatever
// the default look happens to be — `messageWriteDelay` has a test of its own.
var crowdConfig = MatrixConfig()
crowdConfig.messageWriteDelay = 0
crowdConfig.messages = "AAAA|BBBB|CCCC"
crowdConfig.messageStyle = "glyphs"
crowdConfig.messageOrientation = "horizontal"
crowdConfig.messageReveal = "fade"
crowdConfig.messagePlacement = "centre"
crowdConfig.messageEvery = 0
crowdConfig.messageHold = 1
let crowdDirector = GridTextDirector(config: crowdConfig, now: { moment(12, 0) })
var everSharedACell = false
for step in 0...400 {
    let t = Double(step) / 20
    let g = crowdDirector.grid(columns: gridSize, rows: gridSize, time: t,
                               screenAspect: 1.6, indexOfCharacter: index)
    // Centre placement has exactly one spot, so a second message can only be
    // started once the first has gone. Any frame with more than one message
    // worth of cells means one was laid over the other.
    if g.cells.filter({ $0.letter >= 0 }).count > 4 { everSharedACell = true }
}
check("a new message waits rather than being laid over the last",
      !everSharedACell)

// MARK: - Which phrase comes next
//
// In turn by default: a list is written in an order, and reading it in that
// order is usually what was meant by writing it that way.

var orderConfig = MatrixConfig()
orderConfig.messages = "ONE|THREE"
orderConfig.messageStyle = "glyphs"
orderConfig.messageReveal = "fade"
orderConfig.messageEvery = 10
orderConfig.messageHold = 2
orderConfig.fallSpeed = 2.0
let orderDirector = GridTextDirector(config: orderConfig, now: { moment(12, 0) })
func orderLength(_ time: Double) -> Int {
    orderDirector.grid(columns: 60, rows: 60, time: time, screenAspect: 1.6,
                       indexOfCharacter: index)
        .cells.filter { $0.letter >= 0 }.count
}
// Due at 0, and every ten seconds after that, whatever became of the one
// before — the gap is a rate rather than a wait. So the second is up at ten and
// the third at twenty, each staying two and a half seconds.
let order = [orderLength(1), orderLength(11), orderLength(21)]
check("phrases take turns down the list, and start again at the top",
      order == [3, 5, 3], "lengths \(order)")

var shuffled = orderConfig
shuffled.messageOrder = "random"
check("random order is an option", shuffled.messageOrder == "random")

// The renderer only rebuilds the grid when `signature` changes, so anything the
// schedule has to do — retiring a phrase that has gone, starting the next one —
// has to be visible there or grid() is never called to do it. Driven here the
// way the renderer drives it: ask the signature every frame, and only build the
// grid when the answer is different.
// Cursor reveal, because that is the path at risk: a phrase written by the rain
// keeps a term in the signature whether it is drawn or not, so a phrase that
// has faded away but not yet been retired can hold the signature still — and a
// still signature means grid() is never called to retire it.
var pumpConfig = MatrixConfig()
pumpConfig.messages = "ONE|THREE"
pumpConfig.messageStyle = "glyphs"
pumpConfig.messageOrientation = "vertical"
pumpConfig.messageReveal = "cursor"
// Random, not centre: every centred vertical phrase wants the same column, so
// only one can ever be up at a time and the interval could not be observed as a
// rate however it behaved.
pumpConfig.messagePlacement = "random"
pumpConfig.messageEvery = 3
pumpConfig.messageHold = 2
pumpConfig.messageCorrupt = 1
pumpConfig.fallSpeed = 2.0
let pumpDirector = GridTextDirector(config: pumpConfig, now: { moment(12, 0) })
var lastSignature = ""
var appearances = 0
var wasUp = false
for step in 0...3600 {
    let t = Double(step) / 60
    // A line of drops falling steadily down the grid, over and over, so there
    // is always rain along to write the next phrase.
    pumpDirector.observe(cursors: rainAcross(row: (step / 2) % gridSize),
                         columns: gridSize, time: t)
    let signature = pumpDirector.signature(time: t)
    guard signature != lastSignature else { continue }
    lastSignature = signature
    let g = pumpDirector.grid(columns: gridSize, rows: gridSize, time: t,
                              screenAspect: 1.6, indexOfCharacter: index)
    _ = g
}
// Counting how many times *something* was up no longer measures the schedule:
// phrases overlap now, so "any phrase up" simply stays true and the count is
// one however many appeared. Turns taken is the thing being asked about.
appearances = pumpDirector.phrasesStartedForTesting
_ = wasUp
// A minute, and a phrase every seven seconds by the clock rather than seven
// seconds after the last one was read. A schedule that stalled on the first one
// would show exactly one appearance.
check("the schedule keeps going when only the signature drives it",
      appearances >= 5, "\(appearances) phrases in a minute")

// MARK: - The phrases toggle
//
// Switching phrases off used to mean emptying the list, which threw the
// phrases away. The toggle has to reach every place that consults the list —
// the schedule, the atlas's character set, and the drawing — or it would look
// switched off while still costing work, or worse, still draw.

var toggled = MatrixConfig()
toggled.messages = "WAKE UP|FOLLOW THE WHITE RABBIT"
toggled.messageEvery = 0
toggled.messageHold = 3600
toggled.messageReveal = "fade"

let showing = GridTextDirector(config: toggled, now: { moment(12, 0) })
let shown = lit(showing.grid(columns: 60, rows: 60, time: 4, screenAspect: 1.6,
                             indexOfCharacter: index))
check("phrases draw when they are switched on", shown > 0, "\(shown) cells")

toggled.showMessages = false
let hidden = GridTextDirector(config: toggled, now: { moment(12, 0) })
check("and nothing at all when switched off",
      lit(hidden.grid(columns: 60, rows: 60, time: 4, screenAspect: 1.6,
                      indexOfCharacter: index)) == 0)
check("the list itself is untouched", toggled.messages.contains("WAKE UP"))
check("switched-off phrases are idle work nobody has to do", hidden.isIdle)
check("and their characters stay out of the atlas",
      !hidden.requiredCharacters().contains("W"))

// A clock still works with the phrases off — the toggle is theirs alone.
toggled.clock = true
let clockOnly = GridTextDirector(config: toggled, now: { moment(12, 0) })
check("a clock is unaffected by the phrases being off", !clockOnly.isIdle)

// MARK: - Text in the corridor
//
// In volumetric mode a column's distance and its vertical offset are both
// functions of the column alone, so a phrase spanning columns is scattered
// across distances — doubled letters and missing ones. A phrase down one column
// holds together, which is why volumetric folds text to vertical letters, and
// why the column it lands in *is* how far away it reads.

print("")
print("— text in the corridor —")

var corridor = MatrixConfig()
corridor.volumetric = true
corridor.clockStyle = "shape"
corridor.messageStyle = "shape"
corridor.clockOrientation = "horizontal"
corridor.messageOrientation = "horizontal"

let folded = ConfigParams.build([
    "volumetric": "true", "clockStyle": "shape", "messageStyle": "shape",
    "clockOrientation": "horizontal", "messageOrientation": "horizontal",
]).config
check("3D folds both styles to letters",
      folded.clockStyle == "glyphs" && folded.messageStyle == "glyphs",
      "clock \(folded.clockStyle), messages \(folded.messageStyle)")
check("and both directions to vertical",
      folded.clockOrientation == "vertical" && folded.messageOrientation == "vertical",
      "clock \(folded.clockOrientation), messages \(folded.messageOrientation)")

let flat = ConfigParams.build([
    "clockStyle": "shape", "messageStyle": "shape",
    "clockOrientation": "horizontal", "messageOrientation": "horizontal",
]).config
check("while flat rain keeps what was asked for",
      flat.clockStyle == "shape" && flat.messageOrientation == "horizontal")

// The hash has to agree with the shader's about which column sits where, or the
// band is measured against a corridor nobody is looking at. Same constants,
// same single precision, worked out independently here.
func shaderRandom(_ x: Float, _ y: Float) -> Float {
    let dt = x * Float(12.9898) + y * Float(78.233)
    let sn = fmod(dt, Float.pi)
    let v = sin(sn) * Float(43758.5453)
    return v - v.rounded(.down)
}
let hashAgrees = (0..<400).allSatisfy { column in
    abs(GridTextDirector.randomFloat(Float(column), 0) - shaderRandom(Float(column), 0)) < 1e-6
}
check("the column hash agrees with the shader's", hashAgrees)

var banded = MatrixConfig()
banded.volumetric = true
banded.animationSpeed = 1
banded.forwardSpeed = 0.25
banded.volumetricTextDepth = 0.8
banded.volumetricTextDepthSpread = 0.05
let director = GridTextDirector(config: banded, now: { moment(12, 0) })

let inBand = (0..<400).filter { director.depthAllows(column: $0, at: 3) }
check("some columns qualify and most do not",
      !inBand.isEmpty && inBand.count < 400 / 4,
      "\(inBand.count) of 400 within 0.05 of 0.8")
check("every column that qualifies really is near the asked-for distance",
      inBand.allSatisfy { column in
          let gap = abs(director.columnDepth(column, at: 3) - 0.8)
          return min(gap, 1 - gap) <= 0.05 + 1e-9
      })

// The corridor wraps, so a column just past the end is near the start, not a
// whole corridor away.
var wrapped = banded
wrapped.volumetricTextDepth = 0.99
wrapped.volumetricTextDepthSpread = 0.05
let wrapping = GridTextDirector(config: wrapped, now: { moment(12, 0) })
let nearZero = (0..<400).first { wrapping.columnDepth($0, at: 3) < 0.03 }
check("distance is measured the way the corridor wraps",
      nearZero.map { wrapping.depthAllows(column: $0, at: 3) } ?? false,
      "no column landed just past the far end to test with")

// Flat rain has one plane, so no column is ever refused for being too far.
var flatRain = banded
flatRain.volumetric = false
let flatDirector = GridTextDirector(config: flatRain, now: { moment(12, 0) })
check("flat rain never refuses a column",
      (0..<400).allSatisfy { flatDirector.depthAllows(column: $0, at: 3) })

// The point of the band is not that the arithmetic is right but that the column
// a phrase actually lands in is inside it. Driven with rain everywhere, so the
// only thing deciding the column is the distance.
var corridorText = MatrixConfig()
corridorText.volumetric = true
corridorText.animationSpeed = 1
corridorText.forwardSpeed = 0.25
corridorText.messages = "WAKEUP"
corridorText.showMessages = true
corridorText.messageStyle = "glyphs"
corridorText.messageOrientation = "vertical"
corridorText.messagePlacement = "random"
corridorText.messageEvery = 0
corridorText.messageHold = 300
corridorText.volumetricTextDepth = 0.4
corridorText.volumetricTextDepthSpread = 0.05

let corridorColumns = 200
var landedInBand = 0
var landedAtAll = 0
for trial in 0..<8 {
    let d = GridTextDirector(config: corridorText, now: { moment(12, 0) })
    let everywhere = [Bool](repeating: true, count: corridorColumns * corridorColumns)
    var t = Double(trial) * 0.01
    for _ in 0..<40 {
        t += 0.05
        d.observe(cursors: everywhere, columns: corridorColumns, time: t)
        _ = d.grid(columns: corridorColumns, rows: corridorColumns, time: t,
                   screenAspect: 1.6, indexOfCharacter: index)
        if let column = d.anchoredColumnForTesting {
            landedAtAll += 1
            let gap = abs(d.columnDepth(column, at: t) - corridorText.volumetricTextDepth)
            if min(gap, 1 - gap) <= corridorText.volumetricTextDepthSpread + 0.01 {
                landedInBand += 1
            }
            break
        }
    }
}
check("a phrase lands in the corridor at all", landedAtAll > 0,
      "never anchored in 8 tries")
check("and every phrase lands within the distance it was told to",
      landedAtAll > 0 && landedInBand == landedAtAll,
      "\(landedInBand) of \(landedAtAll) inside the band")

// A phrase that can never find a column used to stop every phrase after it,
// for ever: the schedule waits for nothing to be "still arriving", and a phrase
// that has not anchored is still arriving. Reported as text appearing more and
// more rarely and then not at all.
var stuck = MatrixConfig()
stuck.messages = "WAKEUP|FOLLOWME"
stuck.showMessages = true
stuck.messageStyle = "glyphs"
stuck.messageOrientation = "vertical"
stuck.messagePlacement = "random"
stuck.messageEvery = 0
stuck.messageHold = 5

let side = 40
let stubborn = GridTextDirector(config: stuck, now: { moment(12, 0) })
let noRain = [Bool](repeating: false, count: side * side)
let allRain = [Bool](repeating: true, count: side * side)

// Twice the patience with nothing to write on.
var stubbornT = 0.0
while stubbornT < GridTextDirector.anchorPatience * 2 {
    stubbornT += 0.5
    stubborn.observe(cursors: noRain, columns: side, time: stubbornT)
    _ = stubborn.grid(columns: side, rows: side, time: stubbornT,
                      screenAspect: 1.6, indexOfCharacter: index)
}
check("nothing is written while no drop ever comes",
      lit(stubborn.grid(columns: side, rows: side, time: stubbornT,
                        screenAspect: 1.6, indexOfCharacter: index)) == 0)

// Now the rain arrives. A phrase must still be able to start — which it cannot
// if a phrase that gave up long ago is still holding the queue.
var wrote = 0
for _ in 0..<40 {
    stubbornT += 0.2
    stubborn.observe(cursors: allRain, columns: side, time: stubbornT)
    wrote = lit(stubborn.grid(columns: side, rows: side, time: stubbornT,
                              screenAspect: 1.6, indexOfCharacter: index))
    if wrote > 0 { break }
}
check("and a phrase still starts once it does", wrote > 0,
      "nothing was written after \(Int(GridTextDirector.anchorPatience * 2))s of waiting")

// The discriminating case: a phrase that can *never* anchor, however long it
// waits. A distance band nothing satisfies is the way to build one. What
// matters is not what it draws — nothing, either way — but whether the next
// phrase ever gets its turn, which it cannot while a phrase that has not
// anchored is still counted as arriving.
var impossible = stuck
impossible.volumetric = true
impossible.animationSpeed = 0
impossible.forwardSpeed = 0
impossible.volumetricTextDepth = 0.5
impossible.volumetricTextDepthSpread = 0.0001

let blocked = GridTextDirector(config: impossible, now: { moment(12, 0) })
var blockedT = 0.0
while blockedT < GridTextDirector.anchorPatience * 3.5 {
    blockedT += 0.25
    blocked.observe(cursors: allRain, columns: side, time: blockedT)
    _ = blocked.grid(columns: side, rows: side, time: blockedT,
                     screenAspect: 1.6, indexOfCharacter: index)
}
check("a phrase that can never anchor lets the next one have its turn",
      blocked.phrasesStartedForTesting >= 3,
      "only \(blocked.phrasesStartedForTesting) phrase(s) ever started in "
      + "\(Int(GridTextDirector.anchorPatience * 3.5))s")

// —— the corridor, and whether the settings are felt ——
//
// The complaint these answer is that the distance sliders "don't seem to do
// much, if anything". So the assertions are about the *distribution* of a few
// hundred landings, not about any one of them: a setting that moves nothing
// measurable is a setting that does nothing.

/// Rain that is neither everywhere nor in one place: about a ninth of the
/// cells, in a pattern with no relation to the column hash the corridor uses,
/// so cursor availability cannot quietly stand in for distance.
func scatteredRain(columns: Int, rows: Int) -> [Bool] {
    (0..<(columns * rows)).map { ($0 / columns * 31 + $0 % columns * 17) % 11 == 0 }
}

/// Drive a corridor until it has placed a good number of phrases, and report
/// where each of them went.
func corridorLandings(_ config: MatrixConfig, columns: Int = 120, rows: Int = 120,
                      frames: Int = 2700) -> (director: GridTextDirector,
                                             landings: [GridTextDirector.Landing]) {
    let d = GridTextDirector(config: config, now: { moment(12, 0) })
    let rain = scatteredRain(columns: columns, rows: rows)
    var t = 0.0
    for _ in 0..<frames {
        t += 1.0 / 30
        d.observe(cursors: rain, columns: columns, time: t)
        _ = d.grid(columns: columns, rows: rows, time: t,
                   screenAspect: 1.6, indexOfCharacter: index)
    }
    return (d, d.landingsForTesting)
}

var corridorRun = MatrixConfig()
corridorRun.volumetric = true
corridorRun.animationSpeed = 1
corridorRun.forwardSpeed = 0.25
corridorRun.messages = "WAKE UP NEO"
corridorRun.showMessages = true
corridorRun.messageStyle = "glyphs"
corridorRun.messageOrientation = "vertical"
corridorRun.messagePlacement = "random"
corridorRun.messageEvery = 1
corridorRun.messageHold = 0.5
corridorRun.messageCorrupt = 0.2
corridorRun.volumetricTextDepthSpread = 0.2

func meanDepth(_ run: (director: GridTextDirector, landings: [GridTextDirector.Landing]))
    -> Double {
    guard !run.landings.isEmpty else { return .nan }
    return run.landings.reduce(0.0) {
        $0 + run.director.columnDepth($1.column, at: $1.at)
    } / Double(run.landings.count)
}
func meanAcross(_ run: (director: GridTextDirector, landings: [GridTextDirector.Landing]))
    -> Double {
    guard !run.landings.isEmpty else { return .nan }
    return run.landings.reduce(0.0) {
        $0 + abs(run.director.screenX($1.column, at: $1.at))
    } / Double(run.landings.count)
}

var nearAsked = corridorRun
nearAsked.volumetricTextDepth = 0.75
var farAsked = corridorRun
farAsked.volumetricTextDepth = 0.25

let nearRun = corridorLandings(nearAsked)
let farRun = corridorLandings(farAsked)
check("phrases land in the corridor often enough to measure",
      nearRun.landings.count >= 30 && farRun.landings.count >= 30,
      "only \(nearRun.landings.count) near and \(farRun.landings.count) far in 30s")

let nearMean = meanDepth(nearRun), farMean = meanDepth(farRun)
check("the distance asked for is the distance got",
      nearMean - farMean >= 0.3,
      String(format: "asked 0.25 and 0.75, got %.2f and %.2f", farMean, nearMean))
check("and each sits near what was asked, not merely inside the band",
      abs(nearMean - 0.75) <= 0.12 && abs(farMean - 0.25) <= 0.12,
      String(format: "%.2f against 0.25, %.2f against 0.75", farMean, nearMean))

// The mean alone would not catch a missing falloff: a flat distribution inside
// a fence centred on the target has the target for its mean too. What the
// falloff buys is *concentration*, so that is what is measured. Spread evenly
// across a band of half-width s the deviation would be s/sqrt(3), or 0.577s;
// weighted by 1 - g^2 it is s/sqrt(5), or 0.447s.
func depthDeviation(_ run: (director: GridTextDirector,
                            landings: [GridTextDirector.Landing]),
                    about centre: Double) -> Double {
    guard run.landings.count > 1 else { return .nan }
    let squares = run.landings.reduce(0.0) {
        let gap = run.director.columnDepth($1.column, at: $1.at) - centre
        return $0 + gap * gap
    }
    return (squares / Double(run.landings.count)).squareRoot()
}
let evenly = 0.577 * nearAsked.volumetricTextDepthSpread
let spread = max(depthDeviation(nearRun, about: 0.75),
                 depthDeviation(farRun, about: 0.25))
check("and gathers about it rather than filling the band evenly",
      spread <= evenly * 0.87,
      String(format: "%.3f from the asked-for distance, against %.3f spread evenly",
             spread, evenly))

var pulled = corridorRun
pulled.volumetricTextDepth = 0.6
pulled.volumetricTextCentreBias = 3
var even = pulled
even.volumetricTextCentreBias = 0

let pulledRun = corridorLandings(pulled)
let evenRun = corridorLandings(even)
let pulledAcross = meanAcross(pulledRun), evenAcross = meanAcross(evenRun)
check("pulling toward the middle moves them there",
      pulledAcross <= evenAcross * 0.7,
      String(format: "%.3f from the middle at full pull against %.3f at none",
             pulledAcross, evenAcross))

// The nearer a column, the sharper the pull is meant to be.
//
// Pooled over three runs. One run's landings gave two means a few thousandths
// apart — 0.136 against 0.133 — and a check with no margin between two noisy
// estimates is a coin flip that happens to have been landing the right way up.
// The effect is real; the estimate of it was not good enough to assert on.
let sortedByDepth = ([pulledRun] + (0..<2).map { _ in corridorLandings(pulled) })
    .flatMap { run in
        run.landings.map {
            (depth: run.director.columnDepth($0.column, at: $0.at),
             across: abs(run.director.screenX($0.column, at: $0.at)))
        }
    }
let nearHalf = sortedByDepth.filter { $0.depth > 0.6 }
let farHalf = sortedByDepth.filter { $0.depth < 0.6 }
if nearHalf.count >= 8, farHalf.count >= 8 {
    let nearAcross = nearHalf.reduce(0.0) { $0 + $1.across } / Double(nearHalf.count)
    let farAcross = farHalf.reduce(0.0) { $0 + $1.across } / Double(farHalf.count)
    check("and pulls harder the nearer the phrase is", nearAcross < farAcross,
          String(format: "%.3f near against %.3f far", nearAcross, farAcross))
} else {
    check("and pulls harder the nearer the phrase is", false,
          "not enough on both sides of the corridor to compare")
}

// And that it bites at the far end at all, which for a long time it did not.
//
// The corridor converges, so the outermost *far* column sits a few hundredths
// from the middle of the screen. Scored against the screen's edge that is
// indistinguishable from dead centre, every far column came out equally good,
// and the slider moved nothing across the half of the corridor holding most of
// the columns. Scored against how far out a column at that depth can get, it
// discriminates there as well as anywhere.
//
// Measured as a share of the reachable spread, therefore, not in screen
// widths: in screen widths the far end barely moves however hard it is pulled.
// And that it still bites when the corridor is much narrower than the screen.
//
// The score used to divide how far out a column sits by the 0.9 screen margin,
// whatever its depth. But the corridor converges: at the far end the outermost
// column of it reaches only `1 / glyphHeightToWidth / aspect` across, and past
// that there is nothing to be more off-centre than. At the default proportions
// that is 0.63 against 0.9 — the pull was about a fifth weaker out there than
// asked for, which is wrong but hard to see. With narrow glyphs the corridor
// is narrower still and it stops working altogether, which is what this holds
// it to: at three to one the far spread is 0.21 of the half-screen, so every
// column scored under a tenth of the way out and the slider moved nothing.
var narrowPulled = corridorRun
narrowPulled.glyphHeightToWidth = 3
narrowPulled.volumetricTextDepth = 0.15
narrowPulled.volumetricTextDepthSpread = 0.12
narrowPulled.volumetricTextCentreBias = 3
var narrowEven = narrowPulled
narrowEven.volumetricTextCentreBias = 0
let narrowPulledAcross = meanAcross(corridorLandings(narrowPulled))
let narrowEvenAcross = meanAcross(corridorLandings(narrowEven))
check("and goes on pulling when the corridor is narrower than the screen",
      narrowPulledAcross <= narrowEvenAcross * 0.7,
      String(format: "%.4f from the middle at full pull against %.4f at none",
             narrowPulledAcross, narrowEvenAcross))

// The bound itself. Recomputed here from the projection rather than asked of
// the code under test — the whole point is that the two agree.
func offScreen(_ run: (director: GridTextDirector, landings: [GridTextDirector.Landing]),
               rows: Int, aspect: Double, columns: Int) -> Int {
    run.landings.filter { landing in
        let depth = run.director.columnDepth(landing.column, at: landing.at)
        let distance = max(1 - depth, 0.02)
        let across = (Double(landing.column) + 0.5) / Double(columns) - 0.5
        let jitter = Double(GridTextDirector.randomFloat(Float(landing.column), 1))
        func down(_ row: Int) -> Double {
            (1 - 2 * ((Double(row) + 0.5 + jitter) / Double(rows))) / distance
        }
        return abs(across * 2 / (aspect * distance)) > 0.9
            || abs(down(landing.topRow)) > 0.9
            || abs(down(landing.topRow + landing.cells - 1)) > 0.9
    }.count
}
check("every phrase lands wholly on screen",
      offScreen(pulledRun, rows: 120, aspect: 1.6, columns: 120) == 0,
      "\(offScreen(pulledRun, rows: 120, aspect: 1.6, columns: 120)) of "
      + "\(pulledRun.landings.count) had a cell outside the frame")

// Asking for a distance a long phrase cannot occupy used to mean it never
// anchored at all, which from the front is exactly what a dead slider looks
// like. It should come as near as it can instead.
var tooNear = corridorRun
tooNear.messages = "WAKE UP NEO, THE MATRIX HAS YOU"
tooNear.volumetricTextDepth = 0.95
tooNear.volumetricTextDepthSpread = 0.05
let clamped = corridorLandings(tooNear, columns: 80, rows: 80)
let ceiling = 1 - Double(tooNear.messages.count) / (0.9 * 80)
check("a distance no phrase of that length could reach still places it",
      clamped.landings.count >= 10,
      "only \(clamped.landings.count) landed when asking for 0.95")
check("and it lands as near as it can rather than nearer",
      clamped.landings.allSatisfy {
          clamped.director.columnDepth($0.column, at: $0.at) <= ceiling + 0.02
      },
      String(format: "something got past the %.2f a %d-cell phrase can reach",
             ceiling, tooNear.messages.count))

// At 400 columns a glyph is a two-hundredth of the screen at the far end, so
// the floor bites hard — and must give way rather than leave nothing.
var crowded = corridorRun
crowded.volumetricTextDepth = 0.2
crowded.volumetricTextDepthSpread = 0.05
crowded.volumetricTextMinGlyph = 0.04
let squeezed = corridorLandings(crowded, columns: 200, rows: 200, frames: 600)
check("the smallest-glyph floor gives way rather than leave a phrase nowhere",
      squeezed.landings.count >= 10,
      "only \(squeezed.landings.count) landed with the floor above anything reachable")

// The pick itself. Equal weights must come out even — that is the case the
// corridor relies on for flat rain, where it replaced a plain random choice.
var tally = [0, 0, 0]
let weights = [1.0, 2.0, 7.0]
for _ in 0..<60_000 {
    var pick = GridTextDirector.WeightedPick()
    for (index, weight) in weights.enumerated() { pick.offer(index, weight: weight) }
    if let chosen = pick.chosen { tally[chosen] += 1 }
}
let total = Double(tally.reduce(0, +))
let wanted = weights.map { $0 / weights.reduce(0, +) }
let worst = (0..<3).map { abs(Double(tally[$0]) / total - wanted[$0]) }.max() ?? 1
check("the weighted pick picks in proportion to the weights", worst < 0.015,
      String(format: "worst share was off by %.3f", worst))

// MARK: - A message never lands on the clock
//
// The clock the rain writes is a row of cells like any other text, and the
// phrases used to be told nothing about it. With a horizontal clock and few
// columns the clock spans most of the width, so a vertical message crossed it
// almost every time — and the crossing is not a near miss, it is the message
// taking the cells and the time losing digits out of the middle of itself.
//
// Two directors, the same rain and the same moment: one with messages and one
// without. The clock is centred, so where it lands is not a matter of chance
// and the clock-only run says exactly which cells it wanted.

var crossing = MatrixConfig()
crossing.clock = true
crossing.clockStyle = "glyphs"
crossing.clockOrientation = "horizontal"
crossing.clockPosition = "centre"
crossing.clockSeconds = true
crossing.messageStyle = "glyphs"
crossing.messageOrientation = "vertical"
crossing.messagePlacement = "random"
crossing.messageEvery = 0.4
crossing.messageHold = 2

var clockNoWords = crossing
clockNoWords.messages = ""
crossing.messages = "WAKE UP|NEO|FOLLOW"

/// Every cell the run ever lit, split by who lit it.
///
/// Eighteen columns, which is the case being described: "09:05:07" is eight
/// cells of it, so the clock lies across nearly half the screen and a column
/// picked at random has a good chance of running into it.
let fewColumns = 18

func crossingRun(_ c: MatrixConfig) -> (clock: Set<Int>, words: Set<Int>) {
    let director = GridTextDirector(config: c, now: { moment(9, 5, 7) })
    var clockCells: Set<Int> = [], wordCells: Set<Int> = []
    var time = 0.0, row = 0
    while time < 60 {
        time += 0.05
        var drops = [Bool](repeating: false, count: fewColumns * fewColumns)
        let line = row % fewColumns
        for column in 0..<fewColumns { drops[line * fewColumns + column] = true }
        director.observe(cursors: drops, columns: fewColumns, time: time)
        let g = director.grid(columns: fewColumns, rows: fewColumns, time: time,
                              screenAspect: 1.6, indexOfCharacter: index)
        for cell in g.cells.indices where g.cells[cell].emphasis > 0.01 {
            if g.cells[cell].fromClock { clockCells.insert(cell) }
            else if g.cells[cell].letter >= 0 { wordCells.insert(cell) }
        }
        row += 1
    }
    return (clockCells, wordCells)
}

let clockAlone = crossingRun(clockNoWords).clock
let together = crossingRun(crossing)
check("the clock-only run wrote a clock to compare against",
      clockAlone.count >= 6, "\(clockAlone.count) cells")
check("and the run with messages wrote messages",
      together.words.count >= 6, "\(together.words.count) cells")
check("no message ever took a cell the clock wanted",
      together.words.isDisjoint(with: clockAlone),
      "\(together.words.intersection(clockAlone).count) cells shared")

// The escape hatch, and the reason it is there: centre both and there is one
// placement, the clock is on it, and refusing would mean no message at all.
var bothCentred = crossing
bothCentred.messagePlacement = "centre"
bothCentred.messageOrientation = "horizontal"
check("a message centred on a centred clock is still shown",
      crossingRun(bothCentred).words.count >= 3,
      "\(crossingRun(bothCentred).words.count) cells")

// MARK: - How long a horizontal phrase takes to leave
//
// The fade was unified with the vertical one, and the *wipe* was not: a
// horizontal phrase could lose a character to a drop the instant that
// character corrupted, so with real rain — a drop in every column, arriving
// constantly — the line was picked apart during the corrupt window rather than
// after it. Measured at two seconds from the first dim to gone, against a
// clock's five under the same rain.
//
// Real rain here, not a row of cursors sweeping down: every column needs its
// own drop at its own phase, because "a drop in every column at once" is the
// one arrangement in which the bug does not show.

let columnPhase = (0..<gridSize).map { Double(($0 * 7919) % 1000) / 1000 }
let columnSpeed = (0..<gridSize).map { 6.0 + Double(($0 * 104729) % 400) / 100 }
func fallingRain(at time: Double) -> [Bool] {
    var flags = [Bool](repeating: false, count: gridSize * gridSize)
    for column in 0..<gridSize {
        let row = Int(columnPhase[column] * Double(gridSize)
                      + time * columnSpeed[column]) % gridSize
        flags[row * gridSize + column] = true
    }
    return flags
}

/// How a phrase leaves: how long it takes, and the most it ever loses between
/// one frame and the next.
///
/// The second number is the one worth trusting. Both corruption moments and
/// placement are drawn at random, so the duration wanders — measured over eight
/// runs it lands anywhere from 2.7 to 6.0 seconds, for either direction. The
/// single-frame loss does not wander: a phrase that fades gives up two or three
/// cells of seventeen at a time, and a phrase that is *taken* loses seven at
/// once when a drop wipes an uncorrupted line, or all seventeen when a patience
/// runs out and deletes it.
func departure(_ c: MatrixConfig) -> (fade: Double, worstStep: Int) {
    let director = GridTextDirector(config: c, now: { moment(9, 5, 7) })
    var time = 0.0, peak = 0, previous = 0, worst = 0
    var allUp: Double?, dims: Double?
    while time < 120 {
        time += 0.05
        director.observe(cursors: fallingRain(at: time), columns: gridSize, time: time)
        let g = director.grid(columns: gridSize, rows: gridSize, time: time,
                              screenAspect: 1.6, indexOfCharacter: index)
        let cells = g.cells.filter { $0.letter >= 0 || ($0.fromClock && $0.emphasis > 0.01) }
        let lit = cells.filter { $0.emphasis > 0.01 }.count
        let full = cells.filter { $0.emphasis > 0.99 }.count
        peak = max(peak, lit)
        if allUp != nil { worst = max(worst, previous - lit) }
        if allUp == nil, peak >= 5, full >= peak { allUp = time }
        if let up = allUp, time > up + 0.1, lit > 0, full < peak, dims == nil { dims = time }
        if dims != nil, lit == 0 { return (time - (dims ?? time), worst) }
        previous = lit
    }
    return (-1, worst)
}

var leavingConfig = MatrixConfig()
leavingConfig.messages = "FOLLOW THE RABBIT"
leavingConfig.messageStyle = "glyphs"
leavingConfig.messageReveal = "cursor"
leavingConfig.messageOrientation = "horizontal"
// One phrase in flight, or the next one arrives before this one has gone and
// what is being measured is the pair of them.
leavingConfig.messageEvery = 300

// Three runs and the middle one, because a single run of a randomised thing
// says very little. An earlier version of this compared one horizontal run
// against one vertical run and failed the first time the dice came up 5.6
// against 2.4 — two perfectly good fades that happened to differ.
func middleDeparture(_ c: MatrixConfig) -> (fade: Double, worstStep: Int) {
    let runs = (0..<3).map { _ in departure(c) }.sorted { $0.fade < $1.fade }
    return (runs[1].fade, runs.map(\.worstStep).max() ?? 0)
}

let horizontalExit = middleDeparture(leavingConfig)
check("a horizontal phrase fades rather than being taken away",
      horizontalExit.worstStep <= 5,
      "lost \(horizontalExit.worstStep) cells of 17 in a single frame")
// No check on how *long* it takes, and that is deliberate. The duration is a
// randomised thing measured through another randomised thing: over eight runs
// it lands anywhere from 2.2 to 6.0 seconds, either direction, and any
// threshold tight enough to catch the two-second bug is inside the noise. Two
// versions of this check have now failed on a green tree for no reason. The
// single-frame loss is the honest invariant and it is not close to its
// threshold in either direction.
var downConfig = leavingConfig
downConfig.messageOrientation = "vertical"
let verticalExit = middleDeparture(downConfig)
check("the same way a vertical one does",
      verticalExit.worstStep <= 5,
      "lost \(verticalExit.worstStep) cells in a single frame")

// A phrase that can never be finished leaves anyway, with what it has.
//
// A horizontal phrase needs a drop one row under every cell it covers, and a
// column whose drops keep missing that row holds the whole phrase open. It used
// to be deleted outright twenty seconds after becoming due — see above — and
// the answer is not to wait for ever instead: what arrived is taken to be the
// phrase, and it holds, corrupts and fades like any other.
//
// Rain down the left half only, and the phrase centred so it certainly reaches
// past it. The characters on the right can never be written by anything.

func halfRain(at time: Double) -> [Bool] {
    var flags = [Bool](repeating: false, count: gridSize * gridSize)
    for column in 0..<(gridSize / 2) {
        let row = Int(columnPhase[column] * Double(gridSize)
                      + time * columnSpeed[column]) % gridSize
        flags[row * gridSize + column] = true
    }
    return flags
}

var strandedConfig = MatrixConfig()
strandedConfig.messages = "FOLLOW THE RABBIT"
strandedConfig.messageStyle = "glyphs"
strandedConfig.messageReveal = "cursor"
strandedConfig.messageOrientation = "horizontal"
strandedConfig.messagePlacement = "centre"
strandedConfig.messageEvery = 3000

let stranded = GridTextDirector(config: strandedConfig, now: { moment(9, 5, 7) })
var strandedTime = 0.0
var strandedMost = 0
var strandedGone = false
var strandedWasUp = false
var strandedStep = 0
var strandedPrevious = 0
// Past the patience, plus the stay, the corrupting and the fade.
while strandedTime < 150 {
    strandedTime += 0.05
    stranded.observe(cursors: halfRain(at: strandedTime), columns: gridSize,
                     time: strandedTime)
    let g = stranded.grid(columns: gridSize, rows: gridSize, time: strandedTime,
                          screenAspect: 1.6, indexOfCharacter: index)
    let lit = g.cells.filter { $0.letter >= 0 && $0.emphasis > 0.01 }.count
    strandedMost = max(strandedMost, lit)
    if lit > 0 { strandedWasUp = true }
    if strandedWasUp { strandedStep = max(strandedStep, strandedPrevious - lit) }
    if strandedWasUp, lit == 0, strandedTime > 30 { strandedGone = true; break }
    strandedPrevious = lit
}

check("a phrase the rain cannot finish still shows what it has",
      strandedMost > 2, "\(strandedMost) cells")
check("and never conjures the characters that never arrived",
      strandedMost < 17, "\(strandedMost) of 17 cells")
check("and leaves in its own time rather than being deleted",
      strandedGone && strandedTime > 100,
      "gone \(strandedGone) at \(String(format: "%.0f", strandedTime))s")
check("fading, not vanishing", strandedStep <= 5,
      "lost \(strandedStep) cells in a single frame")

// MARK: - Waiting for the intro
//
// The opening sweep is a wall of rain coming down an empty screen, and it is
// the one moment the effect is supposed to be about the rain arriving. Text
// used to ignore it completely: the clock and the first message were already
// sitting there while the wall was still on its way past them.
//
// The renderer works out when the sweep is over and hands the moment in; here
// that moment is simply set, which is the whole point of it being a property.

print("")
print("— waiting for the intro —")

var introConfig = MatrixConfig()
introConfig.clock = true
introConfig.clockStyle = "shape"
introConfig.messages = "WAKE UP"
introConfig.messageStyle = "shape"
introConfig.messageEvery = 1
introConfig.messageHold = 30

let introEnds = 10.0

/// The most cells each of the two ever lit while the sweep was still going,
/// and how many were lit once it had gone.
func introRun(_ c: MatrixConfig) -> (words: Int, clock: Int, afterwards: Int) {
    let director = GridTextDirector(config: c, now: { moment(9, 5, 7) })
    director.introEndsAt = introEnds
    var words = 0, clock = 0
    var time = 0.0
    while time < introEnds - 0.25 {
        time += 0.25
        let g = director.grid(columns: gridSize, rows: gridSize, time: time,
                              screenAspect: 1.6, indexOfCharacter: index)
        words = max(words, g.cells.filter { $0.emphasis > 0.01 && !$0.fromClock }.count)
        clock = max(clock, g.cells.filter { $0.emphasis > 0.01 && $0.fromClock }.count)
    }
    var afterwards = 0
    while time < introEnds + 4 {
        time += 0.25
        let g = director.grid(columns: gridSize, rows: gridSize, time: time,
                              screenAspect: 1.6, indexOfCharacter: index)
        afterwards = max(afterwards, g.cells.filter { $0.emphasis > 0.01 }.count)
    }
    return (words, clock, afterwards)
}

let held = introRun(introConfig)
check("nothing is written while the sweep is still coming down",
      held.words == 0 && held.clock == 0,
      "\(held.words) message cells, \(held.clock) clock cells")
check("and it all arrives once the sweep has gone", held.afterwards > 20,
      "\(held.afterwards) cells")

// The exception, and the reason it is worth having: the intro sends a few
// drops down ahead of the rest, and one of them writing the first message
// onto an otherwise empty screen is the best thing this effect does.
var writesFirst = introConfig
writesFirst.introWritesMessage = true
let early = introRun(writesFirst)
check("but the intro may write the first message, when asked",
      early.words > 0, "\(early.words) message cells")
check("and the clock waits even then", early.clock == 0,
      "\(early.clock) clock cells")

// Written by *the* drop, not by *a* drop. The intro sends one column down
// ahead of everything else; a message that takes whichever column the weights
// liked appears off to one side while that drop falls somewhere else, which is
// not the shot. Orientation is overridden on purpose: a horizontal phrase needs
// a drop in every column it covers, and during the intro those columns do not
// exist yet.
var lockedConfig = writesFirst
// Written by the rain, which is the only style a drop can write.
lockedConfig.messageStyle = "glyphs"
lockedConfig.messageReveal = "cursor"
lockedConfig.messageOrientation = "horizontal"
lockedConfig.messagePlacement = "centre"
let lockedColumn = 17
let lockedDirector = GridTextDirector(config: lockedConfig, now: { moment(9, 5, 7) })
lockedDirector.introEndsAt = introEnds
lockedDirector.introFirstColumn = lockedColumn
var lockedCells: [Int] = []
var lockedTime = 0.0
var lockedRow = 0
while lockedTime < introEnds - 0.25 {
    lockedTime += 0.25
    lockedDirector.observe(cursors: rainAcross(row: lockedRow % gridSize),
                           columns: gridSize, time: lockedTime)
    let g = lockedDirector.grid(columns: gridSize, rows: gridSize, time: lockedTime,
                                screenAspect: 1.6, indexOfCharacter: index)
    lockedCells.append(contentsOf: g.cells.indices.filter {
        g.cells[$0].letter >= 0 && !g.cells[$0].fromClock
    })
    lockedRow += 1
}
check("the intro's message is written down the intro's own first column",
      !lockedCells.isEmpty && Set(lockedCells.map { $0 % gridSize }) == [lockedColumn],
      "columns \(Set(lockedCells.map { $0 % gridSize }).sorted())")
check("and downward, whatever the orientation was set to",
      Set(lockedCells.map { $0 / gridSize }).count > 1,
      "\(Set(lockedCells.map { $0 / gridSize }).count) rows")

// Only the first. A screenful of messages during the sweep is not the effect
// anyone asked for — so what lands during the intro is one phrase, and one
// phrase is what the gap between them would have allowed in that time anyway.
var manyConfig = writesFirst
manyConfig.messageEvery = 0.5
manyConfig.messages = "WAKE UP|FOLLOW|WHY|KNOCK"
let counted = GridTextDirector(config: manyConfig, now: { moment(9, 5, 7) })
counted.introEndsAt = introEnds
var sweepTime = 0.0
while sweepTime < introEnds - 0.25 {
    sweepTime += 0.25
    _ = counted.grid(columns: gridSize, rows: gridSize, time: sweepTime,
                     screenAspect: 1.6, indexOfCharacter: index)
}
check("and only the first — the ones after it wait their turn",
      counted.phrasesStartedForTesting == 1,
      "\(counted.phrasesStartedForTesting) started during the sweep")

// With nothing to wait for, nothing waits. This is every configuration that
// has the intro switched off, which is the default.
var noIntro = introConfig
let straightIn = GridTextDirector(config: noIntro, now: { moment(9, 5, 7) })
straightIn.introEndsAt = 0
_ = straightIn.grid(columns: gridSize, rows: gridSize, time: 0.25,
                    screenAspect: 1.6, indexOfCharacter: index)
let promptly = straightIn.grid(columns: gridSize, rows: gridSize, time: 0.5,
                               screenAspect: 1.6, indexOfCharacter: index)
check("with no intro to wait for, the clock is up at once",
      promptly.cells.contains { $0.emphasis > 0.01 && $0.fromClock })

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
