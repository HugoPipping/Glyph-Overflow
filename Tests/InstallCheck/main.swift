import AppKit
import ScreenSaver

// Checks the *installed* screensaver the way macOS loads it.
//
// Everything else in the test suite runs against the source. This runs against
// the bundle sitting in ~/Library/Screen Savers, which is a different question:
// a bundle can build cleanly and still fail to load, because the plist and the
// binary have to agree on a class name that only exists at runtime.
//
// It has earned its place — it caught the principal class not resolving, and it
// is the check that would notice if a rename left the plist pointing at a class
// that no longer exists.
//
//   make test-install

let savedName = "Glyph Overflow"
let path = NSString(string: "~/Library/Screen Savers/\(savedName).saver").expandingTildeInPath

var failures = 0
func check(_ label: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok {
        print("✓ \(label)")
    } else {
        failures += 1
        let extra = detail()
        print("✗ \(label)\(extra.isEmpty ? "" : " — \(extra)")")
    }
}

guard FileManager.default.fileExists(atPath: path) else {
    print("✗ nothing installed at \(path)")
    print("  run `make install` first")
    exit(1)
}
check("bundle is installed as \"\(savedName).saver\"", true)

guard let bundle = Bundle(path: path) else {
    print("✗ the bundle could not be opened")
    exit(1)
}

let identifier = bundle.bundleIdentifier ?? ""
check("bundle identifier is ours", identifier == "com.hugo.glyphoverflow",
      "got '\(identifier)'")

guard let principalName = bundle.object(forInfoDictionaryKey: "NSPrincipalClass") as? String else {
    print("✗ Info.plist has no NSPrincipalClass")
    exit(1)
}
check("NSPrincipalClass is named", principalName == "GlyphOverflowView",
      "got '\(principalName)'")

// The display name is what appears in System Settings.
let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? ""
check("shows a readable name in Screen Saver settings", displayName == savedName,
      "CFBundleName is '\(displayName)'")

check("binary loads", bundle.load())

guard let principal = bundle.principalClass else {
    print("✗ the principal class did not resolve — the plist names a class the binary "
          + "does not export")
    exit(1)
}
check("principal class resolves", true)

guard let saverClass = principal as? ScreenSaverView.Type else {
    print("✗ the principal class is not a ScreenSaverView subclass "
          + "(got \(String(describing: principal)))")
    exit(1)
}

guard let view = saverClass.init(frame: NSRect(x: 0, y: 0, width: 1280, height: 800),
                                 isPreview: false) else {
    print("✗ init(frame:isPreview:) returned nil — the renderer refused to start")
    exit(1)
}
check("view is created", true)

// Drive frames the way the screensaver engine does. Without a window nothing is
// presented, but every pass still runs, so a crash here is a real crash.
view.startAnimation()
for _ in 0..<10 { view.animateOneFrame() }
view.stopAnimation()
check("ten frames run without crashing", true)

// Ten frames of *whatever happens to be saved*, which on a fresh machine is the
// plain rain and none of the work of the last several versions. The features
// most likely to fail here are the ones that build something at runtime rather
// than loading it out of the bundle — a glyph set generated from an installed
// typeface is a few megabytes made on the spot, inside the sandbox, from code
// loaded out of a bundle the host opened. So each of those gets driven for
// real, from the installed binary, rather than assumed to work because it works
// in the preview harness.
//
// GLYPH_CONFIG is what the preview and capture tools use to override settings,
// and `effectiveConfig` prefers it — so it drives the view without writing
// anything anyone would have to undo.
let paths: [(String, String)] = [
    ("rain made from an installed typeface",
     "numColumns=40&font=custom&fontFamily=Helvetica"),
    ("messages and a clock written in a typeface",
     "numColumns=40&clock=true&clockStyle=letters&clockFont=Helvetica"
     + "&messages=WAKE UP&messageStyle=letters&messageFont=Georgia&messageLetterSize=1.2"),
    ("a clock set in the rain's own code",
     "numColumns=40&clock=true&clockStyle=letters&clockDate=true"),
    ("the whole cathode ray tube",
     "numColumns=40&crt=true&crtMask=slot&crtNoise=0.3&crtJitter=0.02&crtRGBShift=0.2"
     + "&crtAmbient=0.4&crtRoll=0.5&crtFadeOutAt=2&crtFadeOut=2"),
]

