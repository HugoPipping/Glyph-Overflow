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
config0.messageStyle = "letters"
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
wordConfig.messageStyle = "letters"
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

var cursorConfig = MatrixConfig()
cursorConfig.messages = "WAKE"
cursorConfig.messageStyle = "letters"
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
patient.messageStyle = "letters"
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
bandConfig.messageStyle = "letters"
bandConfig.messageOrientation = "vertical"
bandConfig.messageReveal = "fade"
bandConfig.messagePlacement = "random"
bandConfig.clock = true
bandConfig.clockStyle = "letters"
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

var rowConfig = MatrixConfig()
rowConfig.messages = "WAKE"
rowConfig.messageStyle = "letters"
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
let across = exitDirector.rainWritten(acrossView, time: 2.5).fades
check("a horizontal phrase leaves one character at a time",
      across[0] == 0 && across[1] > 0 && across[1] < 1 && across[2] == 1 && across[3] == 1,
      "\(across)")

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
vClock.clockStyle = "letters"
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

// MARK: - Two at once, but never in the same place
//
// The gap runs from the end of a message's stay, so the next one can be looking
// for somewhere to go while the last is still corrupting and fading. Two at
// once is fine; two in the same cells is not.

var crowdConfig = MatrixConfig()
crowdConfig.messages = "AAAA|BBBB|CCCC"
crowdConfig.messageStyle = "letters"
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
orderConfig.messageStyle = "letters"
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
// Due at 0, the display timer runs out at 2.5, so the gap puts the next one at
// 12.5 and the one after that at 25.
let order = [orderLength(1), orderLength(13), orderLength(26)]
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
pumpConfig.messageStyle = "letters"
pumpConfig.messageOrientation = "vertical"
pumpConfig.messageReveal = "cursor"
pumpConfig.messagePlacement = "centre"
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
    let up = g.cells.contains { $0.emphasis > 0.01 }
    if up, !wasUp { appearances += 1 }
    wasUp = up
}
// A minute, and a phrase roughly every seven seconds. A schedule that stalled
// on the first one would show exactly one appearance.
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

print("")
print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
