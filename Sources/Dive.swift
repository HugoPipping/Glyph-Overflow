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
/// just like the one it left. Then it can dive again.
///
/// The geometry: the main rain A is a plane at distance 1 from the camera at
/// the start, the rains behind the glyphs a plane at distance C ("Columns":
/// that many of their columns fit across a glyph at the start). The path is
/// planned in the logarithm of the zoom, so the glyph grows at a steady rate.
///
/// Two real rains take turns: A, the main rain, and B, the rain behind the
/// picked glyph, each with its own seed; the other glyphs' rains are worked out
/// in the shader. Arriving, B's state is handed to A and B is dealt afresh, so
/// the screen is the main rain again.
///
/// Kept apart from the renderer, which is made afresh whenever a setting
/// changes, so a dive under way carries on.
///
/// Coordinates differ from the web's in one way: **y runs down**, as the rain's
/// `uv` and its state textures do here (row 0 at the top). Cells are main grid
/// cells; a point of the screen is in "vUV", the square as wide as the screen's
/// longer side, centred on it, 0 at its top left.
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
        var autoMin = 0.3
        var autoMax = 0.75
        var colourFrom = 0.0
        var colourTo = 1.0
        var glowFade = 0.08
        var autoSlow = 0.5
        var autoSlowFrom = 0.75
        var autoSlowTo = 1.25
        var flash = 1.0
        var sheetParallax = 0.5
    }

    private(set) var settings = Settings()

    // MARK: State

    private var N = 80.0
    private var C = 40.0
    struct Geometry: Equatable {
        var width = 1.0
        var height = 1.0
        var slant = 0.0
        var ghw = 1.0
        /// Pixels to a point, for how far a click may be from a glyph.
        var scale = 1.0
    }
    private var geo = Geometry()

    /// The rains' seeds: A on screen, B inside the glyph dived into.
    private(set) var seedA = 0
    private(set) var seedB = 1
    private var nextSeed = 2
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
    }

    struct Where {
        var la: Double
        var lb: Double
        var through: Bool
        var tau: Double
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
        var glyph: GlyphShape?
        var span: Double?
        /// The chosen glyph's raw drop brightness when picked, for Hold.
        var raw: Float = -1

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
            d.glyph = glyph
            d.span = span
            d.raw = raw
            return d
        }
    }

    struct Flight {
        var steady: Bool
        var from = 0.0
        var t = 0.0
        var duration = 0.0
        var m = 0.0
        var a = 0.0
        var cross: (q: Double, tauIn: Double)?
    }

    private(set) var dive: Dive?
    private var flight: Flight?
    /// "arrive", for the renderer to hand B's rain to A.
    private var pendingArrive = false
    private var reseedB = false
    private var now = 0.0
    private var restUntil = 0.0
    private(set) var arrivedAt = -Double.infinity
    private var nextId = 1

    // MARK: The rain as last read

    /// One cell of the main rain as last read back: how lit it is (as shown,
    /// 0–1), its raw drop brightness, its glyph, and what kind of cell it is
    /// (the symbol pass's 0 rain, 1 letter, 2 blank, 3 text's glyph; +3 clock).
    struct Cells {
        let columns: Int
        let rows: Int
        let lit: [Float]
        let raw: [Float]
        let index: [Int]
        let kind: [Int]
    }

    private var cells: Cells?
    private var waiting: [() -> Void] = []
    private var depths: [GlyphShape?]?

    var wantsCells: Bool { !waiting.isEmpty }

    func takeCells(_ read: Cells) {
        cells = read
        let then = waiting
        waiting = []
        for f in then { f() }
    }

    func setDepths(_ table: [GlyphShape?]?) { depths = table }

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
    /// unzoomed: getUV's sums.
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

    private func gridAt(_ at: SIMD2<Double>) -> SIMD2<Double>? {
        let view = camera()
        if view.through { return nil }
        return view.x + offsetOf(at) / view.za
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
                    steady: steady, blend: nil)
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
        let f = path.steady ? x
            : (x * x * x - 2 * x * x + x) * path.slope + (-2 * x * x * x + 3 * x * x)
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
    }

    /// What a cell of the main rain shows, as last read: nil past the grid, or
    /// before anything has been read. Only the rain's own glyphs can be dived
    /// into for now; a message's letters and the clock's cannot.
    func cellInfo(_ cell: SIMD2<Int>) -> CellInfo? {
        guard let cells, let depths else { return nil }
        guard cell.x >= 0, cell.y >= 0, cell.x < cells.columns, cell.y < cells.rows else {
            return nil
        }
        let i = cell.y * cells.columns + cell.x
        let kind = cells.kind[i]
        let own = kind > 3 ? kind - 3 : kind
        let index = cells.index[i]
        var shape: GlyphShape?
        if (kind == 0 || own == 3), index >= 0, index < depths.count { shape = depths[index] }
        return CellInfo(lit: Double(cells.lit[i]), raw: cells.raw[i], shape: shape)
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
        let pointed = SIMD2(Int(floor(g.x)), Int(floor(g.y)))
        let e = 1e-6
        func within(_ c: SIMD2<Int>) -> Bool {
            g.x > Double(c.x) - e && g.x < Double(c.x + 1) + e
                && g.y > Double(c.y) - e && g.y < Double(c.y + 1) + e
        }
        if let dive, within(dive.pick) || within(dive.pointed) { return false }
        let previous = dive
        let tau = dive.map { at_($0).tau } ?? 0
        let anchor = offsetOf(at)
        let edge = 0.1
        let path = glide ? plan(edge, .zero, tau, steady) : planFor(edge, anchor, tau, steady)
        let carrying = glide && previous != nil
        let motion = flightMotion()
        let d = Dive(id: nextId, pick: pointed, anchor: anchor, from: g, tau0: tau,
                     snap: max(0.05, settings.snap) * path.tauIn, path: path,
                     u: tau / path.length, aimed: false, began: now, steady: steady,
                     glide: glide, carrying: carrying)
        nextId += 1
        dive = d
        reseedB = true
        takeOver(d, previous, tau)
        if let flight, !flight.steady { fly(motion) }
        if let known {
            aimInto(d, known.cell, known.info, g - SIMD2(Double(known.cell.x), Double(known.cell.y)))
        } else {
            checkLit(d, previous, reachOf(touch))
        }
        return true
    }

    private func checkLit(_ picked: Dive, _ previous: Dive?, _ reach: Double) {
        askCells { [weak self] in
            guard let self, self.dive === picked else { return }
            let g = picked.from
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
            self.aimInto(picked, best.cell, best.info, local)
        }
    }

    private func aimInto(_ d: Dive, _ cell: SIMD2<Int>, _ info: CellInfo, _ near: SIMD2<Double>) {
        guard let shape = info.shape else { return }
        let w = at_(d)
        d.pick = cell
        d.glyph = shape
        d.raw = info.raw
        d.aimed = true
        let p = shape.nearestPoint(to: near)
        let point = SIMD2(Double(cell.x), Double(cell.y)) + p
        if w.through {
            d.aim = point
            d.from = point
            return
        }
        let old = d.copy()
        old.span = centreSpan(d)
        let motion = d === dive ? flightMotion() : (0, 0)
        d.from = aimOf(d, w.tau)
        d.tau0 = w.tau
        d.aim = point
        d.path = d.glide ? plan(shape.depth, .zero, w.tau, d.steady)
            : planFor(shape.depth, d.anchor, w.tau, d.steady, d.c0)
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
                let c = SIMD2(Double(x) + 0.5, Double(y) + 0.5)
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
        let p = picked.info.shape!.nearestPoint(to: SIMD2(0.5, 0.5))
        let point = SIMD2(Double(picked.cell.x), Double(picked.cell.y)) + p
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

    private func arrive() {
        pendingArrive = true
        seedA = seedB
        seedB = nextSeed
        nextSeed += 1
        reseedB = true
        shiftA = 0
        var steady = flight?.steady == true ? flight : nil
        if steady != nil, let dive, steady!.cross == nil {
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
            let cell = SIMD2(Int(floor(g.x)), Int(floor(g.y)))
            let d = Dive(id: nextId, pick: cell, anchor: .zero, from: g, tau0: 0,
                         snap: max(0.05, settings.snap) * path.tauIn, path: path, u: 0,
                         aimed: true, began: now, steady: true, glide: true, carrying: false)
            nextId += 1
            d.onward = true
            dive = d
            reseedB = true
            flight = steady
        }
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
        let duration = 4 / max(0.05, settings.speed) * left
        let scale = dive == nil ? 0 : duration / max(1e-6, left * dive!.path.length)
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
        return 1 - settings.autoSlow * dip
    }

    private func glowLeft(_ path: Path, _ tau: Double) -> Double {
        let tauIn = tauInAt(path, tau)
        let to = max(1e-3, (settings.colourTo + max(0, settings.glowFade)) * tauIn)
        let from = min(settings.colourFrom * tauIn, to - 1e-3)
        let x = max(0, min(1, (max(0, tau) - from) / (to - from)))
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

    // MARK: Each frame

    func configure(on: Bool, auto: Bool, config: MatrixConfig, columns: Int) {
        let c = max(2, config.diveColumns.rounded())
        let slant = config.slant
        if Double(columns) != N || c != C || !on || config.glyphHeightToWidth != geo.ghw
            || slant != geo.slant {
            N = Double(columns)
            C = c
            geo.ghw = config.glyphHeightToWidth
            geo.slant = slant
            dive = nil
            flight = nil
        }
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
        // The rain is made afresh with new settings, and its glyphs' shapes
        // worked out again.
        depths = nil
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
        if var f = flight, f.steady, let d = dive {
            let step = steadyRate() * slowing(f) * dt
            if var cross = f.cross {
                cross.q += step / cross.tauIn
                f.cross = cross.q >= slowTo() ? nil : cross
                flight = f
            }
            setProgress((at_(d).tau + step) / d.path.length)
            // Carrying on into a new rain, it looks for the glyph to turn
            // toward, every frame till it finds one.
            if let carrying = dive, carrying.onward, !carrying.looking {
                carrying.looking = true
                askCells { [weak self] in
                    guard let self, self.dive === carrying else { return }
                    carrying.looking = false
                    if let chosen = self.choose(),
                       self.pickAt(chosen.at, known: chosen, steady: true, glide: true) {
                        carrying.onward = false
                    }
                }
            }
        } else if var f = flight, dive != nil, !aiming() {
            f.t += dt
            flight = f
            let t = min(1, f.t / max(0.01, f.duration))
            setProgress(t >= 1 ? 1 : f.from + (1 - f.from) * eased(f.m, f.a, t))
            if flight != nil, t >= 1 { flight = nil }
        } else if settings.auto, dive == nil, now >= restUntil, !autoLookAsked {
            autoLookAsked = true
            askCells { [weak self] in
                self?.autoLookAsked = false
                self?.autoLook()
            }
        }
        rateA = 1 - settings.slow * settling(zoom())
        shiftA += elapsed * (1 - rateA)
    }

    /// Whether B is to be dealt afresh this frame; asking clears it.
    func takeReseedB() -> Bool {
        defer { reseedB = false }
        return reseedB
    }

    /// Whether B's rain is to be handed to A this frame; asking clears it.
    func takeArrive() -> Bool {
        defer { pendingArrive = false }
        return pendingArrive
    }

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
        var flash = 0.0
        var floor = 0.35
        var cellPx = 1.0
        var normalPx = 1.0
        var columns = 40.0
        var seedA = 0
        var seedB = 1
        /// The faux 3D sheets' powers of the main rain's zoom: back, middle,
        /// front (deep-matrix's, by Sheet parallax).
        var powers = SIMD3<Double>(0.8, 0.65, 1.25)
        /// The front sheet: gone while flown past, back over a moment after.
        var nearIn = 1.0
        /// The sheets behind: back over a moment after arriving.
        var sheetsIn = 1.0
        /// The glyph held: its cell, its raw brightness floor (or below 0 for
        /// none), and whether it stops changing.
        var heldCell = SIMD2<Int>(-1, -1)
        var heldFloor: Float = -1
        var heldFreeze = true
        var shiftA = 0.0
        var rateA = 1.0
    }

    func frame() -> Frame {
        var f = Frame()
        f.home = home
        f.centre = home
        f.aim = home
        f.normalPx = normalPx
        f.columns = max(1.01, C)
        f.seedA = seedA
        f.seedB = seedB
        f.floor = settings.floor
        f.shiftA = shiftA
        f.rateA = rateA
        let p = settings.sheetParallax
        f.powers = SIMD3(1 - 0.4 * p, 1 - 0.7 * p, 1 + 0.5 * p)
        f.sheetsIn = Self.smooth(0, 1.2, now - arrivedAt)
        f.nearIn = f.sheetsIn
        let view = camera()
        let w = view.where_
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
        f.sheetsIn = 1
        let approach = max(0, min(1, w.la / log(zEnd())))
        let inward = min(1, w.la / tauInAt(dive.path, w.tau))
        f.open = w.through ? 1 : Self.smooth(settings.open, settings.open + 0.12, approach)
            * (w.tau > 0 ? 1 : 0)
        f.bright = w.through ? 1 : Self.smooth(0.6, 0.8, f.za / zEnd())
        f.fill = w.through ? 0 : 1 - Self.smooth(0, 1, inward)
        f.chosenFill = glowLeft(dive.path, w.tau)
        f.flash = dive.onward ? 0 : settings.flash * flashAt(now - dive.began)
        f.cellPx = normalPx * f.za
        if dive.glyph != nil {
            f.heldCell = dive.pick
            f.heldFreeze = settings.freeze
            if dive.raw >= 0 { f.heldFloor = Float(settings.hold) * dive.raw }
        }
        return f
    }
}
