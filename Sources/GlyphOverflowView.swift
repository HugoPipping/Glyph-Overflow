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

    /// A still frame of the rain, sitting behind the Metal layer.
    ///
    /// Nothing on screen ever sees it — the Metal layer is opaque and covers
    /// it exactly. It exists for everything that draws this view *without* a
    /// GPU: `cacheDisplay`, `CALayer.render(in:)`, and whatever System
    /// Settings uses to make the tile in its screen-saver list. A Metal
    /// layer's contents live in a drawable the window server composites, not
    /// in the layer tree, so all of those paths get an empty picture from a
    /// view whose backing layer is the Metal layer itself. Measured: a
    /// snapshot of this view had zero lit pixels while the same view was
    /// plainly full of rain.
    ///
    /// So the backing layer is now an ordinary container, the poster is its
    /// first sublayer and the Metal layer sits on top. Live drawing is
    /// unchanged; a snapshot gets a picture of the rain instead of nothing.
    private let posterLayer = CALayer()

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
        // Deliberately no background colour. A Metal layer has no contents a
        // CPU snapshot can draw — its picture lives in a drawable the window
        // server composites — so `CALayer.render(in:)` draws only its
        // background, and a black one paints over the poster underneath. With
        // none, a snapshot falls through to the poster while the live drawable
        // still covers it completely on screen.
        metalLayer.backgroundColor = nil
        // Resize instantly with the view instead of animating, which would
        // otherwise show a stretched frame during display changes.
        metalLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]

        posterLayer.contentsGravity = .resizeAspectFill
        posterLayer.masksToBounds = true
        posterLayer.backgroundColor = NSColor.black.cgColor
        posterLayer.actions = ["bounds": NSNull(), "position": NSNull(),
                               "contents": NSNull()]
        if let poster = GlyphOverflowView.posterImage {
            posterLayer.contents = poster
        }

        let container = CALayer()
        container.backgroundColor = NSColor.black.cgColor
        container.actions = ["bounds": NSNull(), "position": NSNull(),
                             "sublayers": NSNull()]
        container.addSublayer(posterLayer)
        container.addSublayer(metalLayer)

        layer = container
        wantsLayer = true

        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: Settings.didChange, object: nil)

        rebuildRenderer()
        updateDrawableSize()
    }

    /// The still frame, read once from the bundle that holds it.
    ///
    /// The same picture the screen-saver list is offered as `thumbnail.png`,
    /// at a size worth looking at when the view is large.
    private static let posterImage: CGImage? = {
        guard let url = ResourceLocator.url(forResource: "poster", withExtension: "jpg")
                ?? ResourceLocator.url(forResource: "thumbnail@2x", withExtension: "png"),
              let source = NSImage(contentsOf: url),
              let data = source.tiffRepresentation,
              let rep = NSBitmapImageRep(data: data)
        else { return nil }
        return rep.cgImage
    }()

    /// Both sublayers fill the backing layer.
    ///
    /// Called from every place the view's size can change rather than from
    /// `layout()` alone: a view that is snapshotted without ever being laid
    /// out — which is exactly what a screen-saver list does — would otherwise
    /// have a poster of zero size, and a zero-sized layer draws nothing.
    private func layoutLayers() {
        posterLayer.frame = bounds
        metalLayer.frame = bounds
    }

    public override func layout() {
        super.layout()
        layoutLayers()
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
        layoutLayers()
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
        animationTimeInterval = 1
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

        // Is anyone still looking? macOS never tells a screensaver its session
        // has ended, so the view has to work it out. See `SaverLifetime` for
        // what does and does not answer that question.
        let now = Date()
        let around = SaverLifetime.surroundings(now: now)
        let situation = SaverLifetime.Situation(
            isPreview: isPreview,
            inSaverHost: SaverLifetime.inSaverHost,
            hasWindow: window != nil,
            occlusionSaysVisible: isVisibleOnScreen,
            startedAt: startedAt,
            lastInputAt: around.lastInput,
            screenIsLocked: around.screenIsLocked,
            beingConfigured: around.beingConfigured,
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
