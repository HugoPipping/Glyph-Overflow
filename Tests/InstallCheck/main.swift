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

// Asking `hasConfigureSheet` proves nothing: it is a constant. What the host
// actually does is ask for the window, and that is where it can fail — the
// panel builds a live preview, four windows' worth of controls and a font list
// at that moment, inside the sandbox, from a bundle loaded at runtime.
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
