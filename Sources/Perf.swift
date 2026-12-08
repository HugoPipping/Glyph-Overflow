import AppKit
import Metal
import QuartzCore

/// The performance box (deep-matrix's js/perf.js and js/probe.js): the frame
/// rate and where the time goes, live, in a box in a corner of the app's
/// window, in the rain's own colour, and a recording of it to copy and send.
///
/// The app only. The screensaver never shows the box, so nothing here runs in
/// it: a frame is timed only while the box is shown or a recording runs, and
/// otherwise the renderer pays one clock read a frame.
///
/// Where the web asks the browser for timer queries, which it may not offer,
/// the times on the graphics side here are Metal's own: while timing, the
/// renderer cuts its frame into a command buffer a part (the rain's state, the
/// world behind a dived glyph, the rain, bloom, colour, the tube, grain), and
/// each buffer says when the graphics card started and finished it. The web's
/// bottleneck test is left out: it guessed at what these times say outright.
final class PerfProbe {
    static let shared = PerfProbe()

    // MARK: Frames

    /// One frame, as timed. Its graphics times come in later, from Metal's
    /// threads, under `lock`.
    final class Frame {
        let id: Int
        let at: Double
        var gap: Double?
        var work = 0.0
        var cpu: [String: Double] = [:]
        var gpu: [String: Double] = [:]
        var waiting = 0
        var note = Note()
        init(id: Int, at: Double) { self.id = id; self.at = at }
    }

    /// What was drawn, as of a frame.
    struct Note {
        var drawable = SIMD2<Int>(0, 0)
        var rain = SIMD2<Int>(0, 0)
        var sheets = 0
        /// The world behind the chosen glyph, in pixels, while it is drawn.
        var world: SIMD2<Int>?
        var diving = false
        var through = false
        var zoom = 1.0
        var arrivals = 0
        /// How far into the dive, 0 to 1.
        var progress = 0.0
    }

    /// What doesn't change from frame to frame: set when a renderer is made.
    struct About {
        var columns = 0
        var glyphs = 0
        var mode = "flat"
        var fps = 60.0
        var resolution = 1.0
        var gpu = ""
        var tint = NSColor(red: 0.55, green: 1, blue: 0.6, alpha: 1)
    }

    struct Event {
        let at: Double
        let type: String
        let detail: String
    }

    final class Recording {
        let start: Double
        var end: Double?
        var stoppedBy = ""
        var frames: [Frame] = []
        var events: [Event] = []
        var about: About
        var link: String
        init(start: Double, about: About, link: String) {
            self.start = start; self.about = about; self.link = link
        }
    }

    private let lock = NSLock()
    /// The box is up.
    var shown = false
    private(set) var recording: Recording?
    private(set) var lastRecording: Recording?
    var about = About()

    private var nextId = 0
    private var lastDraw: Double?
    private var recent: [Frame] = []
    private var events: [Event] = []
    private var lastNote: Note?

    static let limit = 120.0

    var timing: Bool { shown || recording != nil }

    static func now() -> Double { CACurrentMediaTime() }

    /// The start of a frame drawn on screen: a frame to time, or nil when
    /// nothing is watching.
    func frameBegin() -> Frame? {
        let at = Self.now()
        let gap = lastDraw.map { (at - $0) * 1000 }
        lastDraw = at
        guard timing else { return nil }
        let f = Frame(id: nextId, at: at)
        nextId += 1
        // (A gap over half a second is the window hidden or paused, not a slow frame)
        f.gap = gap.flatMap { $0 < 500 ? $0 : nil }
        return f
    }

    /// The graphics card's time on a buffer, credited to a part of a frame.
    func timeGPU(_ buffer: MTLCommandBuffer, part: String, of frame: Frame) {
        lock.lock(); frame.waiting += 1; lock.unlock()
        buffer.addCompletedHandler { [weak self] cb in
            guard let self else { return }
            let ms = max(0, cb.gpuEndTime - cb.gpuStartTime) * 1000
            self.lock.lock()
            frame.gpu[part, default: 0] += ms
            frame.waiting -= 1
            self.lock.unlock()
        }
    }

    func frameEnd(_ f: Frame) {
        f.work = (Self.now() - f.at) * 1000
        noticeDive(f.note, at: f.at)
        recent.append(f)
        while let first = recent.first, first.at < f.at - 3 { recent.removeFirst() }
        if let r = recording {
            r.frames.append(f)
            if f.at - r.start > Self.limit { stopRecording("two minutes, the most kept") }
        }
    }

