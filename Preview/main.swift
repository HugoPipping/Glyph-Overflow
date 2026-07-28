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

if let outputPath = argValue("--capture") {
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

    guard let renderer = Renderer(layer: nil) else {
        FileHandle.standardError.write(
            Data("capture failed: \(Renderer.lastError ?? "unknown")\n".utf8))
        exit(1)
    }
    guard let image = renderer.renderOffscreen(width: width, height: height, time: time) else {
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

// MARK: - Live window

final class PreviewDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var saverView: MatrixRainView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)

        guard let view = MatrixRainView(frame: frame, isPreview: false) else {
            NSLog("[MatrixRain] view failed to initialise")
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
        window.title = "Matrix Rain — Preview"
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
