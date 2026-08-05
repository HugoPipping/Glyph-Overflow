import AppKit
import Metal
import QuartzCore
import ScreenSaver

/// The screensaver view.
///
/// `@objc(GlyphOverflowView)` is required: macOS looks this class up by name via
/// the NSPrincipalClass key in Info.plist, so the Objective-C runtime name has
/// to be stable and must not be mangled by Swift.
@objc(GlyphOverflowView)
public final class GlyphOverflowView: ScreenSaverView {

    private let metalLayer = CAMetalLayer()
    private var renderer: RainRenderer?

    /// Shown instead of the animation when Metal could not start, so a
    /// failure looks like a failure rather than an ordinary black screen.
    private var errorLabel: NSTextField?

    // MARK: - Init

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    /// The settings string the current renderer was built from, so a change
    /// made in the panel can be noticed and acted on.
    private var configuredQuery: String?

    /// Set when settings change; acted on at the next frame. Dragging a slider
    /// posts a change per event, and rebuilding the renderer that often would
    /// stutter — coalescing to once per frame keeps the live preview smooth.
    private var needsRebuild = false

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setUp() {
        applyFrameRate()

        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        // Two in flight is enough for a steady 60fps here and keeps one fewer
        // full-resolution buffer resident.
        metalLayer.maximumDrawableCount = 2
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = NSColor.black.cgColor
        // Resize instantly with the view instead of animating, which would
        // otherwise show a stretched frame during display changes.
        metalLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]

