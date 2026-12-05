import AppKit
import ImageIO
import UniformTypeIdentifiers

// Dev harness for the screensaver. Two modes:
//
//   ./preview                              open a window running the live view
//   ./preview --capture out.png            render one frame headlessly to PNG
//        [--time 2.5] [--size 1280x800]
//
// Why this exists — the screensaver sandbox on macOS 26 is a bad place to
// develop. print() goes nowhere useful, the settings pane spawns two
// instances, and every change means reinstall + killall. Headless capture in
// particular lets us diff frames against the web original without needing
// Screen Recording permission.

// MARK: - Argument parsing

func argValue(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

// MARK: - Headless capture

if let outputPath = argValue("--capture"), !CommandLine.arguments.contains("--settings") {
    let time = Float(argValue("--time") ?? "") ?? 2.0

    var width = 1280
    var height = 800
    if let size = argValue("--size") {
        let parts = size.lowercased().split(separator: "x")
        if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
            width = w
            height = h
        }
    }

    // The rain accumulates over time, so a capture has to step the simulation
    // rather than evaluate a single instant. Default of 60 steps ~= 1s of
    // frames regardless of the requested timestamp.
    let warmup = Int(argValue("--warmup") ?? "") ?? 60

    let link = argValue("--config") ?? ProcessInfo.processInfo.environment["GLYPH_CONFIG"] ?? ""
    let built = ConfigParams.build(link: link)
    if !built.unknown.isEmpty {
        FileHandle.standardError.write(
            Data("ignoring unknown parameters: \(built.unknown.joined(separator: ", "))\n".utf8))
    }

    guard let renderer = RainRenderer(layer: nil, config: built.config) else {
        FileHandle.standardError.write(
            Data("capture failed: \(RainRenderer.lastError ?? "unknown")\n".utf8))
        exit(1)
    }
    // --atlas renders the glyph atlas itself instead of the effect, to check
    // the M2 asset pipeline against the source PNG.
    let wantAtlas = CommandLine.arguments.contains("--atlas")
    let wantGlint = CommandLine.arguments.contains("--glint")

    // --click 0.5,0.5 --clickAgo 0.4 sets off a ripple part way through, which
    // is the only way to capture one: a still frame cannot be clicked. The
    // rain is stepped up to the moment of the click, the click is recorded,
    // and the rest of the frames carry the ripple outward from it.
    let clickAt = (argValue("--click") ?? "").split(separator: ",").compactMap { Float($0) }
    let clickAgo = Float(argValue("--clickAgo") ?? "") ?? 0.4

    // --dive 0.5,0.5 --diveAgo 1.5 clicks a glyph to dive into that long
    // before the frame, as --click does for a ripple.
    let diveAt = (argValue("--dive") ?? "").split(separator: ",").compactMap { Float($0) }
    let diveAgo = Float(argValue("--diveAgo") ?? "") ?? 1.5

    var rendered: CGImage?
    if diveAt.count == 2, time > diveAgo {
        let before = max(2, Int(Float(warmup) * (time - diveAgo) / time))
        _ = renderer.renderOffscreen(width: width, height: height,
                                     time: time - diveAgo, warmupFrames: before)
        renderer.diveTap(at: SIMD2(diveAt[0], diveAt[1]),
                         viewSize: CGSize(width: width, height: height))
        rendered = renderer.renderOffscreen(width: width, height: height, time: time,
                                            warmupFrames: max(2, warmup - before),
                                            from: time - diveAgo)
    } else if wantAtlas {
        rendered = renderer.renderAtlas(width: width, height: height, glint: wantGlint)
    } else if clickAt.count == 2, time > clickAgo {
        _ = renderer.renderOffscreen(width: width, height: height,
                                     time: time - clickAgo, warmupFrames: warmup)
        renderer.addClickRipple(at: SIMD2(clickAt[0], clickAt[1]))
        rendered = renderer.renderOffscreen(width: width, height: height,
                                            time: time, warmupFrames: max(2, warmup / 10))
    } else {
        rendered = renderer.renderOffscreen(width: width, height: height,
                                            time: time, warmupFrames: warmup)
    }

    guard let image = rendered else {
        FileHandle.standardError.write(Data("capture failed: offscreen render returned nil\n".utf8))
        exit(1)
    }

    let url = URL(fileURLWithPath: outputPath)
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        FileHandle.standardError.write(Data("capture failed: could not create PNG destination\n".utf8))
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        FileHandle.standardError.write(Data("capture failed: could not write PNG\n".utf8))
        exit(1)
    }

    print("wrote \(width)x\(height) frame at t=\(time)s to \(outputPath)")
    exit(0)
}