    // MARK: Events

    func event(_ type: String, _ detail: String = "") {
        let e = Event(at: Self.now(), type: type, detail: detail)
        events.append(e)
        if events.count > 400 { events.removeFirst() }
        recording?.events.append(e)
    }

    private func noticeDive(_ d: Note, at: Double) {
        defer { lastNote = d }
        guard let was = lastNote else { return }
        if d.diving, !was.diving { event("dive") }
        if !d.diving, was.diving, d.arrivals == was.arrivals { event("dive ended") }
        if d.through, !was.through { event("through the glyph") }
        if d.arrivals > was.arrivals { event("arrived", "arrivals \(d.arrivals)") }
        if d.arrivals < was.arrivals { event("backed out", "arrivals \(d.arrivals)") }
    }

    /// The settings as a link, to tell what a change changed.
    private var lastLink: [String: String]?
    func settingsChanged(link: String) {
        let now = Self.pairs(link)
        defer { lastLink = now }
        guard let was = lastLink, timing else { return }
        let keys = Set(now.keys).union(was.keys).filter { now[$0] != was[$0] }.sorted()
        guard !keys.isEmpty else { return }
        event("setting changed", keys.prefix(8).map { "\($0)=\(now[$0] ?? "(default)")" }
            .joined(separator: " "))
    }

