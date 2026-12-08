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
    private var wallpaperItem: NSMenuItem!
    private var doubleClickItem: NSMenuItem!
    private let perf = PerfOverlay()
    private var perfItem: NSMenuItem!
    private var spaceItem: NSMenuItem!
    private var cornerItems: [NSMenuItem] = []
    private var inputMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        updateDoubleClickItem()
        NotificationCenter.default.addObserver(
            self, selector: #selector(wallpaperChanged),
            name: DesktopWallpaper.didChange, object: nil)

        // Quit as the wallpaper, come back as the wallpaper. The window is
        // still built — the menu switches back to it, and it is where the
        // settings are opened from — but it is never shown.
        let wallpaperWanted = DesktopWallpaper.isRemembered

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
        rainView.doubleClickAction = { [weak self] in
            guard FullScreenPreview.doubleClickExits else { return }
            self?.toggleFullScreen()
        }

        window = NSWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered,
                          defer: false)
        window.title = "Glyph Overflow"
        window.contentView = rainView
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("GlyphOverflowWindow")

        if wallpaperWanted, DesktopWallpaper.start() {
            updateWallpaperItem()
            return
        }

        setUpPerf()
        window.makeKeyAndOrderFront(nil)
        rainView.startAnimation()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - The performance box (Perf.swift)

    private static let perfShownKey = "perfOverlay"
    private static let perfCornerKey = "perfCorner"

    /// P shows and hides it, and with it up R records, as on the web. Keys
    /// are read off the rain's window only, and never while a field there is
    /// being typed in; ⌘, ⌃ and ⌥ keep their own meanings.
    private func setUpPerf() {
        let defaults = UserDefaults.standard
        perf.link = { Settings.shared.queryString }
        perf.corner = PerfOverlay.Corner(rawValue: defaults.string(forKey: Self.perfCornerKey) ?? "")
            ?? .bottomLeft
        PerfProbe.shared.settingsChanged(link: Settings.shared.queryString)
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChangedForPerf),
            name: Settings.didChange, object: nil)
        inputMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .magnify]
        ) { [weak self] event in
            self?.perfInput(event) ?? event
        }
        if defaults.bool(forKey: Self.perfShownKey) { setPerf(shown: true) }
        updatePerfItems()
    }

    private func perfInput(_ event: NSEvent) -> NSEvent? {
        let probe = PerfProbe.shared
        // P works in any of the app's windows, settings open or not (as on
        // the web); the rest only over the rain.
        if event.type == .keyDown, event.window !== window,
           event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           !(event.window?.firstResponder is NSText),
           event.charactersIgnoringModifiers?.lowercased() == "p" {
            pressedP()
            return nil
        }
        guard event.window === window else { return event }
        if event.type == .keyDown {
            let held = event.modifierFlags.intersection([.command, .control, .option])
            let typing = window.firstResponder is NSText
            if held.isEmpty, !typing, let key = event.charactersIgnoringModifiers?.lowercased() {
                if key == "p" {
                    pressedP()
                    return nil
                }
                if key == " ", Settings.shared.effectiveConfig.spacePauses {
                    if !event.isARepeat { RainRenderer.paused.toggle() }
                    if probe.recording != nil {
                        probe.event("pause", RainRenderer.paused ? "on" : "off")
                    }
                    return nil
                }
                if key == "r", perf.isShown {
                    perf.toggleRecording()
                    return nil
                }
            }
            if probe.recording != nil {
                probe.event("key", event.charactersIgnoringModifiers ?? "")
            }
            return event
        }
        guard probe.recording != nil, let view = rainView else { return event }
        let at = view.convert(event.locationInWindow, from: nil)
        let x = at.x / max(1, view.bounds.width)
        let y = 1 - at.y / max(1, view.bounds.height)
        let place = String(format: "x %.3f y %.3f", x, y)
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            probe.event("click", place)
        case .scrollWheel:
            if PerfProbe.now() - lastWheelEvent > 0.1 {
                lastWheelEvent = PerfProbe.now()
                probe.event("wheel", place + String(format: " dy %.0f", event.scrollingDeltaY))
            }
        case .magnify:
            probe.event("pinch", place + String(format: " by %.3f", event.magnification))
        default:
            break
        }
        return event
    }

    private var lastWheelEvent = 0.0

    @objc private func settingsChangedForPerf() {
        PerfProbe.shared.settingsChanged(link: Settings.shared.queryString)
        updatePerfItems()
    }

    private func setPerf(shown: Bool) {
        if shown {
            perf.setTint(PerfProbe.shared.about.tint)
            perf.show(in: rainView)
        } else {
            perf.hide()
        }
        UserDefaults.standard.set(shown, forKey: Self.perfShownKey)
        updatePerfItems()
    }

    @objc private func togglePerf() { setPerf(shown: !perf.isShown) }

    /// P: hides the box; folded into its glyph, or hidden, opens it out.
    private func pressedP() {
        if perf.isShown && !perf.isFolded {
            setPerf(shown: false)
        } else {
            perf.setFolded(false)
            setPerf(shown: true)
        }
    }

    @objc private func choosePerfCorner(_ item: NSMenuItem) {
        guard let corner = item.representedObject as? String,
              let c = PerfOverlay.Corner(rawValue: corner) else { return }
        perf.corner = c
        UserDefaults.standard.set(corner, forKey: Self.perfCornerKey)
        updatePerfItems()
    }

    @objc private func toggleSpacePauses() {
        let on = !Settings.shared.effectiveConfig.spacePauses
        Settings.shared.set("spacePauses", on ? nil : "false")
        if !on { RainRenderer.paused = false }
        updatePerfItems()
    }

    private func updatePerfItems() {
        perfItem?.state = perf.isShown ? .on : .off
        spaceItem?.state = Settings.shared.effectiveConfig.spacePauses ? .on : .off
        for item in cornerItems {
            item.state = (item.representedObject as? String) == perf.corner.rawValue ? .on : .off
        }
    }

    func windowDidResize(_ notification: Notification) {
        guard notification.object as AnyObject? === window else { return }
        let size = window.contentView?.bounds.size ?? .zero
        PerfProbe.shared.event("window resized", "\(Int(size.width)) × \(Int(size.height)) pt")
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        PerfProbe.shared.event("full screen")
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        PerfProbe.shared.event("left full screen")
    }

    /// True unless the rain is on the desktop, where there is no window to
    /// close and the app is doing its job precisely by having none.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !DesktopWallpaper.isRunning
    }

    func applicationWillTerminate(_ notification: Notification) {
        rainView?.stopAnimation()
        // Down, but still remembered: putting it back is what the next launch
        // is for.
        DesktopWallpaper.shutDown()
    }

    /// Clicking the Dock icon with no window open brings the window back —
    /// except in wallpaper mode, where the whole point is that there is none.
    /// Activating is still worth something there: it puts the menu bar up.
    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, !DesktopWallpaper.isRunning else { return true }
        showRainWindow()
        return true
    }

    /// Closing the rain closes the app, even with the settings window still
    /// up. Settings on their own are not something to leave an app running
    /// for, and while settings were a sheet this could not arise at all.
    func windowWillClose(_ notification: Notification) {
        guard notification.object as AnyObject? === window else { return }
        // With the rain on the desktop there is still something to look at,
        // so closing the window means closing the window.
        guard !DesktopWallpaper.isRunning else {
            rainView?.stopAnimation()
            return
        }
        NSApp.terminate(nil)
    }

    // Pause while minimised or hidden — no reason to keep a GPU busy drawing
    // something nobody can see.
    func windowDidMiniaturize(_ notification: Notification) { rainView?.stopAnimation() }
    func windowDidDeminiaturize(_ notification: Notification) { rainView?.startAnimation() }

    // MARK: - Undo

    /// The settings' own history, not the responder chain's.
    ///
    /// A window that is editing text keeps its own ⌘Z — `EditableSheetWindow`
    /// hands the field editor the shortcut whenever it actually has typing to
    /// undo — so this is reached when nothing is being typed, which is when
    /// ⌘Z can only mean the last thing done to the settings.
    @objc private func undoSetting() {
        if let editor = NSApp.keyWindow?.firstResponder as? NSText,
           let manager = editor.undoManager, manager.canUndo {
            manager.undo()
            return
        }
        Settings.shared.undo()
    }

    @objc private func redoSetting() {
        if let editor = NSApp.keyWindow?.firstResponder as? NSText,
           let manager = editor.undoManager, manager.canRedo {
            manager.redo()
            return
        }
        Settings.shared.redo()
    }

    /// Greys the two items out when there is nothing behind them, in either
    /// sense — the typing in a field, or the settings themselves.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let editor = NSApp.keyWindow?.firstResponder as? NSText
        switch item.action {
        case #selector(undoSetting):
            return editor?.undoManager?.canUndo == true || Settings.shared.canUndo
        case #selector(redoSetting):
            return editor?.undoManager?.canRedo == true || Settings.shared.canRedo
        case #selector(toggleWallpaper):
            updateWallpaperItem()
            return true
        case #selector(toggleDoubleClick):
            updateDoubleClickItem()
            return true
        default:
            return true
        }
    }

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

        // The standard Edit menu, in its standard place and with its standard
        // shortcuts. The screensaver's panel has to route ⌘Z and ⌘V by hand
        // because System Settings gives it no menu at all; the app has one, so
        // it should look like every other app's.
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        let undo = editMenu.addItem(withTitle: "Undo",
                                    action: #selector(undoSetting), keyEquivalent: "z")
        undo.target = self
        let redo = editMenu.addItem(withTitle: "Redo",
                                    action: #selector(redoSetting), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        redo.target = self
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)),
                         keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)),
                         keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)),
                         keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)),
                         keyEquivalent: "a")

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

        viewMenu.addItem(.separator())
        wallpaperItem = viewMenu.addItem(withTitle: "Use as Desktop Wallpaper",
                                         action: #selector(toggleWallpaper), keyEquivalent: "d")
        wallpaperItem.keyEquivalentModifierMask = [.command, .shift]
        wallpaperItem.target = self
        wallpaperItem.toolTip = "Draw the rain behind your icons, on every display"

        viewMenu.addItem(.separator())
        spaceItem = viewMenu.addItem(withTitle: "Space Pauses the Rain",
                                     action: #selector(toggleSpacePauses), keyEquivalent: "")
        spaceItem.target = self
        spaceItem.toolTip = "Space stops the rain, easing it to a standstill over half a "
            + "second, and sets it going again: handy for looking at a moment closely"
        perfItem = viewMenu.addItem(withTitle: "Performance Box (P)",
                                    action: #selector(togglePerf), keyEquivalent: "")
        perfItem.target = self
        perfItem.toolTip = "A box of live figures over the rain: frames a second, how long "
            + "the graphics card takes over each part of a frame, and a recording to copy. "
            + "P shows and hides it; with it up, R records"
        let cornerItem = viewMenu.addItem(withTitle: "Performance Box Corner",
                                          action: nil, keyEquivalent: "")
        let cornerMenu = NSMenu(title: "Performance Box Corner")
        for corner in PerfOverlay.Corner.allCases {
            let item = cornerMenu.addItem(withTitle: corner.title,
                                          action: #selector(choosePerfCorner(_:)),
                                          keyEquivalent: "")
            item.target = self
            item.representedObject = corner.rawValue
            cornerItems.append(item)
        }
        cornerItem.submenu = cornerMenu

        viewMenu.addItem(.separator())
        doubleClickItem = viewMenu.addItem(withTitle: "Double-Click Leaves Full Screen",
                                           action: #selector(toggleDoubleClick),
                                           keyEquivalent: "")
        doubleClickItem.target = self
        doubleClickItem.toolTip = "Off means every click belongs to the rain, and only "
            + "a key leaves full screen — which is what you want when you are clicking "
            + "ripples in earnest"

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
        // Full screen out of wallpaper mode means the window, so it has to be
        // there — and the desktop gives the rain back rather than drawing it
        // twice.
        if DesktopWallpaper.isRunning {
            DesktopWallpaper.stop()
            updateWallpaperItem()
            showRainWindow()
        }
        window.toggleFullScreen(nil)
    }

    /// Borderless windows on every display, for a multi-monitor ambient
    /// setup. Distinct from the single-window full screen above, which stays
    /// a normal macOS full-screen space.
    @objc private func fillAllScreens() {
        FullScreenPreview.show(allScreens: true)
    }

    /// The rain as the desktop picture, on every display.
    ///
    /// Turning it on puts the window away rather than leaving two copies of
    /// the same rain drawing at once; turning it off brings the window back
    /// where it was. The app goes on running either way — that is what keeps
    /// the menu bar, and with it the way back.
    @objc private func toggleWallpaper() {
        if DesktopWallpaper.isRunning {
            DesktopWallpaper.stop()
        } else if DesktopWallpaper.start() {
            // The window is put away by `wallpaperChanged`, which runs for
            // every way of switching this on — here, or the settings panel.
        } else {
            let alert = NSAlert()
            alert.messageText = "The desktop could not be drawn on"
            alert.informativeText = RainRenderer.lastError
                ?? "No display would take a wallpaper window."
            alert.runModal()
        }
        updateWallpaperItem()
    }

    @objc private func toggleDoubleClick() {
        FullScreenPreview.doubleClickExits.toggle()
        updateDoubleClickItem()
    }

    /// A tick beside each item, so what is on says so.
    private func updateWallpaperItem() {
        wallpaperItem?.state = DesktopWallpaper.isRunning ? .on : .off
    }

    private func updateDoubleClickItem() {
        doubleClickItem?.state = FullScreenPreview.doubleClickExits ? .on : .off
    }

    /// The settings panel has the same wallpaper switch on it, so the menu
    /// follows rather than assuming it is the only way in.
    @objc private func wallpaperChanged() {
        updateWallpaperItem()
        if DesktopWallpaper.isRunning {
            window.orderOut(nil)
            rainView.stopAnimation()
        } else if !window.isVisible {
            showRainWindow()
        }
    }

    private func showRainWindow() {
        window.makeKeyAndOrderFront(nil)
        rainView.startAnimation()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Settings in a window of its own, not a sheet.
    ///
    /// A sheet is bolted to the top of the window it belongs to, so it cannot
    /// be moved off the rain it is there to adjust — and macOS lays a scrim
    /// over the host while one is up, which dims the very thing you are
    /// tuning. Both are exactly wrong here: the whole point is to move a
    /// slider and see the effect at real size, immediately.
    ///
    /// The screensaver host still gets a sheet; that is its call to make, and
    /// `ConfigureSheet.closeSheet` already handles either.
    @objc private func showSettings() {
        // Built once and shown again, the same as the screensaver host does.
        // Only the live preview does not survive being put away, which is
        // what `prepareToShow` rebuilds.
        let panel = settingsSheet ?? ConfigureSheet()
        settingsSheet = panel

        if panel.window.isVisible {
            panel.window.makeKeyAndOrderFront(nil)
            return
        }

        // A sheet has no close button because it has a Done button. Standing
        // on its own it needs the red one too, or the only way out is a
        // button someone has to go looking for.
        panel.window.styleMask.insert(.closable)
        panel.window.isMovableByWindowBackground = false
        panel.prepareToShow()

        // Once placed, the position is the user's — hence the autosave. Only
        // the very first appearance is arranged, and it is arranged up and to
        // the left of the rain so that both are reachable at once.
        let placement = "GlyphOverflowSettingsWindow"
        panel.window.setFrameAutosaveName(placement)
        if !panel.window.setFrameUsingName(placement) {
            panel.window.setFrameOrigin(
                NSPoint(x: max(0, window.frame.minX - 60),
                        y: window.frame.maxY - panel.window.frame.height + 60))
        }
        panel.window.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Glyph Overflow"
        alert.informativeText = """
            A native Metal port of Rezmason's Matrix.

            Matrix — © 2018 Rezmason — MIT license
            github.com/Rezmason/matrix

            Glyph Overflow — © 2026 Hugo Pipping — MIT license

            Glyph sets derive from fonts by George Douros, Robert Pfeffer \
            and Teague Chrystie. The full licence text is inside this app, \
            at Contents/Resources/LICENSE.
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