// MARK: - Settings panel, standalone
//
// The screensaver host presents this as a sheet. Running it in a plain window
// lets the layout be checked without going through System Settings, where the
// panel is awkward to reach and macOS 26 spawns a second saver instance.

// MARK: - Full screen
//
// Runs the rain full screen at the current settings, with no window chrome.
// Useful for checking a configuration at real size, and for using the effect
// as an ambient display rather than only as a screensaver.

if CommandLine.arguments.contains("--fullscreen") {
    final class FullScreenDelegate: NSObject, NSApplicationDelegate {
        var preview: FullScreenPreview?
        func applicationDidFinishLaunching(_ notification: Notification) {
            let everywhere = CommandLine.arguments.contains("--all-screens")
            guard let shown = FullScreenPreview.show(allScreens: everywhere) else {
                FileHandle.standardError.write(Data("could not open a full screen window\n".utf8))
                NSApp.terminate(nil)
                return
            }
            preview = shown
        }
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = FullScreenDelegate()
    app.delegate = delegate
    app.run()
    exit(0)
}

if CommandLine.arguments.contains("--settings") {
    final class SettingsDelegate: NSObject, NSApplicationDelegate {
        var sheet: ConfigureSheet?
        func applicationDidFinishLaunching(_ notification: Notification) {
            let controller = ConfigureSheet()
            sheet = controller
            controller.window.center()
            controller.window.makeKeyAndOrderFront(nil)
            // `--settings --dojo` opens the Dojo alongside the panel, so both
            // can be looked at — and captured — in one go.
            if CommandLine.arguments.contains("--dojo") {
                let dojo = LinkDojoWindow.show()
                dojo.window.setFrameOrigin(NSPoint(
                    x: controller.window.frame.maxX + 20,
                    y: controller.window.frame.minY))
            }
            NSApp.activate(ignoringOtherApps: true)

            // `--capture PATH` writes the windows' numbers beside PATH and
            // stays up, so a capture can be taken of these windows alone. A
            // grab of the whole screen takes whatever else is on the desktop
            // with it, which is nobody's business but the user's.
            if let path = argValue("--capture") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    let numbers = NSApp.windows
                        .filter { $0.isVisible }
                        .map { String($0.windowNumber) }
                        .joined(separator: "\n")
                    try? numbers.write(toFile: path + ".ids", atomically: true, encoding: .utf8)
            }
            }
        }
        func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = SettingsDelegate()
    app.delegate = delegate
    app.run()
    exit(0)
}

// MARK: - Live window

final class PreviewDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var saverView: GlyphOverflowView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)

        guard let view = GlyphOverflowView(frame: frame, isPreview: false) else {
            NSLog("[GlyphOverflow] view failed to initialise")
            NSApp.terminate(nil)
            return
        }
        saverView = view
        saverView.autoresizingMask = [.width, .height]

        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Glyph Overflow — Preview"
        // This delegate keeps its own reference; see EditableSheetWindow.
        window.isReleasedWhenClosed = false
        window.contentView = saverView
        window.center()
        window.makeKeyAndOrderFront(nil)

        saverView.startAnimation()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        saverView?.stopAnimation()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = PreviewDelegate()
app.delegate = delegate
app.run()
