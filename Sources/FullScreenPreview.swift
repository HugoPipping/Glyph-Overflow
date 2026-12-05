import AppKit

/// A borderless full-screen window showing the rain at the current settings.
///
/// Two uses: checking a configuration at real size without waiting for the
/// screensaver to kick in, and running the thing as an ambient display in its
/// own right. It reads the same settings and reacts to changes live, so you
/// can leave it up while tuning the panel.
///
/// Dismissed by any key, click, or losing focus — the same reflexes a
/// screensaver trains.
final class FullScreenPreview: NSObject, NSWindowDelegate {

    /// Whether a double click leaves full screen.
    ///
    /// On by default, because it is the way back in and out that the app's own
    /// window uses. Off for anyone clicking ripples in earnest: with ripples
    /// on, a fast second click is a second ripple, not an instruction to
    /// leave, and having the rain vanish mid-flurry is maddening. A key still
    /// always gets out, whatever this says, so there is no way to be stuck.
    ///
    /// Kept in this side's own preferences rather than in the settings: it is
    /// how you like the mouse to behave, not part of any configuration.
    private static let doubleClickKey = "GlyphOverflowDoubleClickExits"

    static var doubleClickExits: Bool {
        get {
            UserDefaults.standard.object(forKey: doubleClickKey) as? Bool ?? true
        }
        set { UserDefaults.standard.set(newValue, forKey: doubleClickKey) }
    }

    private var windows: [NSWindow] = []
    private var views: [GlyphOverflowView] = []
    private var monitor: Any?

    private static var active: FullScreenPreview?

    /// Shows the rain full screen. `allScreens` covers every display;
    /// otherwise just the one under the pointer.
    @discardableResult
    static func show(allScreens: Bool = false) -> FullScreenPreview? {
        active?.dismiss()
        let preview = FullScreenPreview()
        guard preview.build(allScreens: allScreens) else { return nil }
        active = preview
        return preview
    }

    private func build(allScreens: Bool) -> Bool {
        let mouse = NSEvent.mouseLocation
        let screens = allScreens
            ? NSScreen.screens
            : [NSScreen.screens.first { $0.frame.contains(mouse) }
               ?? NSScreen.main].compactMap { $0 }

        guard !screens.isEmpty else { return false }

        for screen in screens {
            let window = NSWindow(contentRect: screen.frame,
                                  styleMask: [.borderless],
                                  backing: .buffered,
                                  defer: false,
                                  screen: screen)
            // These are held in `windows` and dropped in dismiss(); without
            // this, closing one would release it a second time. See the note
            // in EditableSheetWindow.
            window.isReleasedWhenClosed = false
            // Above normal windows but below the real screensaver, so this
            // never competes with the thing it is previewing.
            window.level = .init(Int(CGWindowLevelForKey(.maximumWindow)) - 1)
            window.backgroundColor = .black
            window.isOpaque = true
            window.ignoresMouseEvents = false
            window.collectionBehavior = [.fullScreenAuxiliary, .stationary,
                                         .canJoinAllSpaces, .ignoresCycle]
            window.delegate = self

            guard let view = GlyphOverflowView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                isPreview: false
            ) else { continue }
            view.autoresizingMask = [.width, .height]
            window.contentView = view
            window.orderFrontRegardless()
            view.startAnimation()

            windows.append(window)
            views.append(view)
        }

        guard !windows.isEmpty else { return false }

        NSCursor.hide()

        // A borderless window is awkward to make key, so watch events
        // globally-ish instead of relying on the responder chain.
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self else { return nil }

            // Any key always gets out. That stays true whatever the click
            // settings are, so there is no way to end up stuck in here.
            if event.type == .keyDown {
                self.dismiss()
                return nil
            }

            // With rings or waves on a click, a single click belongs to the rain and a
            // double click leaves — the same gesture that brought the app to
            // full screen in the first place, unless that has been switched
            // off, in which case every click is the rain's and only a key
            // gets out.
            if Settings.shared.effectiveConfig.clicksPlay, event.type == .leftMouseDown {
                if event.clickCount >= 2, FullScreenPreview.doubleClickExits {
                    self.dismiss()
                    return nil
                }
                return event
            }

            self.dismiss()
            return nil
        }

        windows.first?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    func dismiss() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        NSCursor.unhide()
        for view in views {
            view.stopAnimation()
            view.removeFromSuperview()
        }
        views.removeAll()
        for window in windows {
            window.delegate = nil
            window.orderOut(nil)
        }
        windows.removeAll()
        if FullScreenPreview.active === self { FullScreenPreview.active = nil }
    }
}
