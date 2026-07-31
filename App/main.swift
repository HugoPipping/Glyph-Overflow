import AppKit

// Standalone app.
//
// The same renderer and the same settings as the screensaver — this is just a
// second way to look at it, for using the effect as an ambient display or for
// checking a configuration without waiting for the screensaver to trigger.
//
// Opens in a window rather than jumping straight to full screen: an app that
// seizes the display the instant you launch it is alarming. Cmd+F, or the
// View menu, goes full screen.

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private var window: NSWindow!
    private var rainView: GlyphOverflowView!
    private var settingsSheet: ConfigureSheet?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        guard let view = GlyphOverflowView(frame: frame, isPreview: false) else {
            presentFatal(RainRenderer.lastError ?? "the renderer could not start")
            return
        }
        rainView = view
        rainView.autoresizingMask = [.width, .height]
        // Double click for full screen, the same as Cmd+F and the View menu.
        // A single click is left to the view, which turns it into a ripple
        // when that is switched on.
        rainView.doubleClickAction = { [weak self] in self?.toggleFullScreen() }

        window = NSWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered,
                          defer: false)
        window.title = "Glyph Overflow"
        window.contentView = rainView
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("GlyphOverflowWindow")
        window.makeKeyAndOrderFront(nil)

        rainView.startAnimation()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        rainView?.stopAnimation()
    }

    // Pause while minimised or hidden — no reason to keep a GPU busy drawing
    // something nobody can see.
    func windowDidMiniaturize(_ notification: Notification) { rainView?.stopAnimation() }
    func windowDidDeminiaturize(_ notification: Notification) { rainView?.startAnimation() }

    // MARK: - Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About Glyph Overflow",
                        action: #selector(showAbout), keyEquivalent: "")
            .target = self
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…",
                                       action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Glyph Overflow",
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Glyph Overflow",
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewItem.submenu = viewMenu
        let full = viewMenu.addItem(withTitle: "Enter Full Screen",
                                    action: #selector(toggleFullScreen), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command]
        full.target = self

        let allScreens = viewMenu.addItem(withTitle: "Fill Every Display",
                                          action: #selector(fillAllScreens), keyEquivalent: "F")
        allScreens.keyEquivalentModifierMask = [.command, .shift]
        allScreens.target = self

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize",
                           action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close",
                           action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Actions

    @objc private func toggleFullScreen() {
        window.toggleFullScreen(nil)
    }

    /// Borderless windows on every display, for a multi-monitor ambient
    /// setup. Distinct from the single-window full screen above, which stays
    /// a normal macOS full-screen space.
    @objc private func fillAllScreens() {
        FullScreenPreview.show(allScreens: true)
    }

    @objc private func showSettings() {
        guard settingsSheet == nil else { return }
        let sheet = ConfigureSheet()
        settingsSheet = sheet
        window.beginSheet(sheet.window) { [weak self] _ in
            self?.settingsSheet = nil
        }
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Glyph Overflow"
        alert.informativeText = """
            A native Metal port of Rezmason's Matrix.

            Original: github.com/Rezmason/matrix (MIT, © 2018 Rezmason)
            Glyph sets derive from fonts by George Douros, Robert Pfeffer \
            and Teague Chrystie.
            """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func presentFatal(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Glyph Overflow could not start"
        alert.informativeText = message
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
