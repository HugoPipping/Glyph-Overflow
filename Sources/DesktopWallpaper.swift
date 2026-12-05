import AppKit

/// The rain drawn as the desktop picture: behind everything, under the icons,
/// out of the way of the mouse.
///
/// A window per display, borderless, at one level above `.desktopWindow`.
/// That is the gap between the picture macOS is showing and the icons, which
/// are Finder's own window at `.desktopIconWindow` — so the rain replaces the
/// wallpaper without burying anything drawn on top of it.
///
/// Three things make it a wallpaper rather than a window that happens to be
/// at the back:
///
/// - **It ignores the mouse.** The desktop has to go on working: clicking an
///   icon, dragging a selection, the right-click menu. All of that is
///   Finder's, and a window that swallowed those clicks would break the
///   desktop to gain click-ripples. So a click cannot make a ripple here —
///   `ringEvery` and `waveEvery` still can.
/// - **It is on every Space and stays put.** `.canJoinAllSpaces` and
///   `.stationary`: switching desktops must not leave one of them with the
///   old picture, and the rain must not slide about during the animation.
/// - **It stops when nobody can see it.** A full-screen window over the top,
///   or a Space with no desktop showing, means every frame drawn is a frame
///   thrown away — so occlusion pauses the drawing rather than the GPU
///   working for nothing. This is a laptop, and the wallpaper is meant to be
///   left on.
final class DesktopWallpaper: NSObject {

    private var windows: [NSWindow] = []
    private var views: [GlyphOverflowView] = []

    private static var current: DesktopWallpaper?

    /// Posted whenever the rain goes onto the desktop or comes off it.
    ///
    /// Two things switch it now — the View menu and the settings panel — and
    /// each has to follow the other. The app also listens, to put its window
    /// away and bring it back; that logic cannot live in here, which knows
    /// nothing about the app's window.
    static let didChange = Notification.Name("GlyphOverflowWallpaperDidChange")

    /// Whether the rain is on the desktop right now.
    static var isRunning: Bool { current != nil }

    /// Whether it should come back by itself.
    ///
    /// In this side's own preferences rather than in the settings: it is how
    /// you like the app to start, not part of any configuration, and a
    /// configuration is something you copy to other people.
    private static let rememberKey = "GlyphOverflowWallpaperMode"

    static var isRemembered: Bool {
        get { UserDefaults.standard.bool(forKey: rememberKey) }
        set { UserDefaults.standard.set(newValue, forKey: rememberKey) }
    }

    /// Puts the rain on the desktop. Returns false if no window could be made.
    @discardableResult
    static func start() -> Bool {
        if current != nil { return true }
        let wallpaper = DesktopWallpaper()
        guard wallpaper.build() else { return false }
        current = wallpaper
        isRemembered = true
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }

    /// Takes it off, and does not expect it back.
    static func stop() {
        current?.teardown()
        current = nil
        isRemembered = false
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Takes it down without forgetting it — for quitting, where the whole
    /// point of remembering is that the next launch puts it straight back.
    static func shutDown() {
        current?.teardown()
        current = nil
    }

    @discardableResult
    static func toggle() -> Bool {
        if isRunning {
            stop()
            return false
        }
        return start()
    }

    // MARK: - Building

    /// The level between the desktop picture and the icons.
    static var level: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    }

    static let behavior: NSWindow.CollectionBehavior =
        [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]

    private func build() -> Bool {
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame,
                                  styleMask: [.borderless],
                                  backing: .buffered,
                                  defer: false,
                                  screen: screen)
            // Held in `windows` and dropped in teardown, so AppKit must not
            // release it as well. Same note as EditableSheetWindow.
            window.isReleasedWhenClosed = false
            window.level = DesktopWallpaper.level
            window.collectionBehavior = DesktopWallpaper.behavior
            window.ignoresMouseEvents = true
            window.backgroundColor = .black
            window.isOpaque = true
            // Otherwise it vanishes the moment another app is clicked, which
            // is every moment a wallpaper is doing its job.
            window.hidesOnDeactivate = false
            window.isExcludedFromWindowsMenu = true

            guard let view = GlyphOverflowView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                isPreview: false
            ) else { continue }
            view.autoresizingMask = [.width, .height]
            window.contentView = view

            // Ordered front *regardless*: a wallpaper window is never key and
            // never becomes key, and orderFront alone does nothing for a
            // window at this level in an app that is not active.
            window.orderFrontRegardless()
            view.startAnimation()

            NotificationCenter.default.addObserver(
                self, selector: #selector(occlusionChanged(_:)),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)

            windows.append(window)
            views.append(view)
        }

        guard !windows.isEmpty else {
            teardown()
            return false
        }

        // Displays come and go — a lid closes, a monitor is unplugged, the
        // resolution changes. Each of those leaves a window sized for a screen
        // that is no longer there, so the whole set is built again.
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        return true
    }

    @objc private func screensChanged() {
        let sizes = NSScreen.screens.map(\.frame)
        guard sizes != windows.map(\.frame) else { return }
        teardown()
        _ = build()
    }

    /// Draws only while something can be seen.
    @objc private func occlusionChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow,
              let index = windows.firstIndex(of: window) else { return }
        let visible = window.occlusionState.contains(.visible)
        visible ? views[index].startAnimation() : views[index].stopAnimation()
    }

    private func teardown() {
        NotificationCenter.default.removeObserver(self)
        for view in views {
            view.stopAnimation()
            view.removeFromSuperview()
        }
        views.removeAll()
        for window in windows {
            window.contentView = nil
            window.orderOut(nil)
        }
        windows.removeAll()
    }

    deinit { teardown() }
}