        layer = metalLayer
        wantsLayer = true

        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)

        rebuildRenderer()
        updateDrawableSize()
    }

    @objc private func settingsChanged() {
        needsRebuild = true
    }

    /// Honour the `fps` setting. The original throttles drawing to it; here the
    /// animation timer simply runs at that rate, which also lets the CPU idle
    /// between frames instead of waking to skip work.
    private func applyFrameRate() {
        let fps = Settings.shared.effectiveConfig.fps
        animationTimeInterval = 1.0 / max(1.0, min(60.0, fps))
    }

    /// Set once the window has reported itself visible at least once.
    ///
    /// The skip below is deliberately conservative. Drawing into a covered
    /// window is pure waste, but a host whose window never reports `.visible`
    /// would leave the screensaver black — much worse than the waste. So we
    /// only trust occlusion after seeing it work at least once.
    private var hasEverBeenVisible = false

    private var isVisibleOnScreen: Bool {
        guard let window else {
            // No window: nothing to draw into anyway.
            return false
        }
        if window.occlusionState.contains(.visible) {
            hasEverBeenVisible = true
            return true
        }
        return !hasEverBeenVisible
    }

    @objc private func occlusionChanged() {
        // Nothing to do beyond letting animateOneFrame re-check; kept as a
        // hook so the notification has an observer to attach to.
        needsDisplay = true
    }

    /// Builds (or rebuilds) the renderer from the saved settings.
    ///
    /// Almost everything depends on configuration at construction time — grid
    /// size, glyph atlas, palette ramp, which effect pass runs — so a settings
    /// change means a new renderer rather than a mutation.
    private func rebuildRenderer() {
        let query = Settings.shared.queryString
        let config = Settings.shared.effectiveConfig

        renderer = RainRenderer(layer: metalLayer, config: config)
        configuredQuery = query

        if renderer == nil {
            showError(RainRenderer.lastError ?? "unknown Metal failure")
        } else {
            errorLabel?.removeFromSuperview()
            errorLabel = nil
        }
    }

    // MARK: - Sizing
    //
    // Three known macOS 26 screensaver traps are handled here:
    //   1. the view's initial bounds is 0x0
    //   2. bounds can arrive in backing pixels rather than points
    //   3. the layer needs an explicit contentsScale or Retina renders blurry

    private func updateDrawableSize() {
        var size = bounds.size

        // Trap 1: empty bounds. Fall back to the screen we are on.
        if size.width < 1 || size.height < 1 {
            size = window?.screen?.frame.size
                ?? NSScreen.main?.frame.size
                ?? CGSize(width: 1920, height: 1080)
        }

        let scale = window?.backingScaleFactor ?? 2.0

        // Trap 2: if bounds already came in backing pixels, multiplying by the
        // scale again would double the drawable. Clamp to the physical screen.
        var pixelWidth = size.width * scale
        var pixelHeight = size.height * scale
        if let screen = window?.screen ?? NSScreen.main {
            let maxWidth = screen.frame.width * screen.backingScaleFactor
            let maxHeight = screen.frame.height * screen.backingScaleFactor
            if pixelWidth > maxWidth * 1.5 || pixelHeight > maxHeight * 1.5 {
                pixelWidth = size.width
                pixelHeight = size.height
            }
        }

        // Assign only on change: contentsScale and drawableSize both
        // invalidate the layer, and this runs every frame.
        if metalLayer.contentsScale != scale {
            metalLayer.contentsScale = scale      // Trap 3
        }

        // Deliberately NOT setting metalLayer.frame.
        //
        // This is the view's *backing* layer, so AppKit owns its frame and
        // keeps it in step with the view. Assigning to it fights AppKit: on
        // the next layout pass the view's own frame gets synced back from the
        // layer, which moved the settings panel's preview to the bottom-left
        // corner a frame or two after it appeared. Worse when bounds was
        // momentarily empty, because the fallback below is screen-sized.

        let drawable = CGSize(width: max(1, pixelWidth), height: max(1, pixelHeight))
        if metalLayer.drawableSize != drawable {
            metalLayer.drawableSize = drawable
        }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
        layoutErrorLabel()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()

        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(occlusionChanged),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    // MARK: - Animation

    /// When this view was last told to start, which is what decides whether a
    /// later keystroke belongs to our session or ended it. See `SaverLifetime`.
    private var startedAt = Date()
    /// How long we have been deciding that nobody is looking.
    private var unseenSince: Date?

    public override func startAnimation() {
        // Wake first, and before `super`, so the timer starts at the real frame
        // rate. Being told to start *is* the session beginning again, and it is
        // the way back for a sleeping instance the host decides to reuse: the
        // other way back reads occlusion, and occlusion never reports a
        // full-screen saver window as visible. Forgetting this line leaves such
        // an instance asleep at one frame every two seconds, returning early
        // every time — which is to say, a black screensaver.
        isDormant = false
        applyFrameRate()

        super.startAnimation()
        startedAt = Date()
        unseenSince = nil
        // Settings may have changed while we were stopped — the panel writes
        // to preferences, it does not talk to the view directly.
        if renderer == nil || configuredQuery != Settings.shared.queryString {
            rebuildRenderer()
        }
        updateDrawableSize()
        renderer?.resetClock()
    }

    public override func stopAnimation() {
        super.stopAnimation()
        // Never actually called for an installed screensaver — macOS does not
        // send it, which is the whole reason SaverLifetime exists — but it is
        // the correct thing to do when it does arrive, and it costs nothing.
        releaseRenderer()
    }

    private func releaseRenderer() {
        renderer = nil
        configuredQuery = nil
    }

    /// True while we have slowed the animation timer right down.
    private var isDormant = false

    /// Stop waking sixty times a second to decide there is still nothing to do.
    ///
    /// The check itself is cheap, but asking the window server for the idle
    /// time at 60Hz is not free and neither is the timer. Once a second is
    /// plenty to notice a session starting again.
    private func goDormant() {
        guard !isDormant else { return }
        isDormant = true
        // Two seconds, not one. Nothing is being computed at each tick any
        // more — see the fast path in animateOneFrame — so this is only how
        // often the timer itself wakes the process at all.
        animationTimeInterval = 2
        super.stopAnimation()
        super.startAnimation()
    }

    private func wakeUp() {
        guard isDormant else { return }
        isDormant = false
        applyFrameRate()
        super.stopAnimation()
        super.startAnimation()
    }

    public override func animateOneFrame() {
        super.animateOneFrame()

        if needsRebuild {
            needsRebuild = false
            if configuredQuery != Settings.shared.queryString {
                rebuildRenderer()
                applyFrameRate()
            }
        }

        // Already asleep: there is nothing to work out.
        //
        // Every question the policy asks costs a round trip to another process
        // — how long since the user touched anything, is the screen locked, is
        // System Settings in front — and none of them can change the answer
        // once we are asleep, because the exemptions only apply to an instance
        // that was still being drawn. Asking them anyway, once a second,
        // forever, was most of what a sleeping saver cost.
        //
        // Waking is somebody else's job: the host calls `startAnimation` when a
        // session begins, and that resets everything. Occlusion is read as a
        // second way back in — it is a local property with no round trip, and
        // it is the one signal that works for a preview.
        if isDormant {
            guard window?.occlusionState.contains(.visible) == true else { return }
            unseenSince = nil
            wakeUp()
            if renderer == nil { rebuildRenderer() }
            updateDrawableSize()
            renderer?.draw()
            return
        }

        // Is anyone still looking? macOS never tells a screensaver its session
        // has ended, so the view has to work it out. See `SaverLifetime` for
        // what does and does not answer that question.
        let now = Date()
        let situation = SaverLifetime.Situation(
            isPreview: isPreview,
            inSaverHost: SaverLifetime.inSaverHost,
            hasWindow: window != nil,
            windowLevel: window?.level.rawValue ?? 0,
            occlusionSaysVisible: isVisibleOnScreen,
            startedAt: startedAt,
            lastInputAt: SaverLifetime.lastInput(now: now),
            screenIsLocked: SaverLifetime.screenIsLocked,
            beingConfigured: SaverLifetime.beingConfigured,
            secondsUnseen: unseenSince.map { now.timeIntervalSince($0) } ?? 0,
            now: now)

        switch SaverLifetime.verdict(for: situation) {
        case .draw:
            unseenSince = nil
            wakeUp()
            if renderer == nil { rebuildRenderer() }
            updateDrawableSize()
            renderer?.draw()
        case .skip:
            if unseenSince == nil { unseenSince = now }
        case .release:
            if unseenSince == nil { unseenSince = now }
            releaseRenderer()
        case .sleep:
            // Not exit(0). macOS relaunches the host straight away, so quitting
            // turned one process rendering forever into a new one every half
            // minute, each paying its start-up cost in CPU and a burst of GPU.
            // A process that draws nothing costs nothing; this is that.
            if unseenSince == nil { unseenSince = now }
            releaseRenderer()
            goDormant()
        }
    }

    /// Drawing happens entirely through the Metal layer, so there is nothing
    /// for AppKit to draw. Overriding this to do nothing avoids AppKit
    /// clearing the layer underneath us.
    public override func draw(_ rect: NSRect) {}

    // MARK: - Clicking
    //
    // The screensaver itself never sees a click — one dismisses it, which is
    // the whole point of a screensaver. This is for the app, the full screen
    // view and the panel's preview.

    /// Called on a double click, when something has asked to be told. The app
    /// uses it to go full screen and back.
    public var doubleClickAction: (() -> Void)?

    public override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let doubleClickAction {
            doubleClickAction()
            return
        }

        let point = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return }
        // The shaders measure y from the bottom, and so does an AppKit view,
        // so this needs no flip — one of the few places in this port where the
        // two conventions agree.
        renderer?.addClickRipple(at: SIMD2(Float(point.x / bounds.width),
                                           Float(point.y / bounds.height)))
    }

    // MARK: - Settings

    /// Held for the lifetime of the view; the host asks for `configureSheet`
    /// and expects the window to stay alive while it is on screen.
    private var sheetController: ConfigureSheet?

    public override var hasConfigureSheet: Bool { true }

    public override var configureSheet: NSWindow? {
        // The **same** window every time, which is what the host expects. An
        // earlier version built a fresh panel on each ask, and the Options
        // button then worked exactly once: the host holds on to the first
        // window it is given, so every later press was presenting a window
        // nobody had a reference to any more while the one on screen stayed
        // put. Building it once and handing it back settles that.
        //
        // What cannot simply be left running behind a closed panel is the live
        // preview — its own Metal renderer and animation timer — so that part
        // is torn down on close and built again here.
        let controller = sheetController ?? ConfigureSheet()
        sheetController = controller
        controller.prepareToShow()
        return controller.window
    }

    // MARK: - Error display

    private func showError(_ message: String) {
        let label = NSTextField(labelWithString: "Matrix Rain failed to start:\n\(message)")
        label.textColor = .systemRed
        label.backgroundColor = .black
        label.drawsBackground = true
        label.alignment = .center
        label.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        label.maximumNumberOfLines = 0
        addSubview(label)
        errorLabel = label
        layoutErrorLabel()
    }

    private func layoutErrorLabel() {
        guard let label = errorLabel else { return }
        label.frame = NSRect(x: 0, y: bounds.midY - 40, width: bounds.width, height: 80)
    }
}