    private static func pairs(_ link: String) -> [String: String] {
        var out: [String: String] = [:]
        for part in link.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1)
            out[String(kv[0])] = kv.count > 1 ? String(kv[1]) : ""
        }
        return out
    }

    // MARK: Recording

    func startRecording(link: String) {
        let start = Self.now()
        recording = Recording(start: start, about: about, link: link)
        recording?.events = events.filter { $0.at > start - 2 }
        event("recording started")
    }

    func stopRecording(_ why: String = "stopped") {
        guard let r = recording else { return }
        event("recording stopped", why)
        r.end = Self.now()
        r.stoppedBy = why
        lastRecording = r
        recording = nil
    }

    // MARK: The box's figures: the last second

    struct Summary {
        var fps = 0.0, low = 0.0, frame = 0.0, worst = 0.0
        var work = 0.0, workWorst = 0.0
        var cpu: [String: Double] = [:]
        var gpu: [String: Double]?
        var note = Note()
    }

    func summary() -> Summary? {
        let t = Self.now()
        var list = recent.filter { $0.at > t - 1 }
        if list.count < 2 { list = Array(recent.suffix(3)) }
        let gaps = list.compactMap(\.gap).sorted()
        guard list.count >= 2, !gaps.isEmpty else { return nil }
        var s = Summary()
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        s.fps = 1000 / mean
        s.low = 1000 / gaps[min(gaps.count - 1, Int(Double(gaps.count) * 0.99))]
        s.frame = mean
        s.worst = gaps.last!
        s.work = list.map(\.work).reduce(0, +) / Double(list.count)
        s.workWorst = list.map(\.work).max() ?? 0
        for f in list { for (k, v) in f.cpu { s.cpu[k, default: 0] += v / Double(list.count) } }
        lock.lock()
        var timed = list.filter { $0.waiting == 0 && !$0.gpu.isEmpty }
        if timed.isEmpty { timed = recent.filter { $0.waiting == 0 && !$0.gpu.isEmpty }.suffix(3) }
        if !timed.isEmpty {
            var g: [String: Double] = [:]
            for f in timed { for (k, v) in f.gpu { g[k, default: 0] += v / Double(timed.count) } }
            s.gpu = g
        }
        lock.unlock()
        s.note = list.last!.note
        return s
    }

    // MARK: The report, as text to paste

    func report(everything: Bool) -> String {
        if recording != nil { stopRecording("stopped to copy") }
        guard let rec = lastRecording else { return "No recording yet." }
        lock.lock(); defer { lock.unlock() }
        return Self.report(rec, everything: everything)
    }

    private static func r(_ x: Double?, _ places: Int = 2) -> String {
        guard let x, x.isFinite else { return "–" }
        let p = pow(10, Double(places))
        let v = (x * p).rounded() / p
        return v == v.rounded() ? String(Int(v)) : String(v)
    }

    private struct Stats { var mean, p50, p95, p99, max: Double; var n: Int }

    private static func stats(_ values: [Double]) -> Stats? {
        let v = values.filter(\.isFinite).sorted()
        guard !v.isEmpty else { return nil }
        let pct = { (p: Double) in v[min(v.count - 1, Int(Double(v.count) * p))] }
        return Stats(mean: v.reduce(0, +) / Double(v.count), p50: pct(0.5), p95: pct(0.95),
                     p99: pct(0.99), max: v.last!, n: v.count)
    }

    private static func statLine(_ name: String, _ s: Stats?, width: Int = 30) -> String? {
        guard let s else { return nil }
        return name.padding(toLength: max(width, name.count), withPad: " ", startingAt: 0)
            + " mean \(r(s.mean))  p50 \(r(s.p50))  p95 \(r(s.p95))  p99 \(r(s.p99))"
            + "  max \(r(s.max))  (\(s.n))"
    }

    static let partOrder = ["state", "dive world", "rain", "bloom", "colour", "tube", "grain"]

    private static func ordered(_ names: Set<String>) -> [String] {
        names.sorted {
            (partOrder.firstIndex(of: $0) ?? 99, $0) < (partOrder.firstIndex(of: $1) ?? 99, $1)
        }
    }

    private static func report(_ rec: Recording, everything: Bool) -> String {
        let frames = rec.frames
        let t0 = rec.start
        let ms = { (at: Double) in String(Int(((at - t0) * 1000).rounded())) }
        var lines: [String] = []
        func add(_ l: String?...) { lines += l.compactMap { $0 } }
        let target = 1000 / max(1, min(60, rec.about.fps))
        let length = (rec.end ?? now()) - t0
        let date = Date(timeIntervalSinceNow: t0 - now())
        add("GLYPH OVERFLOW PERFORMANCE RECORDING",
            "recorded \(ISO8601DateFormatter().string(from: date)) for \(r(length, 1)) s, "
                + "\(frames.count) frames (\(rec.stoppedBy))",
            "link: \(rec.link)", "")
        add("ENVIRONMENT")
        for (k, v) in environment(rec.about) {
            add(k.padding(toLength: 18, withPad: " ", startingAt: 0) + " " + v)
        }
        add("")
        add("FRAMES (ms)")
        add(statLine("gap between frames", stats(frames.compactMap(\.gap))))
        add(statLine("app work (CPU)", stats(frames.map(\.work))))
        let gpuFrames = frames.filter { $0.waiting == 0 && !$0.gpu.isEmpty }
        add(statLine("gpu, all parts", stats(gpuFrames.map { $0.gpu.values.reduce(0, +) })))
        let gaps = frames.compactMap(\.gap)
        let span = (frames.last?.at ?? t0) - (frames.first?.at ?? t0)
        add("fps \(r(Double(max(0, frames.count - 1)) / max(1e-6, span), 1)) (asked for "
            + "\(r(1000 / target, 0))); slow frames (over 1.5× \(r(target, 1)) ms): "
            + "\(gaps.filter { $0 > target * 1.5 }.count); over 50 ms: "
            + "\(gaps.filter { $0 > 50 }.count); over 100 ms: \(gaps.filter { $0 > 100 }.count)")
        add("")
        let gpuNames = ordered(Set(gpuFrames.flatMap { $0.gpu.filter { $0.value > 0.005 }.keys }))
        let cpuNames = ordered(Set(frames.flatMap { $0.cpu.filter { $0.value > 0.005 }.keys }))
        add("GPU BY PART (ms, Metal's own times a command buffer)")
        for n in gpuNames { add(statLine(n, stats(gpuFrames.map { $0.gpu[n] ?? 0 }))) }
        add("")
        add("CPU BY PART (ms, encoding)")
        for n in cpuNames { add(statLine(n, stats(frames.map { $0.cpu[n] ?? 0 }))) }
        add("")
        if frames.contains(where: { $0.note.diving }) {
            add("BY DIVE PHASE (gap ms)")
            add(statLine("resting", stats(frames.filter { !$0.note.diving }.compactMap(\.gap))))
            add(statLine("diving, before through",
                         stats(frames.filter { $0.note.diving && !$0.note.through }.compactMap(\.gap))))
            add(statLine("diving, through",
                         stats(frames.filter { $0.note.diving && $0.note.through }.compactMap(\.gap))))
            add("")
        }
        func parts(_ d: [String: Double]) -> String {
            ordered(Set(d.filter { $0.value > 0.005 }.keys)).map { "\($0) \(r(d[$0]))" }
                .joined(separator: ", ")
        }
        func describe(_ f: Frame) -> String {
            var bits = ["t \(ms(f.at))", "gap \(r(f.gap, 1))", "work \(r(f.work, 1))",
                        "drawn \(f.note.rain.x)×\(f.note.rain.y)"]
            if f.note.diving {
                bits.append("dive \(f.note.through ? "through" : "in") zoom \(r(f.note.zoom, 2))"
                    + " arrivals \(f.note.arrivals)")
            }
            if let w = f.note.world { bits.append("world \(w.x)×\(w.y)") }
            if f.waiting == 0, !f.gpu.isEmpty { bits.append("gpu {\(parts(f.gpu))}") }
            bits.append("cpu {\(parts(f.cpu))}")
            return bits.joined(separator: " · ")
        }
        add("WORST 12 FRAMES (by gap)")
        for f in frames.filter({ $0.gap != nil }).sorted(by: { $0.gap! > $1.gap! }).prefix(12) {
            add(describe(f))
        }
        add("")
        add("EVENTS (t in ms from the start)")
        for e in rec.events {
            let t = ms(e.at)
            add(String(repeating: " ", count: max(0, 7 - t.count)) + t + "  " + e.type
                + (e.detail.isEmpty ? "" : "  " + e.detail))
        }
        if everything {
            add("", "EVERY FRAME",
                (["t", "gap", "work", "drawnW", "drawnH", "diving", "through", "zoom", "arrivals"]
                    + gpuNames.map { "gpu:\($0)" } + cpuNames.map { "cpu:\($0)" })
                    .joined(separator: ","))
            for f in frames {
                let done = f.waiting == 0 && !f.gpu.isEmpty
                add(([ms(f.at), r(f.gap, 1), r(f.work, 2), "\(f.note.rain.x)", "\(f.note.rain.y)",
                      f.note.diving ? "1" : "0", f.note.through ? "1" : "0", r(f.note.zoom, 4),
                      "\(f.note.arrivals)"]
                     + gpuNames.map { done ? r(f.gpu[$0] ?? 0) : "" }
                     + cpuNames.map { r(f.cpu[$0] ?? 0) }).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// What the report says about the Mac and the rain, besides the frames.
    static func environment(_ a: About) -> [(String, String)] {
        func sysctl(_ name: String) -> String {
            var size = 0
            sysctlbyname(name, nil, &size, nil, 0)
            guard size > 0 else { return "" }
            var buf = [CChar](repeating: 0, count: size)
            sysctlbyname(name, &buf, &size, nil, 0)
            return String(cString: buf)
        }
        let info = ProcessInfo.processInfo
        var lowPower = "?"
        if #available(macOS 12.0, *) { lowPower = info.isLowPowerModeEnabled ? "on" : "off" }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let screens = NSScreen.screens.map {
            "\(Int($0.frame.width))×\(Int($0.frame.height)) pt @\(r($0.backingScaleFactor))x"
        }.joined(separator: ", ")
        return [
            ("app", "Glyph Overflow \(version)"),
            ("mac", sysctl("hw.model")),
            ("chip", sysctl("machdep.cpu.brand_string")),
            ("gpu", a.gpu),
            ("macOS", info.operatingSystemVersionString),
            ("cores", "\(info.activeProcessorCount)"),
            ("memory", "\(info.physicalMemory / 1_073_741_824) GB"),
            ("thermal", ["nominal", "fair", "serious", "critical"][info.thermalState.rawValue]),
            ("low power", lowPower),
            ("screens", screens),
            ("rain", "\(a.columns) columns · \(a.glyphs) glyphs · \(a.mode) · resolution "
                + "\(r(a.resolution)) · fps \(r(a.fps))"),
        ]
    }

    // MARK: The rain's colour

    /// The colour of the drops' tails, as on the web (tailTint): the most
    /// colourful part of the upper palette, short of the near-white top a
    /// palette often ends in, brightened to full keeping its hue.
    static func tailTint(_ palette: [PaletteEntry]) -> NSColor {
        let stops = palette.sorted { $0.at < $1.at }
        guard !stops.isEmpty else { return NSColor(red: 0.55, green: 1, blue: 0.6, alpha: 1) }
        let clamp = { (x: Double) in max(0, min(1, x)) }
        let rgbs = stops.map { SIMD3(clamp($0.color.r), clamp($0.color.g), clamp($0.color.b)) }
        func sample(_ t: Double) -> SIMD3<Double> {
            if t <= stops[0].at { return rgbs[0] }
            for i in 1..<stops.count where t <= stops[i].at {
                let span = stops[i].at - stops[i - 1].at
                let f = span > 0 ? (t - stops[i - 1].at) / span : 1
                return rgbs[i - 1] + (rgbs[i] - rgbs[i - 1]) * f
            }
            return rgbs[rgbs.count - 1]
        }
        let lo = stops[0].at, hi = stops[stops.count - 1].at
        var best = sample(hi)
        var most = -1.0
        for i in 0...20 {
            let c = sample(lo + (hi - lo) * (0.4 + 0.55 * Double(i) / 20))
            let chroma = c.max() - c.min()
            if chroma > most + 1e-3 { best = c; most = chroma }
        }
        let peak = max(best.max(), 0.001)
        let out = best.map { clamp(0.12 + 0.88 * $0 / peak) }
        return NSColor(srgbRed: out.x, green: out.y, blue: out.z, alpha: 1)
    }
}

private extension SIMD3 where Scalar == Double {
    func map(_ f: (Double) -> Double) -> SIMD3<Double> { SIMD3(f(x), f(y), f(z)) }
}

/// The box itself: figures, the recording's buttons and a status line, in a
/// corner of the rain, over it. Updated four times a second while shown;
/// hidden, it is out of the view altogether and its timer stopped.
final class PerfOverlay: NSView {
    enum Corner: String, CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
        var title: String {
            switch self {
            case .topLeft: return "Top Left"
            case .topRight: return "Top Right"
            case .bottomLeft: return "Bottom Left"
            case .bottomRight: return "Bottom Right"
            }
        }
    }

    var corner: Corner = .bottomLeft { didSet { place() } }
    /// The settings as a link, for the recording.
    var link: () -> String = { "" }

    private let stats = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private var record: NSButton!
    private var needsRecording: [NSButton] = []
    private var more: NSButton!
    /// The glyph the box folds into (Hide), and the long view (More): both
    /// kept for next time, as on the web.
    private var glyph: NSButton!
    private(set) var isFolded = UserDefaults.standard.bool(forKey: "perfFolded")
    private var isVerbose = UserDefaults.standard.bool(forKey: "perfVerbose")
    private var timer: Timer?
    private var flash: (text: String, until: Double)?
    private let probe = PerfProbe.shared
    static let width: CGFloat = 470

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.78).cgColor
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        for label in [stats, status] {
            label.font = font
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = true
            addSubview(label)
        }
        record = button("● Record", #selector(toggleRecording),
                        "Records how each frame goes, up to two minutes, to copy and send (R)")
        needsRecording = [
            button("Copy summary", #selector(copySummary),
                   "Copies what was recorded, summed up, with the slowest frames and what happened"),
            button("Copy all", #selector(copyAll), "Copies the summary and every frame recorded"),
            button("Save…", #selector(save), "Saves the summary and every frame as a text file"),
        ]
        more = button("More", #selector(toggleVerbose),
                      "Every figure; Less goes back to the short view")
        _ = button("Hide", #selector(fold),
                   "Folds the box into its glyph in the corner; click the glyph, or press P, "
                   + "to bring it back")
        glyph = NSButton(image: Self.glyphImage(), target: self, action: #selector(unfoldClicked))
        glyph.isBordered = false
        glyph.toolTip = "Shows the performance box (P)"
        glyph.frame = NSRect(x: 6, y: 6, width: 22, height: 22)
        addSubview(glyph)
    }

    /// The numbers sign the box folds into: three bars on a line.
    private static func glyphImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: true) { r in
            NSColor.white.setFill()
            for (i, h) in [0.4, 0.62, 0.28].enumerated() {
                NSRect(x: (0.17 + Double(i) * 0.25) * r.width, y: (0.82 - h) * r.height,
                       width: 0.16 * r.width, height: h * r.height).fill()
            }
            NSRect(x: 0.1 * r.width, y: 0.82 * r.height, width: 0.8 * r.width,
                   height: 0.07 * r.height).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func fold() { setFolded(true) }
    @objc private func unfoldClicked() { setFolded(false) }
    func setFolded(_ on: Bool) {
        isFolded = on
        UserDefaults.standard.set(on, forKey: "perfFolded")
        refresh()
    }

    @objc private func toggleVerbose() {
        isVerbose.toggle()
        UserDefaults.standard.set(isVerbose, forKey: "perfVerbose")
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var buttons: [NSButton] = []
    private func button(_ title: String, _ action: Selector, _ tip: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .inline
        b.controlSize = .small
        b.font = NSFont.systemFont(ofSize: 11)
        b.toolTip = tip
        b.sizeToFit()
        addSubview(b)
        buttons.append(b)
        return b
    }

    // (A click on the box is not a click on the rain)
    override func mouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    var isShown: Bool { superview != nil && !isHidden }

    func show(in view: NSView) {
        if superview !== view { removeFromSuperview(); view.addSubview(self) }
        isHidden = false
        probe.shown = true
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        probe.shown = false
        removeFromSuperview()
    }

    private var shownTint: NSColor?
    func setTint(_ tint: NSColor) {
        shownTint = tint
        stats.textColor = tint
        status.textColor = tint.withAlphaComponent(0.75)
        layer?.borderColor = tint.withAlphaComponent(0.45).cgColor
        for b in buttons { b.contentTintColor = tint }
        glyph?.contentTintColor = tint
    }

    private func place() {
        guard let host = superview else { return }
        let inset: CGFloat = 12
        let left = corner == .topLeft || corner == .bottomLeft
        let bottom = corner == .bottomLeft || corner == .bottomRight
        // (Views count up from the bottom unless flipped)
        let atBottom = host.isFlipped ? !bottom : bottom
        frame.origin = NSPoint(
            x: left ? inset : host.bounds.width - frame.width - inset,
            y: atBottom ? inset : host.bounds.height - frame.height - inset)
        autoresizingMask = [left ? .maxXMargin : .minXMargin, atBottom ? .maxYMargin : .minYMargin]
    }

    private static func pad(_ s: String, _ n: Int = 11) -> String {
        s.padding(toLength: max(n, s.count), withPad: " ", startingAt: 0)
    }

    private static func ms(_ v: Double) -> String { String(format: "%.1f ms", v) }

    private static func parts(_ d: [String: Double], _ n: Int = 7) -> String {
        d.filter { $0.value > 0.005 }
            .sorted { $0.value > $1.value }
            .prefix(n)
            .map { "\($0.key) \(String(format: "%.1f", $0.value))" }
            .joined(separator: " · ")
    }

    func refresh() {
        let s = probe.summary()
        let a = probe.about
        if a.tint != shownTint { setTint(a.tint) }
        let n = s?.note ?? PerfProbe.Note()
        let pad = { (s: String) in Self.pad(s) }
        var lines: [String] = []
        let divePct = pad("dive") + (n.diving
            ? (n.through ? "through" : String(format: "%.0f %%", 100 * n.progress)) : "–")
        if let s {
            lines.append(String(format: "%.0f fps   1%% low %.0f", s.fps, s.low)
                + (a.fps < 60 ? "   (capped at \(Int(a.fps)))" : ""))
            lines.append(pad("frame") + "\(Self.ms(s.frame)) · worst \(Self.ms(s.worst))")
            lines.append(pad("app work") + "\(Self.ms(s.work)) · worst \(Self.ms(s.workWorst))")
        } else {
            lines.append("– fps")
        }
        lines.append(divePct)
        if !isVerbose {
            // The short view: the figures that matter most, and the drawn size.
            lines.append(pad("drawn") + "\(n.rain.x) × \(n.rain.y) px")
        } else if let s {
            if let gpu = s.gpu {
                let total = gpu.values.reduce(0, +)
                lines.append(pad("gpu time") + Self.ms(total))
                lines.append(pad("  parts") + Self.parts(gpu, 4))
                let rest = Self.parts(gpu).split(separator: "·").dropFirst(4)
                if !rest.isEmpty { lines.append(pad("") + rest.joined(separator: "·").trimmingCharacters(in: .whitespaces)) }
            } else {
                lines.append(pad("gpu time") + "measuring…")
            }
        }
        if isVerbose {
        lines.append(pad("gpu") + a.gpu)
        lines.append(pad("drawable") + "\(n.drawable.x) × \(n.drawable.y) px")
        lines.append(pad("drawn") + "\(n.rain.x) × \(n.rain.y) px (resolution "
            + String(format: "%.2f", a.resolution) + ")")
        lines.append(pad("rain") + "\(a.columns) columns · \(a.glyphs) glyphs · \(a.mode)"
            + " · \(n.sheets) sheet\(n.sheets == 1 ? "" : "s") behind")
        if n.diving {
            var dive = (n.through ? "through" : "in") + " · zoom " + String(format: "%.2f", n.zoom)
                + " · arrivals \(n.arrivals)"
            if let w = n.world { dive += " · world \(w.x) × \(w.y) px" }
            lines.append(pad("  dive") + dive)
        } else {
            lines.append(pad("  dive") + (n.arrivals > 0 ? "resting · arrivals \(n.arrivals)" : "–"))
        }
        }
        more.title = isVerbose ? "Less" : "More"
        stats.stringValue = lines.joined(separator: "\n")

        let rec = probe.recording
        record.title = rec != nil ? "■ Stop" : "● Record"
        let now = PerfProbe.now()
        if let flash, now < flash.until {
            status.stringValue = flash.text
        } else if let rec {
            status.stringValue = String(format: "recording %.1f s · %d frames",
                                        now - rec.start, rec.frames.count)
        } else if let last = probe.lastRecording {
            status.stringValue = String(format: "recorded %.1f s · %d frames",
                                        (last.end ?? now) - last.start, last.frames.count)
        } else {
            status.stringValue = "P hides this · R records · Space pauses"
        }
        for b in needsRecording { b.isEnabled = rec != nil || probe.lastRecording != nil }
        layoutBox()
    }

    private func layoutBox() {
        // Folded: only the glyph shows.
        for v in [stats, status] as [NSView] + buttons { v.isHidden = isFolded }
        glyph.isHidden = !isFolded
        layer?.backgroundColor = NSColor(white: 0, alpha: isFolded ? 0.5 : 0.78).cgColor
        if isFolded {
            let size = NSSize(width: 34, height: 34)
            if frame.size != size { setFrameSize(size) }
            place()
            return
        }
        let pad: CGFloat = 10
        let w = Self.width - 2 * pad
        stats.preferredMaxLayoutWidth = w
        let statsH = stats.sizeThatFits(NSSize(width: w, height: 1000)).height
        let statusH = status.sizeThatFits(NSSize(width: w, height: 100)).height
        let buttonH = buttons.map(\.frame.height).max() ?? 18
        let height = pad + statsH + 8 + buttonH + 6 + statusH + pad
        if frame.height != height { setFrameSize(NSSize(width: Self.width, height: height)) }
        // (Laid out from the top, in unflipped coordinates)
        var y = height - pad - statsH
        stats.frame = NSRect(x: pad, y: y, width: w, height: statsH)
        y -= 8 + buttonH
        var x = pad
        for b in buttons {
            b.frame.origin = NSPoint(x: x, y: y)
            x += b.frame.width + 6
        }
        y -= 6 + statusH
        status.frame = NSRect(x: pad, y: y, width: w, height: statusH)
        place()
    }

    // MARK: Actions

    @objc func toggleRecording() {
        if probe.recording != nil { probe.stopRecording() } else { probe.startRecording(link: link()) }
        refresh()
    }

    private func note(_ text: String) {
        flash = (text, PerfProbe.now() + 2.5)
        refresh()
    }

    private func copy(everything: Bool) {
        let text = probe.report(everything: everything)
        let board = NSPasteboard.general
        board.clearContents()
        let done = board.setString(text, forType: .string)
        let what = everything ? "the recording, every frame" : "the recording's summary"
        let size = String(format: "%.1f k characters", Double(text.count) / 1000)
        note(done ? "Copied \(what) · \(size)" : "Couldn't copy \(what): use Save")
    }

    @objc private func copySummary() { copy(everything: false) }
    @objc private func copyAll() { copy(everything: true) }

    @objc private func save() {
        let text = probe.report(everything: true)
        let panel = NSSavePanel()
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "glyph-overflow-recording-\(stamp).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            note("Saved \(url.lastPathComponent)")
        } catch {
            note("Couldn't save: \(error.localizedDescription)")
        }
    }
}
