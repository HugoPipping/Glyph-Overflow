import AppKit
import Foundation

/// Deciding whether anyone is still looking at us, and what to do if not.
///
/// ## The problem
///
/// macOS never calls `stopAnimation` on a third-party screensaver. It calls
/// `startAnimation`, the session ends, and the view goes on rendering until
/// something kills the process. Apple's own developer forums carry the same
/// report from other savers; their DTS puts it down to the compatibility shim
/// that runs every `.saver` inside `legacyScreenSaver`. Instances pile up — one
/// machine had three of ours in a single host, each drawing a full screen of
/// rain — and between them they can eat most of a GPU for something nobody can
/// see. The ExtensionKit screensaver API that Apple's own savers use, and which
/// does not have this problem, is private.
///
/// ## What does not work
///
/// Measured from inside the real host, over a run covering every path:
///
/// - **Occlusion.** `occlusionState` never once reported `.visible` for a
///   full-screen saver window — not for leftovers, and not while the rain was
///   genuinely on screen either. It only works for the small preview inside the
///   settings panel.
/// - **Window level.** A leftover sits at level 0. So does the screensaver that
///   is actually being displayed. The only other value seen was the desktop
///   level, which is the wallpaper role.
///
/// Both were tried because both are what everyone reaches for, and neither can
/// tell a live saver from a dead one here.
///
/// ## What does work
///
/// A screensaver session is *always* ended by input. That is what a screensaver
/// is: it shows while nobody is touching the machine and vanishes the moment
/// somebody does. So if input has happened **since we were started**, the
/// session we were started for is over — whatever the window says about itself.
///
/// That holds for every path without a threshold to tune:
///
/// - the real screensaver: starts, no input while it shows, input dismisses it
/// - the full-screen **Preview** button: the click starts it, the next input
///   ends it, and the same rule notices
/// - a leftover: was started long ago, and the user has typed a great deal
///   since
///
/// ## Except while the screen is locked
///
/// There is input that plainly does not mean "stop": typing a password. The
/// keystroke that wakes the machine puts the password prompt up **with the
/// screensaver still running behind it**, and then the password itself is more
/// input — more still if it was mistyped. Under the bare rule that reads as a
/// dismissal, so the rain would go black behind the prompt and, thirty seconds
/// into a stubborn password, the process would quit with the lock screen up.
///
/// So while the screen is locked, input says nothing and we go on drawing. A
/// leftover cannot use this as a way back in: one that had already decided
/// nobody was looking stays decided, so locking the screen wakes only the
/// instance that was genuinely being shown when it happened.
///
/// The same applies while the settings are being worked on — our own panel
/// open, or System Settings itself out in front. Input then is somebody
/// adjusting the screensaver, not dismissing it, and a saver that switched
/// itself off halfway through being configured would be its own kind of
/// nuisance. As with the lock screen, only an instance that was already being
/// drawn may take advantage of it.
///
/// The one thing this must never do is stop the app, the full-screen view, or
/// either preview — so those are excluded first, by construction rather than by
/// judgement.
enum SaverLifetime {

    /// Everything the decision depends on, gathered so it can be decided
    /// without a window server and tested without one.
    struct Situation {
        /// The small preview: the thumbnail in System Settings, and the live
        /// preview inside our own panel.
        var isPreview: Bool
        /// Running inside macOS's screensaver host rather than our own app.
        var inSaverHost: Bool
        var hasWindow: Bool
        /// Whether the window reports itself on screen. Only trustworthy for a
        /// preview; see above.
        var occlusionSaysVisible: Bool
        /// When this view was last told to start.
        var startedAt: Date
        /// When the user last touched the machine.
        var lastInputAt: Date
        /// Whether the password prompt is up. While it is, the saver may still
        /// be on screen behind it and input means nothing.
        var screenIsLocked: Bool
        /// Whether somebody is working on the settings — our panel open, or
        /// System Settings in front. Input then is configuration, not dismissal.
        var beingConfigured: Bool
        /// How long we have already been deciding that nobody is looking.
        var secondsUnseen: Double
        var now: Date
    }

    enum Verdict: Equatable {
        /// Draw the frame.
        case draw
        /// Skip it, but stay ready.
        case skip
        /// Skip it and give the GPU its memory back.
        case release
        /// Nobody is looking and nobody is going to: go properly quiet, and
        /// stop asking so often.
        ///
        /// This used to be `quit`, and quitting was wrong. macOS relaunches the
        /// host immediately — the wallpaper machinery wants one alive — so
        /// instead of one process rendering forever there was a fresh one every
        /// half minute, each paying its whole start-up cost: about twenty
        /// percent of a core and a half-second of GPU to build a renderer it
        /// would then never use. Measured on the machine it was meant to help:
        /// one host lived ninety-five seconds, quit, and was replaced two
        /// seconds later. Force-quitting had exactly the same effect, which is
        /// why doing it by hand never helped for long either.
        ///
        /// A process that draws nothing costs nothing. Leaving it alone is
        /// cheaper than killing it.
        case sleep
    }

    /// Input arriving within this long of being started is taken to be the
    /// input that *caused* the start — the click on Preview, or the keystroke
    /// that ended the previous session — rather than input that ends it.
    static let startGrace: TimeInterval = 1.5

    /// How long to go unseen before handing back the renderer's memory. Short,
    /// because rebuilding it is quick and a parked saver holding a full-screen
    /// float buffer for the tube is the thing worth avoiding.
    static let releaseAfter: TimeInterval = 5

