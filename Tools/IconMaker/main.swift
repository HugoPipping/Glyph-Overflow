import AppKit

// Makes the app and screensaver icons out of a frame of the rain.
//
// Not part of a normal build — the icons are committed — but kept so they are
// derived rather than a mystery PNG, the same reason ClockGlyphs and BlueNoise
// are here. Give it a square capture from `make preview-capture` and it
// produces either a single 1024 PNG to look at or a full .iconset ready for
// `iconutil`.
//
//   swiftc -O -framework AppKit Tools/IconMaker/main.swift -o build/iconmaker
//   build/iconmaker --icon frame.png icon.png
//   build/iconmaker --iconset frame.png AppIcon.iconset
//
// The shape is Apple's, not ours: a rounded square inset from the edge of the
// canvas, which is what makes an icon sit in a row of other icons without
// looking bigger or smaller than its neighbours. On a 1024 grid the artwork is
// 824 across with a corner radius of 185 — the numbers in Apple's own template
// — and the shadow beneath it is what the Dock and Finder expect to see.

struct Options {
    var mode = "--icon"
    var source = ""
    var output = ""
    /// A thin lit edge. Helps on a dark desktop, where a black-cornered icon
    /// otherwise dissolves into the background it is sitting on.
    var rim = true
    /// The glass on top: a specular sweep across the upper half, a lit top
    /// edge and a darkened bottom one. What makes a flat picture read as a
    /// tile with a surface, the way macOS icons do.
    var glass = true
    /// How much of the frame to use. Below 1 it crops to the middle, which is
    /// how a wall of small glyphs becomes a few big ones.
    var zoom: CGFloat = 1
}

var options = Options()
var positional: [String] = []
var index = 1
let arguments = CommandLine.arguments
while index < arguments.count {
    let argument = arguments[index]
    switch argument {
    case "--icon", "--iconset":
        options.mode = argument
    case "--no-rim":
        options.rim = false
    case "--no-glass":
        options.glass = false
    case "--zoom":
        index += 1
        options.zoom = CGFloat(Double(arguments[index]) ?? 1)
    default:
        positional.append(argument)
    }
    index += 1
}

guard positional.count == 2 else {
    print("usage: iconmaker [--icon|--iconset] [--no-rim] [--zoom f] <source.png> <output>")
    exit(2)
}
options.source = positional[0]
options.output = positional[1]

guard let source = NSImage(contentsOfFile: options.source) else {
    print("could not read \(options.source)")
    exit(1)
}

/// Apple's corner, not AppKit's.
///
/// A rounded rectangle turns a straight edge into a circular arc, and the join
/// between the two is visible as a flat spot — which is why an icon drawn that
/// way never quite sits right beside a real one. Apple's shape is a squircle:
/// a superellipse, whose curvature grows continuously out of the straight
/// edge. |x|^n + |y|^n = 1 with n = 5 is the usual approximation, sampled here
/// finely enough that no straight segment is visible at 1024 pixels.
func squircle(in rect: NSRect) -> NSBezierPath {
    let path = NSBezierPath()
    let a = rect.width / 2, b = rect.height / 2
    let cx = rect.midX, cy = rect.midY
    let n = 5.0
    let steps = 720
    for step in 0...steps {
        let theta = Double(step) / Double(steps) * 2 * Double.pi
        let c = cos(theta), s = sin(theta)
        // The superellipse in its parametric form: the sign is kept and the
        // magnitude raised, which is what rounds the corner rather than the
        // edge.
        let x = Double(a) * copysign(pow(abs(c), 2 / n), c)
        let y = Double(b) * copysign(pow(abs(s), 2 / n), s)
        let point = NSPoint(x: cx + CGFloat(x), y: cy + CGFloat(y))
        step == 0 ? path.move(to: point) : path.line(to: point)
    }
    path.close()
    return path
}