for (what, link) in paths {
    setenv("GLYPH_CONFIG", link, 1)
    guard let driven = saverClass.init(frame: NSRect(x: 0, y: 0, width: 1280, height: 800),
                                       isPreview: false) else {
        check("\(what): the view was created", false, "init returned nil")
        continue
    }
    driven.startAnimation()
    // Enough frames to get past the first: the tube's afterglow reads its own
    // previous frame, and a fade needs time to move.
    for _ in 0..<20 { driven.animateOneFrame() }
    driven.stopAnimation()
    check("\(what): twenty frames run", true)
}
unsetenv("GLYPH_CONFIG")

// Asking `hasConfigureSheet` proves nothing: it is a constant. What the host
// actually does is ask for the window, and that is where it can fail — the
// panel builds a live preview, four windows' worth of controls and a font list
// at that moment, inside the sandbox, from a bundle loaded at runtime.
// Asking for the window is not what the host does with it. It *presents* it,
// as a sheet on its own window, and that is a separate thing that can fail on
// its own — a sheet already attached somewhere, or one taller than there is
// room for, is simply not shown, with no error and no crash. Which is exactly
// what "Options does nothing" looks like from the outside.
func presents(_ sheet: NSWindow, on host: NSWindow) -> Bool {
    guard !sheet.isVisible else { return false }
    host.beginSheet(sheet) { _ in }
    let shown = sheet.isVisible && sheet.sheetParent === host
    host.endSheet(sheet)
    return shown
}

check("a settings panel is offered", view.hasConfigureSheet)
if let sheet = view.configureSheet {
    let controls = sheet.contentView.map { view -> Int in
        func count(_ v: NSView) -> Int {
            (v is NSControl ? 1 : 0) + v.subviews.reduce(0) { $0 + count($1) }
        }
        return count(view)
    } ?? 0
    check("and it really builds, with its controls", controls > 20,
          "\(controls) controls in the panel")
} else {
    check("and it really builds, with its controls", false, "configureSheet was nil")
}

// Presented twice on a host window, the way the Options button does it. Once
// proves the sheet can be shown at all; twice proves it can be shown again
// after being dismissed, which is the half that has broken here before.
let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
host.orderFront(nil)
if let sheet = view.configureSheet {
    check("the panel presents as a sheet", presents(sheet, on: host))
    if let again = view.configureSheet {
        check("and presents again after being dismissed", presents(again, on: host))
    }
}
// A sheet has to fit the screen it is shown on, or the host quietly declines to
// present it. The panel is the tallest thing this project puts on screen, so
// this is the one most likely to fall foul of a smaller display.
if let screen = NSScreen.main, let sheet = view.configureSheet {
    let room = screen.visibleFrame.height
    check("the panel fits the screen it would be shown on",
          sheet.frame.height <= room,
          "the panel is \(Int(sheet.frame.height))pt tall and there is "
          + "\(Int(room))pt of usable screen")
}
host.orderOut(nil)

// Asked twice, because that is what the host does and it is where this broke:
// the Options button worked once and then did nothing. The host keeps the
// first window it is handed, so the same one has to come back every time —
// and it has to come back ready to show, preview and all.
if let first = view.configureSheet, let second = view.configureSheet {
    check("asking twice gives the same window back", first === second)
    let previews = second.contentView.map { root -> Int in
        func count(_ v: NSView) -> Int {
            (v is ScreenSaverView ? 1 : 0) + v.subviews.reduce(0) { $0 + count($1) }
        }
        return count(root)
    } ?? 0
    check("and it still has its live preview the second time", previews == 1,
          "\(previews) preview views")
} else {
    check("asking twice gives the same window back", false, "one of them was nil")
}

print("")
print(failures == 0
      ? "the installed screensaver loads and runs"
      : "\(failures) problem(s) with the installed screensaver")
exit(failures == 0 ? 0 : 1)
