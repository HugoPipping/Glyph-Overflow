import Foundation
import simd

/// The dive: fly into a glyph of the rain and out into a rain of its own
/// (deep-matrix's js/dive.js, ported).
///
/// Every glyph is a portal: once the dive is under way its strokes open onto a
/// rain of its own, further from the camera than the glyph. The camera flies at
/// the picked glyph, aimed at a point deep inside one of its strokes, grows it
/// until the screen is all stroke, passes through, and glides on toward the
/// rain behind, slowing to a stop when that rain is at its usual size: a screen
/// just like the one it left. Then it can dive again, or back out.
///
/// The geometry: the main rain A is a plane at distance 1 from the camera at
/// the start, the rains behind the glyphs a plane at distance C ("Columns":
/// that many of their columns fit across a glyph at the start). The path is
/// planned in the logarithm of the zoom, so the glyph grows at a steady rate.
///
/// Two real rains take turns: A, the main rain, and B, the rain behind the
/// picked glyph, each with its own seed; the other glyphs' rains are worked out
/// in the shader. Arriving, B's state is handed to A and B is dealt afresh, so
/// the screen is the main rain again. Zooming back out from there undoes the
/// last arrival.
///
/// Kept apart from the renderer, which is made afresh whenever a setting
/// changes, so a dive under way carries on.
///
/// Coordinates differ from the web's in one way: **y runs down**, as the rain's
/// `uv` and its state textures do here (row 0 at the top). Cells are main grid
/// cells; a point of the screen is in "vUV", the square as wide as the screen's
/// longer side, centred on it, 0 at its top left. In polar the camera works on
/// the picture as if it were flat, and `warp` puts a point of it into the
/// rain's curved cells, as `getUV` does.
final class DiveView {

    // MARK: Settings

    struct Settings {
        var on = false
        var auto = false
        var speed = 0.2
        var slow = 0.75
        var hold = 1.0
        var freeze = true
        var freezeSize = 0.1
        var floor = 0.35
        var open = 0.1
        var parallax = 0.5
        var centring = 0.33
        var snap = 0.2
        var settle = 1.0
        var glow = 1.0
        var autoMin = 0.3
        var autoMax = 0.75
        var front = true
        var fadeStart = 2.0
        var fadeLength = 3.0
        var linger = 2.0
        var innerAt = 0.08
        var colourFrom = 0.0
        var colourTo = 1.0
        var glowFade = 0.08
        var autoSlow = 0.5
        var autoSlowFrom = 0.75
        var autoSlowTo = 1.25
        var flash = 1.0
        var sheetParallax = 0.5
        var wheelSmooth = false
        var wheelGlide = 0.2
    }

    private(set) var settings = Settings()

    // MARK: State

    private var N = 80.0
    private var C = 40.0
    /// The columns of the rain in every glyph and of the front rain, across a
    /// glyph: Columns inside, or with Made of rain and the front rain, Made of
    /// rain's own (the rain behind still lies C deep).
    private var F = 40.0
    struct Geometry: Equatable {
        var width = 1.0
        var height = 1.0
        var slant = 0.0
        var ghw = 1.0
        var polar = false
        /// Pixels to a point, for how far a click may be from a glyph.
        var scale = 1.0
    }
    private var geo = Geometry()

    /// The rains' seeds: A on screen, B inside the glyph dived into, and the
    /// screens arrived from, for backing out into.
    private(set) var seedA = 0
    private(set) var seedB = 1
    private var nextSeed = 2
    private var back: [(seed: Int, dive: Dive)] = []
    /// How far behind its own clock the main rain has been slowed, in seconds,
    /// and how fast it runs.
    private(set) var shiftA = 0.0
    private(set) var rateA = 1.0

    struct Blend {
        var tau0: Double
        var span: Double
        var lb: (Double, Double)
        var pan: (SIMD2<Double>, SIMD2<Double>)
        var tauIn: Double
        var length: Double
    }

    struct Path {
        var zIn, tauIn, start, rate, rise, lbIn, rest, settle, slope, length: Double
        var steady: Bool
        var blend: Blend?
        /// Hurried on to carry straight on into the next glyph picked early:
        /// from where, and over how much of the path.
        var hurry: (tau0: Double, span: Double)?
    }

    struct Where {
        var la: Double
        var lb: Double
        var through: Bool
        var tau: Double
    }

    /// A letter of the messages or the clock, dived into.
    struct Letter: Equatable {
        var index: Int
        var clock: Bool
    }

    final class Dive {
        var id: Int
        var pick: SIMD2<Int>
        var pointed: SIMD2<Int>
        var anchor: SIMD2<Double>
        var from: SIMD2<Double>
        var aim: SIMD2<Double>
        var tau0: Double
        var c0: Double
        var snap: Double
        var path: Path
        var u: Double
        var aimed: Bool
        var began: Double
        var steady: Bool
        var glide: Bool
        var carrying: Bool
        var onward = false
        var looking = false
        var settled = false
        var glyph: GlyphShape?
        var span: Double?
        /// The chosen glyph's raw drop brightness when picked, for Hold.
        var raw: Float = -1
        /// Which of the rain's glyphs it is (or -1), to put back on backing out.
        var symbol = -1
        var letter: Letter?
        /// Backed out into, rather than picked.
        var isBack = false
        var lastAt: SIMD2<Double>?
        /// The point of the glyph aimed at.
        var spot: GlyphShape.Spot?
        /// The next glyph, picked early in the rain behind: its point there, in
        /// that rain's own grid.
        var next: SIMD2<Double>?

        init(id: Int, pick: SIMD2<Int>, anchor: SIMD2<Double>, from: SIMD2<Double>,
             tau0: Double, snap: Double, path: Path, u: Double, aimed: Bool, began: Double,
             steady: Bool, glide: Bool, carrying: Bool) {
            self.id = id
            self.pick = pick
            self.pointed = pick
            self.anchor = anchor
            self.from = from
            self.aim = from
            self.tau0 = tau0
            self.c0 = tau0
            self.snap = snap
            self.path = path
            self.u = u
            self.aimed = aimed
            self.began = began
            self.steady = steady
            self.glide = glide
            self.carrying = carrying
        }

        func copy() -> Dive {
            let d = Dive(id: id, pick: pick, anchor: anchor, from: from, tau0: tau0, snap: snap,
                         path: path, u: u, aimed: aimed, began: began, steady: steady,
                         glide: glide, carrying: carrying)
            d.pointed = pointed
            d.aim = aim
            d.c0 = c0
            d.onward = onward
            d.settled = settled
            d.glyph = glyph
            d.span = span
            d.raw = raw
            d.symbol = symbol
            d.letter = letter
            d.isBack = isBack
            d.lastAt = lastAt
            d.spot = spot
            d.next = next
            return d
        }
    }

    struct Flight {
        var steady: Bool
        /// A click's dive hurrying on into the next glyph picked early: the
        /// pace and acceleration it had, and the pace it rises to.
        var carry = false
        var r0 = 0.0
        var a0 = 0.0
        var r1 = 0.0
        var from = 0.0
        var t = 0.0
        var duration = 0.0
        var m = 0.0
        var a = 0.0
        var cross: (q: Double, tauIn: Double)?
    }

    /// The front rain lingering over the rain arrived at.
    struct Linger {
        var at: Double
        var tauEnd: Double
        var rate: Double
        var fade: (from: Double, to: Double)
        var zf: Double
        var shift: SIMD2<Double>
        var turn: simd_double2x2
        var seed: Int
        var made: SIMD3<Double>
    }

    private(set) var dive: Dive?
    private var flight: Flight?
    enum Pending { case arrive, back }
    /// For the renderer to hand one rain to the other.
    private var pending: Pending?
    private var reseedA = false
    private var reseedB = false
    private var now = 0.0
    private var restUntil = 0.0
    private(set) var arrivedAt = -Double.infinity
    private var nextId = 1
    private var linger: Linger?
    /// The chosen glyph's glow lasting over the rain arrived at.
    private var glowOn: (fade: (from: Double, to: Double), tau: Double, raw: Float)?
    /// A scroll wheel's notches still to glide in: their zoom's logarithm, and where.
    private var glideLeft = 0.0
    private var glideAt = SIMD2<Double>(0.5, 0.5)