    /// How long before going properly quiet — no renderer, and checking only
    /// once a second rather than sixty times. Long enough that a session which
    /// is merely paused — a display asleep, a space switched away from — is
    /// never mistaken for one that is finished.
    static let sleepAfter: TimeInterval = 30

    static func verdict(for s: Situation) -> Verdict {
        // Nothing outside the screensaver host may ever be stopped by this. The
        // app, the full-screen view and the panel's live preview all run the
        // same view class, and the app closes cleanly on its own — quitting it
        // from here would take the user's window away mid-use.
        guard s.inSaverHost else { return .draw }

        // A preview is watched *while* the user works, so the input rule says
        // nothing about it. Occlusion does work for these, and is all they need.
        if s.isPreview {
            return s.hasWindow && s.occlusionSaysVisible ? .draw : .skip
        }

        guard s.hasWindow else { return escalate(s) }

        // A password is input that does not mean stop. While the prompt is up
        // the saver is still on screen behind it, and a mistyped password is
        // more input still. Only an instance that was being drawn when the
        // screen locked may use this — otherwise every leftover would come
        // back to life the moment the machine locked, which is exactly when it
        // should be quietest.
        if s.screenIsLocked, s.secondsUnseen == 0 { return .draw }

        // Likewise while the settings are open: that input is somebody turning
        // the knobs, and a saver that shut itself down mid-adjustment would be
        // its own nuisance. Same guard — a leftover cannot climb back in.
        if s.beingConfigured, s.secondsUnseen == 0 { return .draw }

        // The session we were started for ends at the first input after we
        // started. Nothing about the window can tell us this; it reports the
        // same thing whether it is on screen or long dead.
        let inputSinceStart = s.lastInputAt.timeIntervalSince(s.startedAt) > startGrace
        return inputSinceStart ? escalate(s) : .draw
    }

    private static func escalate(_ s: Situation) -> Verdict {
        if s.secondsUnseen >= sleepAfter { return .sleep }
        if s.secondsUnseen >= releaseAfter { return .release }
        return .skip
    }

    // MARK: - Reading the situation

    /// Whether this process is macOS's screensaver host rather than our own app.
    ///
    /// `Bundle.main` inside a loaded `.saver` is the *host's* bundle, not ours,
    /// which is what makes this answerable at all.
    static let inSaverHost: Bool = {
        // Worked out once: a process does not change what it is, and this was
        // being asked every frame.
        let name = ProcessInfo.processInfo.processName
        if name.contains("legacyScreenSaver") || name.contains("ScreenSaverEngine") {
            return true
        }
        return Bundle.main.bundleIdentifier?.contains("ScreenSaver") ?? false
    }()

    // MARK: - Asking the system, but not sixty times a second
    //
    // Each of the three questions below is a round trip to another process, and
    // the view asks all three every frame. None of them can meaningfully change
    // inside a second — they are all measured in seconds — so the answers are
    // kept for one, and every instance in the process shares them. With three
    // leftover views in a host, as happens, that is one set of queries a second
    // between them instead of a hundred and eighty.
    //
    // Deliberately **not** a change to when anything is drawn. Deciding that
    // less often, or from a shortcut, is what blanked the screensaver: the
    // window of a saver that is genuinely on screen looks exactly like the
    // window of one that is not.

    private struct Surroundings {
        var takenAt: Date
        var lastInput: Date
        var screenIsLocked: Bool
        var beingConfigured: Bool
    }

    private static var cached: Surroundings?

    /// How stale an answer may be. Well under `startGrace`, so a cached idle
    /// time can never turn "input that started us" into "input that ended us".
    static let cacheFor: TimeInterval = 1

    static func surroundings(now: Date = Date())
        -> (lastInput: Date, screenIsLocked: Bool, beingConfigured: Bool) {
        if let cached, now.timeIntervalSince(cached.takenAt) < cacheFor,
           now >= cached.takenAt {
            return (cached.lastInput, cached.screenIsLocked, cached.beingConfigured)
        }
        let fresh = Surroundings(takenAt: now, lastInput: lastInput(now: now),
                                 screenIsLocked: screenIsLocked,
                                 beingConfigured: beingConfigured)
        cached = fresh
        return (fresh.lastInput, fresh.screenIsLocked, fresh.beingConfigured)
    }

    /// Whether the login window is covering the screen.
    ///
    /// Read rather than assumed, because the whole point is the case where the
    /// saver is still being drawn while somebody types a password at it.
    static var screenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Set by `ConfigureSheet` while its window is on screen.
    ///
    /// A flag rather than a search for the window, because the panel lives in
    /// the same process and knows perfectly well whether it is open.
    static var settingsPanelIsOpen = false

    /// Whether the settings are being worked on right now.
    static var beingConfigured: Bool {
        if settingsPanelIsOpen { return true }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return front == "com.apple.systempreferences"
    }

    /// When the user last touched the machine.
    ///
    /// Idle time needs no permission — unlike watching the events themselves,
    /// which would need Accessibility and would be an outrageous thing for a
    /// screensaver to ask for.
    static func lastInput(now: Date = Date()) -> Date {
        guard let anyEvent = CGEventType(rawValue: ~0) else { return now }
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState,
                                                           eventType: anyEvent)
        guard idle.isFinite, idle >= 0 else { return now }
        return now.addingTimeInterval(-idle)
    }
}