/// One icon, at one size, drawn from the frame.
func draw(size: CGFloat) -> NSBitmapImageRep? {
    let pixels = Int(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    defer { NSGraphicsContext.restoreGraphicsState() }

    // Apple's proportions, scaled to whatever size is being drawn.
    let inset = size * 100 / 1024
    let radius = size * 185 / 1024
    let square = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shape = squircle(in: square)
    _ = radius

    // The shadow first, cast by the shape itself rather than painted on.
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = size * 24 / 1024
    shadow.shadowOffset = NSSize(width: 0, height: -size * 10 / 1024)
    shadow.shadowColor = NSColor(white: 0, alpha: 0.5)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.current?.restoreGraphicsState()

    // The rain, cropped to the middle by `zoom` and clipped to the shape.
    NSGraphicsContext.current?.saveGraphicsState()
    shape.addClip()
    let whole = NSRect(origin: .zero, size: source.size)
    let side = min(whole.width, whole.height) * options.zoom
    let crop = NSRect(x: whole.midX - side / 2, y: whole.midY - side / 2,
                      width: side, height: side)
    source.draw(in: square, from: crop, operation: .copy, fraction: 1)
    NSGraphicsContext.current?.restoreGraphicsState()

    if options.glass {
        NSGraphicsContext.current?.saveGraphicsState()
        shape.addClip()

        // A specular sweep off the top-left corner, gone by a third of the way
        // down. Faint on purpose: the artwork underneath is nearly black, and
        // at any strength worth noticing the sweep stops reading as glass and
        // starts reading as a grey smudge over the picture. This was 0.20 for
        // one round and looked exactly like that.
        let sweep = NSGradient(colors: [
            NSColor(white: 1, alpha: 0.085),
            NSColor(white: 1, alpha: 0.02),
            NSColor(white: 1, alpha: 0.0),
        ], atLocations: [0, 0.18, 0.42], colorSpace: .deviceRGB)
        sweep?.draw(in: square, angle: -60)

        // The lit top edge and the shaded bottom one: the thickness of the
        // pane, seen from straight on.
        // Thin and bright rather than broad and dim — a pane catches the light
        // on its edge, not across its face.
        let edge = NSGradient(colors: [
            NSColor(white: 1, alpha: 0.42),
            NSColor(white: 1, alpha: 0),
        ], atLocations: [0, 1], colorSpace: .deviceRGB)
        edge?.draw(in: NSRect(x: square.minX, y: square.maxY - size * 12 / 1024,
                              width: square.width, height: size * 12 / 1024), angle: -90)
        let foot = NSGradient(colors: [
            NSColor(white: 0, alpha: 0.22),
            NSColor(white: 0, alpha: 0),
        ], atLocations: [0, 1], colorSpace: .deviceRGB)
        foot?.draw(in: NSRect(x: square.minX, y: square.minY,
                              width: square.width, height: size * 26 / 1024), angle: 90)

        NSGraphicsContext.current?.restoreGraphicsState()
    }

    if options.rim {
        // Two hairlines: a lit one just inside the edge, and a darker one on
        // the edge itself. Together they read as a screen with a bezel rather
        // than as a picture with a border drawn round it.
        NSColor(srgbRed: 0.30, green: 1.0, blue: 0.42, alpha: 0.22).setStroke()
        let lit = squircle(in: square.insetBy(dx: size * 3 / 1024, dy: size * 3 / 1024))
        lit.lineWidth = max(1, size * 3 / 1024)
        lit.stroke()

        NSColor(white: 0, alpha: 0.55).setStroke()
        shape.lineWidth = max(1, size * 2 / 1024)
        shape.stroke()
    }

    return rep
}

func write(_ rep: NSBitmapImageRep, to path: String) {
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: URL(fileURLWithPath: path))
}

switch options.mode {
case "--iconset":
    let directory = URL(fileURLWithPath: options.output)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // The sizes iconutil expects, each in both densities.
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            guard let rep = draw(size: CGFloat(base * scale)) else { continue }
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            write(rep, to: directory.appendingPathComponent(name).path)
        }
    }
    print("wrote \(options.output)")
default:
    guard let rep = draw(size: 1024) else { exit(1) }
    write(rep, to: options.output)
    print("wrote \(options.output)")
}