    // MARK: The rain as last read

    /// One cell of the main rain as last read back: how lit it is (as shown,
    /// 0–1), its raw drop brightness, its glyph or letter, and what kind of
    /// cell it is (the symbol pass's 0 rain, 1 letter, 2 blank, 3 text's glyph;
    /// +3 the clock's).
    struct Cells {
        let columns: Int
        let rows: Int
        let lit: [Float]
        let raw: [Float]
        let index: [Int]
        let kind: [Int]
        /// The colour the cell asks for: an entry of the tint table (0 the
        /// layer's own) and how much (its effect state's B and A).
        let tint: [SIMD2<Float>]
    }

    /// Every glyph's shape, and the messages' and the clock's letters'.
    struct Depths {
        var glyph: [GlyphShape?]
        var letter: [GlyphShape?]
        var clock: [GlyphShape?]
    }

    private var cells: Cells?
    /// The colour the glyph last chosen asks for, kept for its front rain and
    /// its glow past arriving.
    private var chosenTint = SIMD2<Float>(0, 0)
    private var waiting: [() -> Void] = []
    private var depths: Depths?

    var wantsCells: Bool { !waiting.isEmpty }

    func takeCells(_ read: Cells) {
        cells = read
        let then = waiting
        waiting = []
        for f in then { f() }
    }

    func setDepths(_ table: Depths?) { depths = table }

    private func askCells(_ then: @escaping () -> Void) { waiting.append(then) }

    // MARK: Helpers

