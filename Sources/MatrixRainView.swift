import AppKit
import Metal
import QuartzCore
import ScreenSaver

/// The screensaver view.
///
/// `@objc(MatrixRainView)` is required: macOS looks this class up by name via
/// the NSPrincipalClass key in Info.plist, so the Objective-C runtime name has
/// to be stable and must not be mangled by Swift.
@objc(MatrixRainView)
public final class MatrixRainView: ScreenSaverView {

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

    /// Until the settings panel lands in M10, the configuration comes from
    /// MATRIX_CONFIG — a Rezmason URL or query string. Empty means "classic".
    static func currentConfig() -> MatrixConfig {
        let link = ProcessInfo.processInfo.environment["MATRIX_CONFIG"] ?? ""
        return ConfigParams.build(link: link).config
    }

    private func setUp() {
        animationTimeInterval = 1.0 / 60.0

        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = NSColor.black.cgColor
        // Resize instantly with the view instead of animating, which would
        // otherwise show a stretched frame during display changes.
        metalLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]

        layer = metalLayer
        wantsLayer = true

        renderer = RainRenderer(layer: metalLayer, config: MatrixRainView.currentConfig())
        if renderer == nil {
            showError(RainRenderer.lastError ?? "unknown Metal failure")
        }

        updateDrawableSize()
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

        metalLayer.contentsScale = scale          // Trap 3
        metalLayer.frame = CGRect(origin: .zero, size: size)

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
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    // MARK: - Animation

    public override func startAnimation() {
        super.startAnimation()
        updateDrawableSize()
        renderer?.resetClock()
    }

    public override func stopAnimation() {
        super.stopAnimation()
    }

    public override func animateOneFrame() {
        super.animateOneFrame()
        updateDrawableSize()
        renderer?.draw()
    }

    /// Drawing happens entirely through the Metal layer, so there is nothing
    /// for AppKit to draw. Overriding this to do nothing avoids AppKit
    /// clearing the layer underneath us.
    public override func draw(_ rect: NSRect) {}

    public override var hasConfigureSheet: Bool { false }
    public override var configureSheet: NSWindow? { nil }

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