    private static func smoother(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// A rain's seed number as the offset its hashes take; the first rain's is
    /// none, so it is the rain as ever.
    static func seedOffset(_ seed: Int) -> Float { Float(seed) * 101.37 }

    private var big: Double { max(geo.width, geo.height) }
    private var slantScale: Double { 1 / (abs(sin(2 * geo.slant)) * (2.0.squareRoot() - 1) + 1) }
    /// A main grid cell across, in pixels, unzoomed.
    var normalPx: Double { big / (slantScale * N) }
    private func vuvOf(_ o: SIMD2<Double>) -> SIMD2<Double> {
        let c = cos(geo.slant), s = sin(geo.slant)
        let k = slantScale * N
        let u = o.x / k, v = o.y * geo.ghw / k
        return SIMD2(0.5 + u * c - v * s, 0.5 + u * s + v * c)
    }
    var home: SIMD2<Double> { SIMD2(N / 2, N / (2 * geo.ghw)) }
    /// From a point of the screen (vUV) to main grid cells from its centre,
    /// unzoomed: getUV's sums (flat; in polar, of the flat picture).
    func offsetOf(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let c = cos(geo.slant), s = sin(geo.slant)
        let x = p.x - 0.5, y = p.y - 0.5
        let k = slantScale * N
        return SIMD2((x * c + y * s) * k, ((y * c - x * s) * k) / geo.ghw)
    }
    /// The zoom at which a cell fills the screen across or down, whichever first.
    private func zEnd() -> Double {
        max(1.01, 1 / max(normalPx / geo.width, normalPx * geo.ghw / geo.height))
    }

    // MARK: Polar

    /// Where the curve puts a point of the flat picture (in cells) among the
    /// rain's cells, as `getUV` does; flat, nothing at all.
    func warp(_ g: SIMD2<Double>) -> SIMD2<Double> {
        guard geo.polar else { return g }
        let pic = SIMD2(g.x / N, g.y / N * geo.ghw)
        let ux = (pic.x - 0.5) * 0.5
        let uy = (pic.y - 0.5) * 0.5 - 0.5
        let radius = hypot(ux, uy)
        let angle = atan2(uy, ux) / (2 * .pi) + 0.5
        let u = angle * 4 - 0.5
        return SIMD2((u - floor(u)) * N, 1.5 * (1 - radius.squareRoot()) / geo.ghw * N)
    }

    /// Back from a cell to the picture: the curve repeats four times round the
    /// point it fans out from, and the one nearest `near` is taken.
    func unwarp(_ c: SIMD2<Double>, near: SIMD2<Double>? = nil) -> SIMD2<Double> {
        guard geo.polar else { return c }
        let near = near ?? home
        let v = c.y / N * geo.ghw
        let radius = pow(max(0, 1 - v / 1.5), 2)
        var best: (p: SIMD2<Double>, d: Double)?
        for k in 0..<4 {
            let angle = (c.x / N + 0.5 + Double(k)) / 4
            let theta = (angle - 0.5) * 2 * .pi
            let pic = SIMD2(cos(theta) * radius * 2 + 0.5, (sin(theta) * radius + 0.5) * 2 + 0.5)
            let p = SIMD2(pic.x * N, pic.y / geo.ghw * N)
            let d = simd_distance(p, near)
            if best == nil || d < best!.d { best = (p, d) }
        }
        return best!.p
    }

    private func wrap(_ d: Double) -> Double { abs(d) > N / 2 ? d - (d > 0 ? N : -N) : d }

    /// How many of the rain's cells a cell of the flat picture holds, across.
    private func warpScale(_ g: SIMD2<Double>) -> Double {
        guard geo.polar else { return 1 }
        let t = turnAt(g)
        return abs(t.determinant).squareRoot()
    }

    /// How the curve turns and stretches the flat picture at a point: the
    /// front rain runs straight in the chosen glyph's own frame by it.
    func turnAt(_ g: SIMD2<Double>) -> simd_double2x2 {
        guard geo.polar else { return matrix_identity_double2x2 }
        let h = 1e-3
        let a = warp(g), b = warp(g + SIMD2(h, 0)), c = warp(g + SIMD2(0, h))
        return simd_double2x2(columns: (SIMD2(wrap(b.x - a.x) / h, (b.y - a.y) / h),
                                        SIMD2(wrap(c.x - a.x) / h, (c.y - a.y) / h)))
    }

    private func floorCell(_ p: SIMD2<Double>) -> SIMD2<Int> {
        SIMD2(Int(floor(p.x)), Int(floor(p.y)))
    }

    private func gridAt(_ at: SIMD2<Double>) -> SIMD2<Double>? {
        let view = camera()
        if view.through { return nil }
        return view.x + offsetOf(at) / view.za
    }

    // MARK: The front rain

    /// The front rain's zoom: glued to the glyph, its glyphs the size of the
    /// other glyphs' rains.
    private func frontZoom(_ tau: Double) -> Double { exp(tau - log(max(1.01, F))) }

    private func frontFade(_ path: Path, _ tau: Double) -> (from: Double, to: Double) {
        let rate = steadyRate()
        let end = lengthAt(path, tau) + settings.linger * rate
        let from = min(tauInAt(path, tau) - settings.fadeStart * rate, end - 0.3 * rate)
        return (from, min(from + max(0.05, settings.fadeLength) * rate, end))
    }

    private func frontLeft(_ fade: (from: Double, to: Double), _ tau: Double) -> Double {
        let left = 1 - Self.smoother(fade.from, fade.to, tau)
        return left * left
    }

    /// How far the front rain is shifted, in its own cells, to stay glued to
    /// the glyph however the aim moves on it.
    private func frontShiftOf(_ d: Dive, _ aim: SIMD2<Double>) -> SIMD2<Double> {
        let w = warp(aim)
        return SIMD2(w.x - Double(d.pick.x) - 0.5, w.y - Double(d.pick.y) - 0.5) * max(1.01, F)
    }

    // MARK: The path

    private func plan(_ edge: Double, _ anchor: SIMD2<Double> = .zero, _ tauMin: Double = 0,
                      _ steady: Bool = false) -> Path {
        let reach = hypot(geo.width, geo.height) / 2
            + hypot(anchor.x, anchor.y * geo.ghw) * normalPx
        let zIn = max(4, 1.25 * reach / (normalPx * max(0.01, edge)), exp(tauMin + 0.7))
        let tauIn = log(zIn)
        let start = -log(max(1.01, C))
        let room = log(0.8) - start
        let rise = min(log(10), 0.5 * tauIn, 2 * room)
        let rate = max(0, min(settings.parallax,
                              (room - rise / 2) / max(1e-6, tauIn - rise / 2)))
        let lbIn = start + rate * tauIn + (1 - rate) * rise / 2
        let rest = max(1e-3, -lbIn)
        let settle = steady ? rest
            : min(3 * rest, max(rest, 2 * rest * max(0.1, settings.settle)))
        return Path(zIn: zIn, tauIn: tauIn, start: start, rate: rate, rise: rise, lbIn: lbIn,
                    rest: rest, settle: settle, slope: settle / rest, length: tauIn + settle,
                    steady: steady, blend: nil, hurry: nil)
    }

    private func at(_ path: Path, _ u: Double) -> Where {
        let tau = max(0, min(1, u)) * path.length
        if tau < path.tauIn {
            let x = max(0, (tau - (path.tauIn - path.rise)) / path.rise)
            let risen = path.rise * (x * x * x - x * x * x * x / 2)
            var fix = 0.0
            if let m = blendAt(path, tau) { fix = m.b.lb.0 * m.k + m.b.lb.1 * m.g }
            return Where(la: tau, lb: path.start + path.rate * tau + (1 - path.rate) * risen + fix,
                         through: false, tau: tau)
        }
        let x = (tau - path.tauIn) / path.settle
        var f = path.steady ? x
            : (x * x * x - 2 * x * x + x) * path.slope + (-2 * x * x * x + 3 * x * x)
        // Hurried on to carry straight on into the next glyph: instead of
        // easing to a stop, it arrives at the rate it went through at (a cubic,
        // slowing a little between), taken over from the easing with no jolt
        // (all at once, if it's not through yet).
        if let h = path.hurry, !path.steady {
            let on = (x * x * x - 2 * x * x + x) * path.slope + (-2 * x * x * x + 3 * x * x)
                + (x * x * x - x * x) * path.slope
            let w = h.tau0 <= path.tauIn ? 1 : Self.smoother(h.tau0, h.tau0 + h.span, tau)
            f += (on - f) * w
        }
        return Where(la: .infinity, lb: path.lbIn + path.rest * f, through: true, tau: tau)
    }

    private func blendAt(_ path: Path, _ tau: Double) -> (b: Blend, k: Double, g: Double)? {
        guard let b = path.blend, tau < b.tau0 + b.span else { return nil }
        let x = max(0, (tau - b.tau0) / b.span)
        return (b, 1 - Self.smoother(0, 1, x), b.span * x * (1 - x) * (1 - x) * (1 - x))
    }

    private func tauInAt(_ path: Path, _ tau: Double) -> Double {
        if let m = blendAt(path, tau) { return path.tauIn + m.b.tauIn * m.k }
        return path.tauIn
    }

    private func lengthAt(_ path: Path, _ tau: Double) -> Double {
        if let m = blendAt(path, tau) { return path.length + m.b.length * m.k }
        return path.length
    }

    private var progress: Double { dive?.u ?? 0 }
    private func zoom() -> Double {
        guard let dive else { return 1 }
        return min(1e9, exp(at(dive.path, dive.u).la))
    }

    // MARK: The camera

    private func centreSpan(_ d: Dive) -> Double {
        d.span ?? max(0.05, max(0.02, settings.centring) * d.path.tauIn)
    }

    private func onScreenOf(_ d: Dive, _ tau: Double) -> SIMD2<Double> {
        let span = centreSpan(d)
        let x = max(0, (tau - d.c0) / span)
        let k = x >= 1 ? 0 : pow(1 - x, 4) * (1 + (4 + (d.carrying ? span : 0)) * x)
        var s = d.anchor * k
        if let m = blendAt(d.path, tau) { s += m.b.pan.0 * m.k + m.b.pan.1 * m.g }
        return s
    }

    private func aimOf(_ d: Dive, _ tau: Double) -> SIMD2<Double> {
        let k = Self.smooth(d.tau0, d.tau0 + d.snap, tau)
        return d.from + (d.aim - d.from) * k
    }

    private func centreOf(_ d: Dive, _ tau: Double) -> SIMD2<Double> {
        aimOf(d, tau) - onScreenOf(d, tau) / exp(tau)
    }

    struct Camera {
        var x: SIMD2<Double>
        var za: Double
        var through: Bool
        var aim: SIMD2<Double>
        var where_: Where
        var onScreen: SIMD2<Double>
    }

    private func camera() -> Camera {
        guard let dive else {
            return Camera(x: home, za: 1, through: false, aim: home,
                          where_: Where(la: 0, lb: -log(max(1.01, C)), through: false, tau: 0),
                          onScreen: .zero)
        }
        let w = at(dive.path, dive.u)
        let aim = aimOf(dive, w.tau)
        let s = onScreenOf(dive, w.tau)
        if w.through {
            return Camera(x: aim, za: .infinity, through: true, aim: aim, where_: w, onScreen: s)
        }
        let za = min(1e9, exp(w.la))
        return Camera(x: aim - s / za, za: za, through: false, aim: aim, where_: w, onScreen: s)
    }

    private func at_(_ d: Dive) -> Where { at(d.path, d.u) }

    private func takeOver(_ d: Dive, _ old: Dive?, _ tau: Double) {
        guard let old, tau > 0, tau < old.path.tauIn else { return }
        d.path.blend = nil
        let span = min(1.5, 0.8 * (d.path.tauIn - tau))
        guard span > 1e-3 else { return }
        let h = 1e-4
        let path = d.path
        func lbOf(_ p: Path, _ t: Double) -> Double { at(p, t / p.length).lb }
        func dLb(_ t: Double) -> Double { lbOf(old.path, t) - lbOf(path, t) }
        func dPan(_ t: Double) -> SIMD2<Double> { (centreOf(d, t) - centreOf(old, t)) * exp(t) }
        let p0 = dPan(tau), p1 = dPan(tau + h)
        d.path.blend = Blend(tau0: tau, span: span,
                             lb: (dLb(tau), (dLb(tau + h) - dLb(tau)) / h),
                             pan: (p0, (p1 - p0) / h),
                             tauIn: tauInAt(old.path, tau) - path.tauIn,
                             length: lengthAt(old.path, tau) - path.length)
    }

    // MARK: Picking

    private static let lit = 0.08

    struct CellInfo {
        var lit: Double
        var raw: Float
        var shape: GlyphShape?
        /// A glyph of the rain (not a message's), which can be frozen.
        var fixed: Bool
        var symbol: Int
        var letter: Letter?
        var tint: SIMD2<Float>
    }

    /// What a cell of the main rain shows, as last read: nil past the grid, or
    /// before anything has been read.
    func cellInfo(_ cell: SIMD2<Int>) -> CellInfo? {
        guard let cells, let depths else { return nil }
        guard cell.x >= 0, cell.y >= 0, cell.x < cells.columns, cell.y < cells.rows else {
            return nil
        }
        let i = cell.y * cells.columns + cell.x
        let kind = cells.kind[i]
        let clock = kind > 3
        let own = clock ? kind - 3 : kind
        let index = cells.index[i]
        func entry(_ table: [GlyphShape?]) -> GlyphShape? {
            index >= 0 && index < table.count ? table[index] : nil
        }
        let isGlyph = kind == 0 || own == 3
        let shape = isGlyph ? entry(depths.glyph)
            : own == 1 ? entry(clock ? depths.clock : depths.letter) : nil
        return CellInfo(lit: Double(cells.lit[i]), raw: cells.raw[i], shape: shape,
                        fixed: kind == 0, symbol: isGlyph ? index : -1,
                        letter: own == 1 ? Letter(index: index, clock: clock) : nil,
                        tint: i < cells.tint.count ? cells.tint[i] : .zero)
    }

    private func pickable(_ info: CellInfo?) -> Bool {
        guard let info else { return false }
        return info.lit >= Self.lit && info.shape != nil
    }

    private func reachOf(_ touch: Bool) -> Double {
        let cell = normalPx * min(1e9, camera().za) / max(1e-6, geo.scale)
        return max(1.5, (touch ? 40 : 22) / max(1e-6, cell))
    }

    private func planFor(_ edge: Double, _ anchor: SIMD2<Double>, _ tau: Double, _ steady: Bool,
                         _ c0: Double? = nil) -> Path {
        let c0 = c0 ?? tau
        let centred = plan(edge, .zero, tau, steady)
        return c0 + max(0.05, max(0.02, settings.centring) * centred.tauIn) < centred.tauIn
            ? centred : plan(edge, anchor, tau, steady)
    }

    struct Known {
        var cell: SIMD2<Int>
        var info: CellInfo
        var at: SIMD2<Double>
    }

    @discardableResult
    private func pickAt(_ at: SIMD2<Double>, known: Known? = nil, steady: Bool = false,
                        glide: Bool = false, touch: Bool = false) -> Bool {
        guard let g = gridAt(at) else { return false }
        let gw = warp(g)
        let pointed = floorCell(gw)
        let e = 1e-6
        func within(_ c: SIMD2<Int>) -> Bool {
            gw.x > Double(c.x) - e && gw.x < Double(c.x + 1) + e
                && gw.y > Double(c.y) - e && gw.y < Double(c.y + 1) + e
        }
        if let dive, !dive.onward, within(dive.pick) || within(dive.pointed) {
            // (Pointed at again: it steers to the allowed point of the glyph
            // nearest there.)
            if within(dive.pick) {
                steer(gw - SIMD2(Double(dive.pick.x), Double(dive.pick.y)))
            }
            return false
        }
        let previous = dive
        let tau = dive.map { at_($0).tau } ?? 0
        let anchor = offsetOf(at)
        let edge = 0.1 / warpScale(g)
        let path = glide ? plan(edge, .zero, tau, steady) : planFor(edge, anchor, tau, steady)
        let carrying = glide && previous != nil
        let motion = flightMotion()
        let d = Dive(id: nextId, pick: pointed, anchor: anchor, from: g, tau0: tau,
                     snap: max(0.05, settings.snap) * path.tauIn, path: path,
                     u: tau / path.length, aimed: false, began: now, steady: steady,
                     glide: glide, carrying: carrying)
        d.pointed = pointed
        d.lastAt = at
        nextId += 1
        dive = d
        reseedB = true
        takeOver(d, previous, tau)
        if let flight, !flight.steady { fly(motion) }
        if let known {
            aimInto(d, known.cell, known.info,
                    gw - SIMD2(Double(known.cell.x), Double(known.cell.y)))
        } else {
            checkLit(d, previous, reachOf(touch))
        }
        return true
    }

    private func checkLit(_ picked: Dive, _ previous: Dive?, _ reach: Double) {
        askCells { [weak self] in
            guard let self, self.dive === picked else { return }
            let g = self.warp(picked.from)
            var best: (cell: SIMD2<Int>, info: CellInfo, d: Double)?
            let n = Int(ceil(reach)) + 1
            for dy in -n...n {
                for dx in -n...n {
                    let cell = picked.pointed &+ SIMD2(dx, dy)
                    guard let info = self.cellInfo(cell), self.pickable(info) else { continue }
                    let cx = Double(cell.x), cy = Double(cell.y)
                    let d = hypot(max(0, cx - g.x, g.x - cx - 1), max(0, cy - g.y, g.y - cy - 1))
                    if d > reach { continue }
                    if best == nil || d < best!.d { best = (cell, info, d) }
                }
            }
            guard let best else {
                if self.depths == nil || self.cells == nil { return }
                guard let previous else {
                    self.dive = nil
                    self.flight = nil
                    return
                }
                let tau = self.at_(picked).tau
                let motion = self.flightMotion()
                previous.u = tau / previous.path.length
                self.dive = previous
                self.takeOver(previous, picked, tau)
                if let flight = self.flight, !flight.steady { self.fly(motion) }
                return
            }
            let local = SIMD2(min(1, max(0, g.x - Double(best.cell.x))),
                              min(1, max(0, g.y - Double(best.cell.y))))
            // (A glyph clicked is first gone through near its upper middle, on
            // the side clicked.)
            self.aimInto(picked, best.cell, best.info, local, first: true)
        }
    }

    private func aimInto(_ d: Dive, _ cell: SIMD2<Int>, _ info: CellInfo, _ near: SIMD2<Double>,
                         first: Bool = false) {
        guard let shape = info.shape else { return }
        let w = at_(d)
        d.pick = cell
        d.glyph = shape
        d.raw = info.raw
        d.symbol = info.symbol
        d.letter = info.letter
        d.aimed = true
        chosenTint = info.tint
        let spot = first ? shape.firstPoint(x: near.x) : shape.nearestPoint(to: near)
        d.spot = spot
        let point = SIMD2(Double(cell.x), Double(cell.y)) + spot.at
        if w.through {
            d.aim = unwarp(point, near: d.aim)
            d.from = d.aim
            return
        }
        let old = d.copy()
        old.span = centreSpan(d)
        let motion = d === dive ? flightMotion() : (0, 0)
        d.from = aimOf(d, w.tau)
        d.tau0 = w.tau
        d.aim = unwarp(point, near: d.from)
        // (As deep as the point aimed at is: a floating bar's may be less than
        // the glyph's deepest.)
        let edge = spot.depth / warpScale(d.aim)
        d.path = d.glide ? plan(edge, .zero, w.tau, d.steady)
            : planFor(edge, d.anchor, w.tau, d.steady, d.c0)
        d.snap = max(0.05, settings.snap) * d.path.tauIn
        d.u = w.tau / d.path.length
        if d.span == nil { d.span = centreSpan(d) }
        takeOver(d, old, w.tau)
        if d === dive, let flight, !flight.steady { fly(motion) }
    }

    private static let thin = 0.1

    /// For the auto-dive: a glyph in the middle three quarters of the screen,
    /// neither too bright nor too dark, with strokes deep enough to fly
    /// through, at random among those, nearer the middle more likely.
    private func choose() -> Known? {
        let view = camera()
        guard !view.through, let cells, depths != nil else { return nil }
        let hw = 0.75 * geo.width / 2 / big, hh = 0.75 * geo.height / 2 / big
        var seen: [(cell: SIMD2<Int>, info: CellInfo, weight: Double)] = []
        var top = 0.0
        for y in 0..<cells.rows {
            for x in 0..<cells.columns {
                let c = unwarp(SIMD2(Double(x) + 0.5, Double(y) + 0.5), near: view.x)
                let uv = vuvOf((c - view.x) * view.za)
                let ru = (uv.x - 0.5) / hw, rv = (uv.y - 0.5) / hh
                if abs(ru) > 1 || abs(rv) > 1 { continue }
                let cell = SIMD2(x, y)
                guard let info = cellInfo(cell) else { continue }
                top = max(top, info.lit)
                if !pickable(info) { continue }
                if let dive, cell == dive.pick || cell == dive.pointed { continue }
                seen.append((cell, info, 1.5 - hypot(ru, rv) / 2))
            }
        }
        if top < 0.1 || seen.isEmpty { return nil }
        let lo = max(Self.lit, min(settings.autoMin, settings.autoMax - 0.01) * top)
        let hi = settings.autoMax * top
        let banded = seen.filter { $0.info.lit >= lo && $0.info.lit <= hi }
        let deepest = banded.map { $0.info.shape!.depth }.max() ?? 0
        let found = banded.filter { $0.info.shape!.depth >= min(Self.thin, 0.8 * deepest) }
        guard var picked = found.last else { return nil }
        var r = Double.random(in: 0..<1) * found.reduce(0) { $0 + $1.weight }
        for c in found {
            r -= c.weight
            if r <= 0 { picked = c; break }
        }
        // Pointed at its first point: near its upper middle, in the middle of
        // the deepest there.
        let p = picked.info.shape!.firstPoint(x: 0.5).at
        let point = unwarp(SIMD2(Double(picked.cell.x), Double(picked.cell.y)) + p, near: view.x)
        return Known(cell: picked.cell, info: picked.info, at: vuvOf((point - view.x) * view.za))
    }

    /// How far the dive has come to rest, by how big the glyphs have grown on
    /// the screen: the rain slowing to a stop by Freeze at.
    private func settling(_ z: Double) -> Double {
        let rest = normalPx / big
        let from = log(1.1 * rest)
        let to = max(from + log(1.09), log(max(1e-6, settings.freezeSize)))
        return Self.smooth(from, to, log(rest * max(1, z)))
    }

    /// How fast the glyph picked still changes: with Freeze, not at all; else
    /// slowing with the rain to a stop. Once stopped it is read again.
    private func cycleOf(_ d: Dive) -> Double {
        let w = at_(d)
        if w.through || settings.freeze { return 0 }
        return 1 - settling(exp(w.la))
    }

    private func settle() {
        guard let dive, dive.glyph != nil, !dive.settled, cycleOf(dive) <= 0 else { return }
        dive.settled = true
        if !settings.freeze { lookAgain(dive) }
    }

    /// Reads the glyph picked again, and if it is not the one aimed at, aims
    /// at the one it is.
    private func lookAgain(_ d: Dive) {
        askCells { [weak self] in
            guard let self, self.dive === d, !self.at_(d).through else { return }
            guard let info = self.cellInfo(d.pick), self.pickable(info) else {
                if self.flight?.steady == true { d.onward = true }
                return
            }
            let w = self.warp(d.aim)
            if info.shape?.points != d.glyph?.points {
                self.aimInto(d, d.pick, info,
                             w - SIMD2(Double(d.pick.x), Double(d.pick.y)))
            }
        }
    }

    private func arrive() {
        linger = nil
        if settings.front, settings.linger > 0, let dive {
            let tauEnd = dive.path.length
            let fade = frontFade(dive.path, tauEnd)
            if fade.to > tauEnd {
                linger = Linger(at: now, tauEnd: tauEnd, rate: steadyRate(), fade: fade,
                                zf: frontZoom(tauEnd), shift: frontShiftOf(dive, dive.aim),
                                turn: turnAt(dive.aim), seed: seedB,
                                made: SIMD3(Double(seedA % 30000), Double(dive.pick.x),
                                            Double(dive.pick.y)))
            }
        }
        glowOn = nil
        if let dive {
            let fade = glowFade(dive.path, dive.path.length)
            if fade.to > dive.path.length { glowOn = (fade, dive.path.length, max(0, dive.raw)) }
            let kept = dive.copy()
            kept.isBack = true
            kept.next = nil
            back.append((seedA, kept))
            if back.count > 40 { back.removeFirst() }
        }
        let next = dive?.next
        pending = .arrive
        seedA = seedB
        seedB = nextSeed
        nextSeed += 1
        reseedB = true
        shiftA = 0
        var steady = flight?.steady == true || flight?.carry == true ? flight : nil
        if steady?.steady == true, let dive, steady!.cross == nil {
            steady!.cross = (dive.path.length / dive.path.tauIn, dive.path.tauIn)
        }
        arrivedAt = now
        dive = nil
        flight = nil
        restUntil = now + 1.5
        // The auto-dive carries straight on, at the same pace, into the rain
        // arrived at, heading for the screen's centre until it has found the
        // next glyph, then turning toward that one.
        if let steady {
            let g = home
            let path = plan(0.15, .zero, 0, true)
            let d = Dive(id: nextId, pick: floorCell(g), anchor: .zero, from: g, tau0: 0,
                         snap: max(0.05, settings.snap) * path.tauIn, path: path, u: 0,
                         aimed: true, began: now, steady: true, glide: true, carrying: false)
            nextId += 1
            d.onward = true
            d.next = next
            dive = d
            reseedB = true
            flight = steady
        }
    }

    /// Back out of the last arrival: the screen becomes the rain behind the
    /// glyph it came through, which is brought back as it was.
    private func unarrive() -> Bool {
        guard let last = back.popLast() else { return false }
        linger = nil
        glowOn = nil
        pending = .back
        seedB = seedA
        seedA = last.seed
        reseedA = true
        shiftA = 0
        let d = last.dive
        d.u = 1
        d.aimed = true
        d.settled = true
        d.onward = false
        dive = d
        askCells { [weak self] in
            guard let self, self.dive === d, d.letter == nil,
                  let info = self.cellInfo(d.pick), self.pickable(info) else { return }
            let w = self.warp(d.aim)
            if info.shape?.points != d.glyph?.points {
                self.aimInto(d, d.pick, info, w - SIMD2(Double(d.pick.x), Double(d.pick.y)))
            }
        }
        return true
    }

    private func setProgress(_ u: Double) {
        guard let dive else { return }
        dive.u = max(0, u)
        if dive.u >= 1 { arrive() }
        else if dive.u < 1e-9 && flight == nil { self.dive = nil }
    }

    // MARK: Flying

    private func fly(_ motion: (Double, Double) = (0, 0)) {
        let left = 1 - progress
        // (Set off quicker than the easing can start at, it's over sooner, so
        // it needn't slow at once.)
        let span = dive == nil ? 0 : max(1e-6, left * dive!.path.length)
        let duration = min(4 / max(0.05, settings.speed) * left,
                           motion.0 > 0 ? 2.5 * span / motion.0 : .infinity)
        let scale = dive == nil ? 0 : duration / span
        let m = max(0, min(2.5, motion.0 * scale))
        var a = motion.1 * scale * duration
        var i = 0
        while i < 20 && !forward(m, a) { a *= 0.7; i += 1 }
        if !forward(m, a) { a = 0 }
        flight = Flight(steady: false, from: progress, t: 0, duration: duration, m: m, a: a)
    }

    private func forward(_ m: Double, _ a: Double) -> Bool {
        for i in 1..<40 where easedSlope(m, a, Double(i) / 40) < 0 { return false }
        return true
    }

    private func eased(_ m: Double, _ a: Double, _ s: Double) -> Double {
        m * s * (1 - s) * (1 - s) * (1 - s) * (1 + 3 * s)
            + a * 0.5 * s * s * (1 - s) * (1 - s) * (1 - s)
            + s * s * s * (10 - 15 * s + 6 * s * s)
    }

    private func easedSlope(_ m: Double, _ a: Double, _ s: Double) -> Double {
        m * (1 - 18 * s * s + 32 * s * s * s - 15 * s * s * s * s)
            + a * (s - 4.5 * s * s + 6 * s * s * s - 2.5 * s * s * s * s)
            + 30 * s * s * (1 - s) * (1 - s)
    }

    private func easedCurve(_ m: Double, _ a: Double, _ s: Double) -> Double {
        m * (-36 * s + 96 * s * s - 60 * s * s * s)
            + a * (1 - 9 * s + 18 * s * s - 10 * s * s * s)
            + 60 * s * (1 - s) * (1 - 2 * s)
    }

    private func flightMotion() -> (Double, Double) {
        if let flight, flight.carry {
            return (carryRate(flight), (carryRate(flight, flight.t + 1e-4) - carryRate(flight)) / 1e-4)
        }
        guard let flight, !flight.steady, let dive else { return (0, 0) }
        let T = max(0.01, flight.duration)
        let s = min(1, flight.t / T)
        let k = (1 - flight.from) * dive.path.length / T
        return (k * easedSlope(flight.m, flight.a, s), k / T * easedCurve(flight.m, flight.a, s))
    }

    /// The auto-dive's pace: about four seconds ÷ Speed for a dive into the
    /// screen's centre.
    private func steadyRate() -> Double {
        max(0.05, settings.speed) * plan(0.15).length / 4
    }

    private func slowTo() -> Double {
        min(settings.autoSlowFrom + 0.95, max(settings.autoSlowFrom + 0.01, settings.autoSlowTo))
    }

    private func crossingAt(_ f: Flight?) -> Double {
        if let cross = f?.cross { return cross.q }
        guard let dive else { return 0 }
        let tau = at_(dive).tau
        return tau / tauInAt(dive.path, tau)
    }

    private func slowing(_ f: Flight?) -> Double {
        guard let f, f.steady, settings.autoSlow > 0 else { return 1 }
        let from = settings.autoSlowFrom, to = slowTo(), mid = (from + to) / 2
        let q = crossingAt(f)
        let dip = q < mid ? Self.smoother(from, mid, q) : 1 - Self.smoother(mid, to, q)
        return 1 - max(0, min(0.95, settings.autoSlow)) * dip
    }

    private func glowFade(_ path: Path, _ tau: Double) -> (from: Double, to: Double) {
        let tauIn = tauInAt(path, tau)
        let to = max(1e-3, (settings.colourTo + max(0, settings.glowFade)) * tauIn)
        return (min(settings.colourFrom * tauIn, to - 1e-3), to)
    }

    private func glowLeft(_ fade: (from: Double, to: Double), _ tau: Double) -> Double {
        let x = max(0, min(1, (tau - fade.from) / (fade.to - fade.from)))
        let w = 0.15
        let f = x < w ? x * x / (2 * w * (1 - w))
            : x > 1 - w ? 1 - (1 - x) * (1 - x) / (2 * w * (1 - w))
            : (x - w / 2) / (1 - w)
        return 1 - f
    }

    private func flashAt(_ t: Double) -> Double {
        t < 0 ? 0 : t < 0.06 ? Self.smooth(0, 0.06, t) : 1 - Self.smooth(0.06, 0.5, t)
    }

    /// Waiting a frame or two for the glyph's cell to be read, to aim it.
    private func aiming() -> Bool {
        guard let dive else { return false }
        return !dive.aimed && now - dive.began < 0.3 && !((flight?.m ?? 0) > 0)
    }

    private func autoLook() {
        guard dive == nil, settings.auto, settings.on else { return }
        if let chosen = choose(), pickAt(chosen.at, known: chosen, steady: true, glide: true) {
            flight = Flight(steady: true)
        } else {
            restUntil = now + 0.1
        }
    }
    private var autoLookAsked = false

    /// A click flies into the glyph clicked; part way in, a click on another
    /// glyph picks that one instead. With the auto-dive on, the auto-dive flies
    /// into it at its own pace and carries on from there.
    func tap(at: SIMD2<Double>, touch: Bool = false) {
        guard settings.on else { return }
        if pickNext(at) { return }
        if settings.auto {
            let moving = flight?.steady == true && dive != nil
            pickAt(at, steady: true, glide: true, touch: touch)
            if dive != nil && !moving { flight = Flight(steady: true) }
            return
        }
        restUntil = now + 4
        let moving = flight != nil && flight?.steady == false
        pickAt(at, touch: touch)
        if dive != nil && !moving { fly() }
    }

    /// Scroll or pinch about a point of the screen (vUV): `k` is how much it
    /// zooms by. In, into the glyph there; out, back the way it came, and on
    /// past arriving into the rain come through. With Smooth wheel, `notch`
    /// steps glide in.
    func zoomBy(at: SIMD2<Double>, _ k: Double, notch: Bool = false) {
        guard settings.on, k > 0, k != 1 else { return }
        if notch, settings.wheelSmooth {
            let logK = log(k)
            if glideLeft != 0, (glideLeft > 0) != (logK > 0) { glideLeft = 0 }
            glideLeft += logK
            glideAt = at
            return
        }
        zoomNow(at: at, k)
    }

    private func zoomNow(at: SIMD2<Double>, _ k: Double) {
        // (While a click's dive hurries on into the next glyph it picked,
        // zooming in moves the point picked, instead of the dive.)
        if k > 1, let dive, flight?.carry == true {
            if dive.next != nil, early { dive.next = behindAt(at) }
            return
        }
        flight = nil
        restUntil = now + 4
        if dive == nil {
            if k > 1 { pickAt(at) } else if !unarrive() { return }
            if dive == nil { return }
        } else if k > 1, let lastAt = dive?.lastAt, simd_distance(at, lastAt) > 0.004 {
            pickAt(at)
        }
        guard let d = dive else { return }
        d.lastAt = at
        setProgress(d.u + log(k) / d.path.length)
    }

    // MARK: Steering, and picking the next glyph early

    /// Steering (Hugo, 8 Dec 2026): the glyph dived into, clicked again (or
    /// scrolled or pinched over at another point of it), turns the dive to its
    /// allowed point nearest there, as smoothly as a turn to another glyph. Only
    /// while the glyph is aimed, and still fits on the screen: from when the
    /// next can be picked early, a click on it picks in the rain behind instead.
    private func steer(_ near: SIMD2<Double>) {
        guard let d = dive, let glyph = d.glyph, d.aimed, !d.onward, !early else { return }
        let w = at_(d)
        if w.through || w.tau > 0.8 * tauInAt(d.path, w.tau) { return }
        if glyph.nearestPoint(to: near) == d.spot { return }
        let info = CellInfo(lit: 1, raw: d.raw, shape: glyph, fixed: d.letter == nil,
                            symbol: d.symbol, letter: d.letter, tint: chosenTint)
        aimInto(d, d.pick, info, near)
    }

    /// Picking the next glyph before arriving (Hugo, 8 Dec 2026): once the
    /// rain behind can be seen (past the front rain) and the chosen glyph fills
    /// at least `earlyShare` of the screen across or up, as last drawn, a click
    /// (or scroll or pinch) on the chosen glyph, or anywhere once through,
    /// picks the glyph of the rain behind there. That rain becomes the main
    /// rain on arriving, so the point is kept in its grid, the dive hurries on
    /// to arrive (a click's; the auto-dive keeps its pace) and carries straight
    /// on into it, as the auto-dive carries on into its next.
    private static let earlyShare = 0.7
    private var earlyNow = false
    private var early: Bool { dive != nil && earlyNow }

    /// The point of the rain behind the glyph at a point of the screen (vUV),
    /// in its own grid, flat: home + (offset − aim on the screen) / its zoom.
    private func behindAt(_ at: SIMD2<Double>) -> SIMD2<Double> {
        let view = camera()
        let zb = exp(view.where_.lb)
        return home + (offsetOf(at) - view.onScreen) / zb
    }

    /// Where a point of the main rain's grid (flat) is on the screen now (vUV).
    private func screenOf(_ g: SIMD2<Double>) -> SIMD2<Double> {
        let view = camera()
        return vuvOf((g - view.x) * view.za)
    }

    private func onPick(_ at: SIMD2<Double>) -> Bool {
        guard let dive, let g = gridAt(at) else { return false }
        return floorCell(warp(g)) == dive.pick
    }

    private func pickNext(_ at: SIMD2<Double>) -> Bool {
        guard early, settings.on, let dive else { return false }
        if !at_(dive).through && !onPick(at) { return false }
        dive.next = behindAt(at)
        if flight?.steady != true { hurry() }
        return true
    }

    /// A click's dive hurrying on to arrive, from the pace and acceleration it
    /// had, rising with no jolt over `rise` seconds to a pace that arrives
    /// within about `hurryTime` seconds (or the pace it had, if quicker), and
    /// kept to arrive: carried on past it into the next.
    private static let rise = 0.25
    private static let hurryTime = 0.6

    private func hurry() {
        guard let dive, flight?.carry != true else { return }
        let (r0, a0) = flight == nil ? (0, 0) : flightMotion()
        let left = (1 - dive.u) * dive.path.length
        let tau = at_(dive).tau
        dive.path.hurry = (tau, max(1e-3, 0.5 * (dive.path.length - tau)))
        flight = Flight(steady: false, carry: true, r0: r0, a0: a0,
                        r1: max(r0, left / Self.hurryTime, steadyRate()))
    }

    /// The hurrying pace (in the path's time a second).
    private func carryRate(_ f: Flight, _ t: Double? = nil) -> Double {
        let x = min(1, (t ?? f.t) / Self.rise)
        return f.r0 + f.a0 * Self.rise * x * (1 - x) * (1 - x) * (1 - x)
            + (f.r1 - f.r0) * Self.smoother(0, 1, x)
    }

    /// Flying on into a new rain, the glyph to turn toward: the one picked
    /// early, or the auto-dive's own; looked for every frame till one's found
    /// (the first look after arriving can come back dark, the frame the rain
    /// is handed over). A click's flight takes over from the hurry once it's
    /// picked.
    private func lookOnward() {
        guard let carrying = dive, carrying.onward, !carrying.looking else { return }
        carrying.looking = true
        askCells { [weak self] in
            guard let self, self.dive === carrying else { return }
            carrying.looking = false
            let next = carrying.next
            carrying.next = nil
            let steady = self.flight?.steady == true
            if let next {
                self.pickAt(self.screenOf(next), steady: steady, glide: true, touch: true)
                return
            }
            if let chosen = self.choose(),
               self.pickAt(chosen.at, known: chosen, steady: steady, glide: true) {
                carrying.onward = false
            }
        }
    }

    // MARK: Each frame

    func configure(on: Bool, auto: Bool, config: MatrixConfig, columns: Int) {
        let c = max(2, config.diveColumns.rounded())
        let polar = config.isPolar
        let slant = polar ? 0 : config.slant
        if Double(columns) != N || c != C || !on || config.glyphHeightToWidth != geo.ghw
            || slant != geo.slant || polar != geo.polar {
            N = Double(columns)
            C = c
            geo.ghw = config.glyphHeightToWidth
            geo.slant = slant
            geo.polar = polar
            dive = nil
            flight = nil
            back = []
            linger = nil
            glowOn = nil
        }
        F = config.madeOfRain && config.diveFront ? max(3, config.madeColumns.rounded()) : C
        let speed = max(0.05, config.diveSpeed)
        if var f = flight, !f.steady, speed != max(0.05, settings.speed) {
            let k = max(0.05, settings.speed) / speed
            f.duration *= k
            f.t *= k
            flight = f
        }
        settings.on = on
        settings.auto = auto
        settings.speed = config.diveSpeed
        settings.slow = config.diveSlow
        settings.hold = config.diveHold
        settings.floor = config.diveFloor
        settings.autoMin = config.diveAutoMin
        settings.autoMax = config.diveAutoMax
        settings.flash = max(0, config.diveFlash)
        settings.freeze = config.diveFreeze
        settings.freezeSize = config.diveFreezeSize
        settings.open = config.diveOpen
        settings.parallax = config.diveParallax
        settings.centring = config.diveCentring
        settings.snap = config.diveSnap
        settings.settle = config.diveSettle
        settings.glow = config.diveGlow
        settings.sheetParallax = config.diveSheetParallax
        settings.front = config.diveFront
        settings.fadeStart = config.diveFrontFadeStart
        settings.fadeLength = config.diveFrontFadeLength
        settings.linger = max(0, config.diveFrontLinger)
        settings.innerAt = config.diveInnerAt
        settings.colourFrom = config.diveColourFrom
        settings.colourTo = config.diveColourTo
        settings.glowFade = config.diveGlowFade
        settings.autoSlow = config.diveAutoSlow
        settings.autoSlowFrom = max(0, config.diveAutoSlowFrom)
        settings.autoSlowTo = max(0, config.diveAutoSlowTo)
        settings.wheelSmooth = config.diveWheelSmooth
        settings.wheelGlide = max(0.02, config.diveWheelGlide)
        // The rain is made afresh with new settings, and its glyphs' shapes
        // worked out again; a dive under way looks again at its glyph.
        depths = nil
        if let dive, dive.glyph != nil { lookAgain(dive) }
    }

    func setGeometry(width: Double, height: Double, scale: Double) {
        geo.width = max(1, width)
        geo.height = max(1, height)
        geo.scale = max(0.5, scale)
    }

    /// `elapsed` is the frame's whole time, for the main rain's clock, which
    /// must be held back by all of it to hold still; `dt` the same, capped.
    func step(dt: Double, elapsed: Double) {
        now += dt
        guard settings.on else {
            dive = nil
            flight = nil
            rateA = 1
            return
        }
        // A wheel's notches gliding in: three time constants in Glide.
        if glideLeft != 0 {
            let step = glideLeft * (1 - exp(-dt / (settings.wheelGlide / 3)))
            let all = abs(glideLeft - step) < 0.002
            let k = all ? glideLeft : step
            glideLeft -= k
            if all { glideLeft = 0 }
            if k != 0 { zoomNow(at: glideAt, exp(k)) }
        }
        if var f = flight, f.carry, let d = dive {
            // A click's dive hurrying on into the next glyph picked early.
            let rate = carryRate(f)
            f.t += dt
            flight = f
            setProgress((at_(d).tau + rate * dt) / d.path.length)
            lookOnward()
        } else if var f = flight, f.steady, let d = dive {
            let step = steadyRate() * slowing(f) * dt
            if var cross = f.cross {
                cross.q += step / cross.tauIn
                f.cross = cross.q >= slowTo() ? nil : cross
                flight = f
            }
            setProgress((at_(d).tau + step) / d.path.length)
            // Carrying on into a new rain, it looks for the glyph to turn toward.
            lookOnward()
        } else if var f = flight, dive != nil, !aiming() {
            f.t += dt
            flight = f
            let t = min(1, f.t / max(0.01, f.duration))
            setProgress(t >= 1 ? 1 : f.from + (1 - f.from) * eased(f.m, f.a, t))
            if flight != nil, t >= 1 { flight = nil }
            // (Carried on into a new rain, with no glyph near the one picked
            // early lit, it finds another.)
            lookOnward()
        } else if settings.auto, dive == nil, now >= restUntil, !autoLookAsked {
            autoLookAsked = true
            askCells { [weak self] in
                self?.autoLookAsked = false
                self?.autoLook()
            }
        }
        if var glow = glowOn {
            glow.tau += steadyRate() * (flight?.steady == true ? slowing(flight) : 1) * dt
            glowOn = glowLeft(glow.fade, glow.tau) <= 0 ? nil : glow
        }
        rateA = 1 - settings.slow * settling(zoom())
        settle()
        shiftA += elapsed * (1 - rateA)
    }

    /// Whether B (or A, backing out) is to be dealt afresh this frame.
    func takeReseeds() -> (a: Bool, b: Bool) {
        defer { reseedA = false; reseedB = false }
        return (reseedA, reseedB)
    }

    /// Which rain is to be handed to which this frame; asking clears it.
    func takePending() -> Pending? {
        defer { pending = nil }
        return pending
    }

    var arrivals: Int { back.count }

    // MARK: What the picture needs

    struct Frame {
        /// A dive under way, so the picture is zoomed at all.
        var active = false
        var through = false
        /// The main rain's point at the screen's centre, in cells, and its zoom.
        var centre = SIMD2<Double>(0, 0)
        var za = 1.0
        var zb = 1.0
        var aim = SIMD2<Double>(0, 0)
        /// Where the aim is on the screen, in main cells from its centre.
        var aimOnScreen = SIMD2<Double>(0, 0)
        var home = SIMD2<Double>(0, 0)
        var pick = SIMD2<Int>(-1, -1)
        var open = 0.0
        var bright = 0.0
        var fill = 1.0
        var chosenFill = 0.0
        /// The chosen glyph's glow, its own colour shown with the rain in it.
        var chosenGlow = 0.0
        var flash = 0.0
        var floor = 0.35
        var glow = 1.0
        var cellPx = 1.0
        var normalPx = 1.0
        var columns = 40.0
        var glyphColumns = 40.0
        var seedA = 0
        var seedB = 1
        /// The faux 3D sheets' powers of their world's zoom: middle, back, front.
        var powers = SIMD3<Double>(0.8, 0.65, 1.25)
        /// The front sheet: gone while flown past, back over a moment after.
        var nearIn = 1.0
        /// The front rain: how much of it is left, its zoom, its shift and turn.
        var front = 0.0
        var zf = 1.0
        var frontShift = SIMD2<Double>(0, 0)
        var frontTurn = matrix_identity_double2x2
        /// How much of the world behind shows in the chosen glyph, against the
        /// front rain.
        var inner = 1.0
        /// The front rain lingering over the rain arrived at.
        var linger: (front: Double, zf: Double, aimOnScreen: SIMD2<Double>,
                     shift: SIMD2<Double>, turn: simd_double2x2, seed: Int,
                     made: SIMD3<Double>)?
        /// The chosen glyph's own colour washed over the rain arrived at.
        var wash = 0.0
        /// The chosen glyph's raw brightness, for the light it washes over.
        var chosenRaw: Float = 0
        /// The chosen glyph's colour: its tint table entry, and how much.
        var chosenTint = SIMD2<Float>(0, 0)
        /// The front rain's made-of-rain seed: the main rain's, and the glyph.
        var made = SIMD3<Double>(0, 0, 0)
        /// The old screen's raster: the main rain's zoom, how far the point that
        /// was at the centre has moved (vUV), and how much is still painted on it.
        var rasterZoom = 1.0
        var rasterShift = SIMD2<Double>(0, 0)
        var rasterShare = 1.0
        /// The glyph held: its cell, its raw brightness floor (or below 0 for
        /// none), whether it stops changing, and its glyph to put back.
        var heldCell = SIMD2<Int>(-1, -1)
        var heldFloor: Float = -1
        var heldFreeze = true
        var heldSymbol = -1
        var shiftA = 0.0
        var rateA = 1.0
        /// The chosen glyph's cell on the screen, in pixels from the top left
        /// (x, y, width, height): the only place the world behind it shows
        /// until it is gone through. Nil for all of it (through, or polar).
        var pickBox: SIMD4<Double>?
        /// How much of the screen the sheets behind can still be seen in.
        var sheetsShow = 1.0
    }

    /// The grid the screen is sampled on for how much of it the sheets behind
    /// can still be seen in.
    private static let showColumns = 24
    private static let showRows = 14

    func frame() -> Frame {
        earlyNow = false
        var f = Frame()
        f.home = home
        f.centre = home
        f.aim = home
        f.normalPx = normalPx
        f.columns = max(1.01, C)
        f.glyphColumns = max(1.01, F)
        f.seedA = seedA
        f.seedB = seedB
        f.floor = settings.floor
        f.glow = settings.glow
        f.shiftA = shiftA
        f.rateA = rateA
        f.made = SIMD3(Double(seedA % 30000), 0, 0)
        f.chosenTint = chosenTint
        let p = settings.sheetParallax
        f.powers = SIMD3(1 - 0.4 * p, 1 - 0.7 * p, 1 + 0.5 * p)
        f.nearIn = Self.smooth(0, 1.2, now - arrivedAt)
        let view = camera()
        let w = view.where_
        if let glowOn {
            f.wash = glowLeft(glowOn.fade, glowOn.tau)
            f.chosenRaw = glowOn.raw
        }
        if let l = linger {
            let left = frontLeft(l.fade, l.tauEnd + (now - l.at) * l.rate)
            if left <= 0 || !settings.front {
                linger = nil
            } else {
                let g = view.through ? view.aim : view.x
                let z = view.through ? 1e9 : view.za
                f.linger = (left, min(1e12, l.zf * z), (home - g) * z, l.shift, l.turn,
                            l.seed, l.made)
            }
        }
        guard let dive else { return f }
        f.active = w.tau > 0
        f.centre = view.x
        f.aim = view.aim
        f.aimOnScreen = view.onScreen
        f.pick = dive.pick
        f.through = w.through
        f.za = min(1e9, exp(w.la))
        f.zb = exp(w.lb)
        f.nearIn = 1
        let approach = max(0, min(1, w.la / log(zEnd())))
        let inward = min(1, w.la / tauInAt(dive.path, w.tau))
        f.open = w.through ? 1 : Self.smooth(settings.open, settings.open + 0.12, approach)
            * (w.tau > 0 ? 1 : 0)
        f.bright = w.through ? 1 : Self.smooth(0.6, 0.8, f.za / zEnd())
        f.fill = w.through ? 0 : 1 - Self.smooth(0, 1, inward)
        let from = min(settings.colourFrom, settings.colourTo - 1e-3)
        f.chosenFill = w.through ? 0 : 1 - Self.smooth(from, settings.colourTo, inward)
        f.chosenGlow = glowLeft(glowFade(dive.path, w.tau), max(0, w.tau))
        f.inner = settings.front ? 1 - Self.smooth(0, max(1e-3, settings.innerAt), f.chosenFill) : 1
        if settings.front { f.front = frontLeft(frontFade(dive.path, w.tau), w.tau) }
        f.zf = frontZoom(w.tau)
        f.frontShift = frontShiftOf(dive, view.aim)
        f.frontTurn = turnAt(view.aim)
        f.made = SIMD3(Double(seedA % 30000), Double(dive.pick.x), Double(dive.pick.y))
        f.flash = dive.onward ? 0 : settings.flash * flashAt(now - dive.began)
        f.chosenRaw = max(0, dive.raw)
        f.cellPx = normalPx * f.za
        let moved = vuvOf(view.x - home)
        f.rasterZoom = f.za
        f.rasterShift = moved - 0.5
        f.rasterShare = w.through ? 0 : settings.front ? 1 - f.inner : f.fill
        // Where the chosen glyph's cell is on the screen: its edges followed
        // round the polar curve, a few points each.
        var share = 0.0
        if !w.through {
            var lo = SIMD2<Double>(.infinity, .infinity), hi = -lo
            let cell = SIMD2(Double(dive.pick.x), Double(dive.pick.y))
            for i in 0...4 {
                let t = Double(i) / 4
                for corner in [SIMD2(t, 0), SIMD2(t, 1), SIMD2(0, t), SIMD2(1, t)] {
                    let c = geo.polar ? unwarp(cell + corner, near: dive.aim) : cell + corner
                    let v = vuvOf((c - view.x) * f.za)
                    let px = SIMD2((v.x - 0.5) * big + geo.width / 2,
                                   (v.y - 0.5) * big + geo.height / 2)
                    lo = simd_min(lo, px)
                    hi = simd_max(hi, px)
                }
            }
            if (lo + hi).x.isFinite, (lo + hi).y.isFinite {
                share = max((hi.x - lo.x) / geo.width, (hi.y - lo.y) / geo.height)
                if !geo.polar {
                    f.pickBox = SIMD4(lo.x - 2, lo.y - 2, hi.x - lo.x + 4, hi.y - lo.y + 4)
                }
            }
        }
        // (Whether the next glyph can be picked in the rain behind: pickNext.)
        earlyNow = !dive.onward && (w.through || (f.inner >= 0.5 && share >= Self.earlyShare))
        // How much of the screen the faux 3D sheets behind the main rain can
        // still be seen in: all but where the chosen glyph's strokes, opened,
        // cover it (other glyphs counted as letting them through, so it's never
        // less than the truth), sampled on a grid of the screen.
        if w.through {
            f.sheetsShow = 0
        } else if f.open > 0, let shape = dive.glyph {
            var covered = 0
            let cell = SIMD2(Double(dive.pick.x), Double(dive.pick.y))
            for j in 0..<Self.showRows {
                for i in 0..<Self.showColumns {
                    let at = SIMD2(0.5 + ((Double(i) + 0.5) / Double(Self.showColumns) - 0.5)
                                    * geo.width / big,
                                   0.5 + ((Double(j) + 0.5) / Double(Self.showRows) - 0.5)
                                    * geo.height / big)
                    let uv = warp(view.x + offsetOf(at) / f.za) - cell
                    guard uv.x >= 0, uv.x < 1, uv.y >= 0, uv.y < 1 else { continue }
                    let n = shape.size
                    if shape.inside[min(n - 1, Int(uv.y * Double(n))) * n
                                    + min(n - 1, Int(uv.x * Double(n)))] {
                        covered += 1
                    }
                }
            }
            f.sheetsShow = 1 - f.open * Double(covered) / Double(Self.showColumns * Self.showRows)
        }
        if dive.glyph != nil {
            f.heldCell = dive.pick
            f.heldFreeze = cycleOf(dive) <= 0
            if dive.raw >= 0 { f.heldFloor = Float(settings.hold) * dive.raw }
            if dive.isBack, cycleOf(dive) <= 0 { f.heldSymbol = dive.symbol }
        }
        return f
    }
}
