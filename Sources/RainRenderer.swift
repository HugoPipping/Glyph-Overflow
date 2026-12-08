import CoreGraphics
import Foundation
import Metal
import QuartzCore
import simd

/// Uniform block for the rain passes.
///
/// **The field order here must match `struct RainUniforms` in Rain.metal
/// exactly.** Scalars come first in an even count so the `SIMD2` block starts
/// 8-byte aligned, then vectors, then the matrix, then flags as `UInt32`.
/// Expected stride is 304 bytes; the renderer asserts it at startup, because
/// a silent mismatch here shows up as inexplicably corrupted rendering.
struct RainUniforms {
    var numColumns: Float = 0
    var numRows: Float = 0
    var time: Float = 0
    var tick: Float = 0

    var animationSpeed: Float = 1
    var fallSpeed: Float = 0.3
    var cycleSpeed: Float = 0.03
    var cycleFrameSkip: Float = 1

    var brightnessDecay: Float = 1
    var raindropLength: Float = 0.75
    var glyphSequenceLength: Float = 57
    var glyphHeightToWidth: Float = 1

    var glyphVerticalSpacing: Float = 1
    var glyphEdgeCrop: Float = 0
    var baseBrightness: Float = -0.5
    var baseContrast: Float = 1.1

    var glintBrightness: Float = -1.5
    var glintContrast: Float = 2.5
    var brightnessOverride: Float = 0
    var brightnessThreshold: Float = 0

    var density: Float = 1
    var forwardSpeed: Float = 0.25
    var msdfPxRange: Float = 4
    var slantScale: Float = 1

    var rippleType: Float = -1
    var rippleScale: Float = 30
    var rippleSpeed: Float = 0.2
    var rippleThickness: Float = 0.2

    /// The band of depth a pass draws, and how far its edges bleed into the
    /// neighbouring bands. Set per pass, not per frame. `sliceFade` of zero
    /// means "draw everything", which is what every pass but the volumetric
    /// slices wants.
    var sliceLo: Float = 0
    var sliceHi: Float = 1
    var sliceFade: Float = 0
    var messageLegibility: Float = 0.5
    var clockLegibility: Float = 0.5
    /// Splitting one legibility into two made the scalar count odd, and the
    /// count has to stay even for the `SIMD2` block below to start 8-byte
    /// aligned. Spelled out on both sides rather than left to each compiler's
    /// padding to arrive at the same answer by itself.
    var legibilityPad: Float = 0

    var layerBrightness: Float = 1
    /// How much this sheet's glyphs cover what is behind them rather than
    /// adding to it (deep-matrix's `glyphOpacity`). 0 adds, as the film's own
    /// rain does. The slot was `layerBlur` once, then a pad.
    var glyphOpacity: Float = 0
    /// This rain's seed, as the offset its column hashes take: the dive gives
    /// each rain its own. 0 is the rain as ever. (Once a pad.)
    var columnSeed: Float = 0
    var pad3: Float = 0

    var slantVec = SIMD2<Float>(1, 0)
    var quadSize = SIMD2<Float>(1, 1)
    var screenSize = SIMD2<Float>(1, 1)
    var glyphTextureGridSize = SIMD2<Float>(8, 8)
    var glyphMSDFSize = SIMD2<Float>(512, 512)
    var glintMSDFSize = SIMD2<Float>(512, 512)
    var messageGridSize = SIMD2<Float>(8, 8)
    var messageMSDFSize = SIMD2<Float>(512, 512)
    var clockGridSize = SIMD2<Float>(8, 8)
    var clockMSDFSize = SIMD2<Float>(512, 512)

    var glyphTransform = matrix_identity_float2x2

    var skipIntro: UInt32 = 1
    var loops: UInt32 = 0
    var showDebugView: UInt32 = 0
    var volumetric: UInt32 = 0
    var isPolar: UInt32 = 0
    var isolateCursor: UInt32 = 1
    var isolateGlint: UInt32 = 0
    var hasThunder: UInt32 = 0
    var hasBaseTexture: UInt32 = 0
    var hasGlintTexture: UInt32 = 0
    var wordUsesCursorColor: UInt32 = 0
    var clockUsesCursorColor: UInt32 = 0
    var pad1: UInt32 = 0
}

/// Must match `struct DiveCellUniforms` in Rain.metal: the glyph a dive is
/// flying into, held for the raindrop and symbol passes.
struct DiveCellUniformsSwift {
    var heldCell = SIMD2<Float>(-1, -1)
    var heldFloor: Float = -1
    var heldFreeze: Float = 0
    var heldSymbol: Float = -1
    var heldPad: Float = 0
}

/// Must match `struct DiveDrawUniforms` in Rain.metal. All zero is "no dive",
/// the rain drawn as ever.
struct DiveDrawUniformsSwift {
    var centre = SIMD2<Float>(0, 0)
    var aim = SIMD2<Float>(0, 0)
    var home = SIMD2<Float>(0, 0)
    var pick = SIMD2<Float>(-1, -1)
    var worldSize = SIMD2<Float>(1, 1)
    var scale: Float = 1
    var on: Float = 0
    var portal: Float = 0
    var open: Float = 0
    var bright: Float = 0
    var fill: Float = 1
    var chosenFill: Float = 0
    var flash: Float = 0
    var floorLight: Float = 0.35
    var cellPx: Float = 10
    var glyphColumns: Float = 40
    var seed: Float = 0
    var shape: Float = 0
    var workedTime: Float = 0
    // The front rain, glued to the chosen glyph.
    var frontShift = SIMD2<Float>(0, 0)
    var frontAim = SIMD2<Float>(0, 0)
    var frontTurnX = SIMD2<Float>(1, 0)
    var frontTurnY = SIMD2<Float>(0, 1)
    var madeFront = SIMD2<Float>(0, 0)
    var frontLevel: Float = 0
    var inner: Float = 1
    var frontScale: Float = 1
    var frontPx: Float = 10
    var frontSeed: Float = 0
    var frontOver: Float = 0
    var madeFrontSeed: Float = 0
    var glow: Float = 1
    var normalPx: Float = 10
    // Made of rain.
    var made: Float = 0
    var madeOn: Float = 0
    var madeOwn: Float = 0.3
    var madeSpeed: Float = 1
    var madeBright: Float = 1
    // A sheet's glyphs opening (1), or the front sheet's rain (2).
    var winOn: Float = 0
    var winColumns: Float = 12
    var winSeed: Float = 0
    var winOwn: Float = 1
    var winOpenAt: Float = 2
    var winCellPx: Float = 10
    var winTime: Float = 0
    var wash: Float = 0
    /// The chosen glyph's colour: its tint table entry and how much.
    var chosenTint = SIMD2<Float>(0, 0)
    /// The world behind the glyph drawn at this share of the picture's size
    /// (deep-matrix's diveWorldResolution, eased), in the corner of its texture.
    var worldScale: Float = 1
    var maskUnused: Float = 0
    /// The one-glyph mask: 1 skips where the chosen glyph covers wholly (the
    /// sheets behind), 2 outside its strokes (the world behind it).
    var mask: Float = 0
    /// The sheets behind, faded out late in a dive (Stop in a dive).
    var fadeOut: Float = 0
    var maskPad = SIMD2<Float>(0, 0)
}

/// Must match `struct HighPassUniforms` in Rain.metal.
struct HighPassUniformsSwift {
    var threshold: Float = 0.1
}

/// Must match `struct BlurUniforms` in Rain.metal.
struct BlurUniformsSwift {
    var direction = SIMD2<Float>(1, 0)
    var width: Float = 1
    var height: Float = 1
}

/// Must match `struct SheetBlurUniforms` in Rain.metal.
///
/// Not to be confused with `BlurUniformsSwift` above, which belongs to the
/// bloom and carries a fixed three-tap kernel. This one has a radius, because
/// a sheet's blur is a setting.
struct SheetBlurUniformsSwift {
    var direction = SIMD2<Float>(1, 0)
    var texelSize = SIMD2<Float>(1, 1)
    var radius: Float = 0
}

/// Must match `struct CombineUniforms` in Rain.metal.
struct CombineUniformsSwift {
    var bloomStrength: Float = 0.7
}

/// Must match `struct CRTUniforms` in Rain.metal.
///
/// The overall strength setting does not appear here: it is folded into these
/// values as they are filled in, so the shader receives final numbers.
struct CRTUniformsSwift {
    var outputSize = SIMD2<Float>(1, 1)
    var warp = SIMD2<Float>(0, 0)
    var fill: Float = 1
    var corner: Float = 0.15
    var vignette: Float = 0.3
    var bezel: Float = 0.85

    var scanSpacing: Float = 4
    var scanStrength: Float = 0.55
    var beamBloom: Float = 0.5

    var maskKind: Int32 = 0
    var maskPitch: Float = 3
    var maskStrength: Float = 0.5
    var brightness: Float = 1

    // `float3` is sixteen-byte aligned on both sides, so both languages pad
    // the same four bytes in ahead of this. Keep it where it is, or check the
    // arithmetic again if it moves.
    var glowTint = SIMD3<Float>(1, 1, 1)
    var decay: Float = 0
    var flickerGain: Float = 1
    var roll: Float = 0
    var rollPosition: Float = 0

    var time: Float = 0
    var noise: Float = 0
    var noiseSize: Float = 2
    var jitter: Float = 0
    var rgbShift: Float = 0
    var ambient: Float = 0
    /// Whole frames, not seconds. The static walks the noise tile forward by a
    /// fixed step each frame; a float count of seconds would lose its footing
    /// after a few hours of a screensaver being left on.
    var frameIndex: UInt32 = 0
    var jitterHeight: Float = 1
    var vertical: Int32 = 0
    var lens: Float = 0
    var rasterZoom: Float = 1
    var rasterShare: Float = 0
    var paintedStrength: Float = 0
    var rasterPad: Float = 0
    var rasterShift = SIMD2<Float>(0, 0)
}

/// Must match `struct MirrorUniforms` in Rain.metal.
struct MirrorUniforms {
    /// x, y, and the time the click happened. A far-past time means inactive,
    /// which is the state the original starts in and the only state a
    /// screensaver ever sees.
    var clicks = (SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9))
    var time: Float = 0
    var aspectRatio: Float = 1
    var sourceAspectRatio: Float = 1
    var unused: Float = 0
}

/// Which pass colours the final image. Mirrors the `effects` table in
/// regl/main.js; unknown names fall back to `palette`, as in the original.
enum EndEffect {
    case palette
    case stripe
    case image
    case mirror
    case none

    init(configEffect: String) {
        switch configEffect {
        case "none": self = .none
        case "plain", "palette": self = .palette
        case "customStripes", "stripes", "pride", "transPride", "trans": self = .stripe
        case "image": self = .image
        case "mirror": self = .mirror
        default: self = .palette
        }
    }
}

/// The colour system's pieces that are not per frame: a hue from degrees, and a
/// layer's own colour from its settings. Port of deep-matrix's js/regl/tint.js.
enum Tint {
    /// How many colours a cell can name. Entry 0 is "the layer's own".
    static let tableSize = 16

    /// A vivid colour, degrees round the colour wheel: 0 red, 120 green,
    /// 240 blue. Its brightest channel is 1, as the tint wants a hue.
    static func hueRGB(_ degrees: Double) -> SIMD3<Float> {
        let wrapped = degrees.isFinite ? (degrees.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360) : 0
        let h = wrapped / 60
        let x = Float(1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        switch h {
        case ..<1: return SIMD3(1, x, 0)
        case ..<2: return SIMD3(x, 1, 0)
        case ..<3: return SIMD3(0, 1, x)
        case ..<4: return SIMD3(0, x, 1)
        case ..<5: return SIMD3(x, 0, 1)
        default: return SIMD3(1, 0, x)
        }
    }

    /// Any colour as the tint wants it: brightest channel 1.
    static func asHue(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        rgb / max(1e-6, rgb.max())
    }

    /// A layer's own colour: hue and how much, or nothing. Both are clamped
    /// here, where they are used, rather than where they are read — the box in
    /// the panel takes anything — to the ranges the web reads them into, so a
    /// link gives the same picture on both.
    static func layer(amount: Double, hue: Double) -> SIMD4<Float> {
        let a = amount.isFinite ? Float(max(0, min(1, amount))) : 0
        let h = hue.isFinite ? max(0, min(360, hue)) : 0
        return a > 0 ? SIMD4(hueRGB(h), a) : .zero
    }
}

/// Must match `struct BackgroundUniforms` in Rain.metal.
/// Mirrors `WaveUniforms` in Rain.metal.
struct WaveUniformsSwift {
    var clicks = (SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9))
    var time: Float = 0
    var aspectRatio: Float = 1
    var strength: Float = 1
    var speed: Float = 1
    var travels: Float = 1
    var lifetime: Float = 5
    /// How broad the travelling packet is, as a share of the screen's height.
    var width: Float = 0.11
    var pad1: Float = 0
}

/// Mirrors `CounterUniforms` in Rain.metal. The `float4` and `float3` are
/// sixteen-byte aligned on both sides, so the two layouts agree member for
/// member without padding written by hand.
struct CounterUniformsSwift {
    var origin = SIMD2<Float>(0, 0)
    var cellSize = SIMD2<Float>(0, 0)
    var atlasGrid = SIMD2<Float>(1, 1)
    var atlasSize = SIMD2<Float>(1, 1)
    var digits = SIMD4<Float>(-1, -1, -1, -1)
    var color = SIMD3<Float>(1, 1, 1)
    var count: Float = 0
    var pxRange: Float = 4
}

struct BackgroundUniformsSwift {
    var texelSize = SIMD2<Float>(0, 0)
    var dim: Float = 0.45
    var blur: Float = 0.25
    var pictureScale = SIMD2<Float>(1, 1)
}

/// How much of a picture to sample so it fills the screen without being
/// distorted — "Fill Screen", not "Stretch to Fill".
///
/// Under 1 on the axis that has to give: a picture wider than the screen keeps
/// its full height and loses some width, and the other way round. Equal
/// shapes give (1, 1) and nothing is cropped.
func pictureCoverScale(pictureWidth: Int, pictureHeight: Int,
                       screenAspect: Float) -> SIMD2<Float> {
    // A picture with no size is not a shape to fit anything to; leaving it
    // uncropped is the only answer that cannot make things worse.
    guard pictureWidth > 0, pictureHeight > 0,
          screenAspect > 0, screenAspect.isFinite else {
        return SIMD2(1, 1)
    }
    let pictureAspect = Float(pictureWidth) / Float(pictureHeight)
    return pictureAspect > screenAspect
        ? SIMD2(screenAspect / pictureAspect, 1)   // wider than the screen: crop the sides
        : SIMD2(1, pictureAspect / screenAspect)   // taller: crop top and bottom
}

/// Must match `struct ClickRipples` in Rain.metal.
struct ClickRipplesUniforms {
    var clicks = (SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9), SIMD3<Float>(0, 0, -1e9),
                  SIMD3<Float>(0, 0, -1e9))
    var type: Float = -1
    var scale: Float = 30
    var speed: Float = 0.2
    var thickness: Float = 0.2
    var glyphHeightToWidth: Float = 1
    var lifetime: Float = 6
    var pad0: Float = 0
    var pad1: Float = 0
}

/// Must match `struct PaletteUniforms` in Rain.metal.
struct PaletteUniforms {
    var backgroundColor = SIMD3<Float>(0, 0, 0)
    var cursorColor = SIMD3<Float>(1, 1, 1)
    var glintColor = SIMD3<Float>(1, 1, 1)
    var cursorIntensity: Float = 2
    var glintIntensity: Float = 1
    var ditherMagnitude: Float = 0.05
    var time: Float = 0
}

/// Drives the rain: four GPU state passes, a glyph render pass, then colour.
///
/// The four state passes are fragment shaders writing to small ping-ponged
/// textures — one texel per grid cell, not per screen pixel. That's the
/// original's design and the reason the whole thing is cheap: the CPU sends
/// almost nothing per frame.
final class RainRenderer {

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private weak var layer: CAMetalLayer?

    private(set) static var lastError: String?

    private var config: MatrixConfig
    private var uniforms = RainUniforms()
    private var paletteUniforms = PaletteUniforms()

    // Grid dimensions. Note numRows comes from config.numColumns — the
    // original's grid is square in cells, with aspect handled separately.
    private let numRows: Int
    private let numColumns: Int
    private let numQuadRows: Int
    private let numQuadColumns: Int

    /// One sheet of rain: its own grid, its own simulation, its own look.
    ///
    /// The main rain is the first of these and the only one text is written
    /// into. The rest are the faux-3D layers — flat sheets at other scales,
    /// drawn into the same buffer, which is what makes them cheap: additive
    /// blending with no depth buffer means a layer is one more pass over the
    /// same pixels, not a second scene.
    private final class RainLayer {
        let columns: Int
        let rows: Int
        /// How this sheet differs from the main one.
        let brightness: Float
        let fallSpeedScale: Float
        let cycleSpeedScale: Float
        let dropLengthScale: Float
        let blur: Float
        /// Only the main sheet carries the clock and any words: a message
        /// repeated at three scales at once is noise, not a message.
        let isMain: Bool
        /// The rain behind the glyph a dive is flying into (the web's B): the
        /// main rain's size, drawn only into the world the glyph opens onto.
        var isInner = false
        /// The sheet behind (2), the middle (1) or in front (0), for how fast
        /// it grows in a dive; nil for the main rain.
        var sheet: Int?
        /// The sheet's own colour, hue and how much (see `Tint`).
        let tint: SIMD4<Float>
        /// How much its glyphs cover what is behind them; 0 adds its light to
        /// it. Drawn with the "over" blend when above 0.
        var opacity: Float = 0

        // Ping-ponged state, indexed by tick parity.
        var intro: [MTLTexture] = []
        var raindrop: [MTLTexture] = []
        var symbol: [MTLTexture] = []
        var effect: [MTLTexture] = []

        init(columns: Int, rows: Int, brightness: Float = 1,
             fallSpeedScale: Float = 1, cycleSpeedScale: Float = 1,
             dropLengthScale: Float = 1, blur: Float = 0, isMain: Bool = false,
             tint: SIMD4<Float> = .zero) {
            self.columns = max(1, columns)
            self.rows = max(1, rows)
            self.brightness = brightness
            self.fallSpeedScale = fallSpeedScale
            self.cycleSpeedScale = cycleSpeedScale
            self.dropLengthScale = dropLengthScale
            self.blur = blur
            self.isMain = isMain
            self.tint = tint
        }
    }

    /// Furthest first, so the main sheet and anything in front are drawn over
    /// the top. Additive blending makes the order irrelevant to the result;
    /// it is kept meaningful anyway because it is how the code reads.
    private var layers: [RainLayer] = []
    private var mainLayer: RainLayer { layers.first { $0.isMain } ?? layers[0] }

    // The main sheet's state, kept as properties because everything else
    // already refers to them by name.
    private var introState: [MTLTexture] { mainLayer.intro }
    private var raindropState: [MTLTexture] { mainLayer.raindrop }
    private var symbolState: [MTLTexture] { mainLayer.symbol }
    private var effectState: [MTLTexture] { mainLayer.effect }

    private var rainOutput: MTLTexture?
    /// The tint, beside the rain's light: which colour each pixel's light is.
    /// Nil whenever nothing asks for a colour, which is most looks.
    private var rainTint: MTLTexture?
    private var outputWidth = 0
    private var outputHeight = 0

    // Bloom: three pyramids of five levels, each half the previous.
    private static let pyramidHeight = 5
    private var highPassPyramid: [MTLTexture] = []
    private var hBlurPyramid: [MTLTexture] = []
    private var vBlurPyramid: [MTLTexture] = []
    private var bloomOutput: MTLTexture?
    private let bloomEnabled: Bool
    /// The tint's own bloom, blurred exactly as the light's is, so the glow's
    /// colour is the colour of the light it came from. Only while `tintOn`.
    private var tintHighPassPyramid: [MTLTexture] = []
    private var tintHBlurPyramid: [MTLTexture] = []
    private var tintVBlurPyramid: [MTLTexture] = []
    private var bloomTintOutput: MTLTexture?

    /// Whether the tint is drawn at all. Decided once, as the renderer is
    /// built: a look with every colour at 0, or an effect that does not colour
    /// by the palette, draws one picture and pays for nothing more.
    private let tintOn: Bool
    /// The colours the cells name, by the effect state's B (see `cellTint` in
    /// Rain.metal). Entry 0 is never read: it means the layer's own.
    private var tintTable = [SIMD4<Float>](repeating: .zero, count: Tint.tableSize)
    /// How white a coloured head's heart goes: 0 all colour, 1 a white glyph in
    /// a coloured glow. The web's `labCursorWhite` default.
    private static let tintCursorWhite: Float = 0.5

    /// Where a sheet that is out of focus is drawn before it is blurred.
    ///
    /// Half the rain's size on each side, and deliberately: the sheet is about
    /// to be blurred, so the detail thrown away is detail that would have been
    /// destroyed a moment later. Two of them, because a separable blur reads
    /// one and writes the other. Allocated only when a sheet asks for it.
    private var sheetTargets: [MTLTexture] = []
    /// Their tints, while `tintOn`: a blurred sheet's colour is blurred with it.
    private var sheetTintTargets: [MTLTexture] = []
    private var sheetsNeedBlur: Bool { layers.contains { $0.blur > 0 } || nearBlurActive }

    /// Whether the volumetric mode is blurring its near columns.
    private var nearBlurActive: Bool { config.volumetric && config.nearBlur > 0 }

    /// How many bands the blurred range is cut into.
    ///
    /// Not a setting. Four is enough because the bands overlap and a column
    /// crossing between them hands its light over rather than jumping, so the
    /// number is not something the eye can count.
    static let nearBlurSlices = 4

    /// How far the nearest columns blur at full strength, as a share of the
    /// screen's height.
    ///
    /// In screen terms, not in cells. A column at the lens is many cells tall,
    /// so a blur measured in cells is a rounding error on its own size — which
    /// is exactly how an earlier attempt came out looking sharp with a faint
    /// halo. The perspective has already made a near column large, so a screen
    /// measure needs no correction. Past about 5% the blur runs out of taps and
    /// starts spreading them instead; more than that wants another halving.
    static let nearBlurScreenShare = 0.04


    private var cameraUniforms = CameraUniforms()

    private let glyphMSDF: MTLTexture
    /// Set when the atlas was generated from an installed font rather than
    /// loaded from the bundle. Its glyph count and grid override the config's,
    /// which still describe the default atlas.
    private let customFont: FontDefinition?
    private let glintMSDF: MTLTexture
    private let baseTexture: MTLTexture
    private let glintTexture: MTLTexture
    /// The tile the tube's static is made of. See `crtFragment`.
    private let noiseTile: MTLTexture
    private let paletteTexture: MTLTexture
    private let glyphIndexTexture: MTLTexture
    private let stripeTexture: MTLTexture
    /// What the image and mirror effects show through the rain.
    private let effectPictureTexture: MTLTexture
    private let pictureTexture: MTLTexture?
    private let blackTexture: MTLTexture
    private let endEffect: EndEffect

    private let introPipeline: MTLRenderPipelineState
    private let raindropPipeline: MTLRenderPipelineState
    private let symbolPipeline: MTLRenderPipelineState
    private let effectPipeline: MTLRenderPipelineState
    private let rainPipeline: MTLRenderPipelineState
    /// The rain drawn into its light and its tint at once, and the colouring
    /// passes that read the tint. Built only while `tintOn`.
    private let rainTintPipeline: MTLRenderPipelineState?
    /// The same, drawn over what is behind rather than added to it, for a
    /// sheet whose glyphs cover (see `RainLayer.opacity`).
    private let rainCoverPipeline: MTLRenderPipelineState
    private let rainTintCoverPipeline: MTLRenderPipelineState?
    private let sheetCompositeCoverPipeline: MTLRenderPipelineState
    private let tintHighPassPipeline: MTLRenderPipelineState?
    private let paletteTintPipeline: MTLRenderPipelineState?
    private let backgroundTintPipeline: MTLRenderPipelineState?
    private let palettePipeline: MTLRenderPipelineState
    private let highPassPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private let combinePipeline: MTLRenderPipelineState
    private let stripePipeline: MTLRenderPipelineState
    private let imagePipeline: MTLRenderPipelineState
    private let mirrorPipeline: MTLRenderPipelineState
    private let blitPipeline: MTLRenderPipelineState
    private let counterPipeline: MTLRenderPipelineState
    private let wavePipeline: MTLRenderPipelineState
    /// Somewhere for the colouring pass to write while the wave resamples it.
    /// A pass cannot read the texture it is writing, and the wave reads every
    /// pixel at an offset.
    private var waveSource: MTLTexture?
    private var waveTargetWidth = 0
    private var waveTargetHeight = 0
    private let sheetBlurPipeline: MTLRenderPipelineState
    private let sheetCompositePipeline: MTLRenderPipelineState
    private let backgroundPipeline: MTLRenderPipelineState
    private let pictureHalvePipeline: MTLRenderPipelineState
    private let pictureBlurPipeline: MTLRenderPipelineState
    /// Nil when the tube is switched off, which is also when the pass is not
    /// encoded at all — an effect nobody asked for should cost nothing.
    private let crtPipeline: MTLRenderPipelineState?
    private let crtGlowPipeline: MTLRenderPipelineState?
    /// Film grain, the last pass of all. Nil, and never encoded, at 0.
    private let grainPipeline: MTLRenderPipelineState?
    /// What everything else draws into while the grain is on.
    private var grainSource: MTLTexture?
    /// The grain's own clock, in frames of the rain, so it holds still at 0.
    private var grainFrame: Double = 0
    /// The finished image, before the tube gets hold of it. Without the CRT
    /// pass the colour pass writes straight to the drawable, as it always has.
    private var crtSource: MTLTexture?
    /// The afterglow, ping-ponged. In linear light and in float, because a slow
    /// decay through eight bits stair-steps its way down visibly.
    private var crtGlow: [MTLTexture] = []
    private var crtTargetWidth = 0
    private var crtTargetHeight = 0
    private var crtGlowNeedsClearing = false
    /// For the decay, which is per second and has to be turned into per frame.
    private var lastFrameTime: Float = -1

    // Words and a clock written into the grid. The director decides what the
    // rain is saying; the texture is how the shaders hear about it.
    private let textDirector: GridTextDirector
    /// The phrases' atlas, and the clock's.
    ///
    /// Two, because the two can be set in different typefaces and an atlas is
    /// built for one face. When the faces match — the usual case — both point
    /// at the same texture and nothing extra is built or uploaded.
    private let messageMSDF: MTLTexture
    private let clockMSDF: MTLTexture
    /// Character → cell, one map per atlas.
    private let messageIndex: [Character: Int]
    private let clockIndex: [Character: Int]
    private var writtenTextTexture: MTLTexture?
    private var writtenGrid: GridText.Grid?
    /// Rebuilt only when what it says changes — once a second for a clock,
    /// rather than sixty times.
    private var writtenAt: Double = -1
    private var writtenSignature = ""
    private var messageGrid = SIMD2<Float>(8, 8)
    private var clockGrid = SIMD2<Float>(8, 8)

    /// The blurred copy of the picture, built once and kept. Nil until the
    /// first frame, and while the blur is off — at zero blur the full
    /// resolution original is the better thing to sample.
    private var preparedPicture: MTLTexture?
    /// What `preparedPicture` was built for. The blur is measured against the
    /// part of the picture actually on screen, so a change of shape means it
    /// has to be built again — a resize, not something that happens per frame.
    private var preparedForAspect: Float = 0

    private var tick: Int = 0
    private var startTime = CACurrentMediaTime()

    /// Kept so the atlas debug view can build its pipeline on demand.
    private let library: MTLLibrary

    private static let stateFormat: MTLPixelFormat = .rgba16Float   // "half float"
    private static let outputFormat: MTLPixelFormat = .rgba8Unorm
    private static let screenFormat: MTLPixelFormat = .bgra8Unorm
    /// The picture is averaged in linear light, where 8 bits are not enough:
    /// most of the code values in an sRGB image describe dark tones, and
    /// spreading those over a linear scale bands visibly.
    private static let pictureFormat: MTLPixelFormat = .rgba16Float

    // MARK: - Setup

    /// The dive under way, kept by whoever made this renderer so it carries
    /// on when a setting change makes a new one (see `DiveView`).
    let dive: DiveView

    init?(layer: CAMetalLayer?, config: MatrixConfig, dive: DiveView? = nil) {
        self.dive = dive ?? DiveView()
        // Catch struct-layout drift before it becomes a rendering mystery.
        let stride = MemoryLayout<RainUniforms>.stride
        guard stride == 304 else {
            RainRenderer.fail("RainUniforms stride is \(stride), expected 304 — "
                              + "Swift and Metal struct layouts have diverged")
            return nil
        }

        guard let device = MTLCreateSystemDefaultDevice() else {
            RainRenderer.fail("no Metal device available"); return nil
        }
        guard let queue = device.makeCommandQueue() else {
            RainRenderer.fail("could not create command queue"); return nil
        }
        guard let libraryURL = ResourceLocator.metallibURL() else {
            RainRenderer.fail("default.metallib not found"); return nil
        }
        let library: MTLLibrary
        do { library = try device.makeLibrary(URL: libraryURL) }
        catch { RainRenderer.fail("metallib: \(error.localizedDescription)"); return nil }

        self.device = device
        self.queue = queue
        self.layer = layer
        self.config = config
        self.library = library
        layer?.device = device

        // Grid. In volumetric mode the columns multiply to reach the
        // requested density, then overlap; in 2D density is pinned to 1.
        let volumetric = config.volumetric
        let density = (volumetric && config.effect != "none") ? config.density : 1.0
        // Clamped again here, not only where the parameter is read. This is
        // where the number becomes a texture, and Metal does not throw when a
        // texture descriptor is impossible — it asserts, and the process is
        // gone. A config assembled in code rather than from a link does not
        // pass through `ConfigParams` at all, so the guard has to live at the
        // point of use as well as at the door.
        let rows = min(MatrixConfig.gridLimit, max(1, config.numColumns))
        numRows = rows
        numColumns = min(MatrixConfig.gridLimit,
                         max(1, Int((Double(rows) * density).rounded(.down))))
        numQuadRows = volumetric ? numRows : 1
        numQuadColumns = volumetric ? numColumns : 1

        // Textures.
        func loadFont(_ name: String?) -> MTLTexture? {
            guard let name else { return nil }
            return try? TextureLoader.loadFont(name, device: device)
        }
        func loadSurface(_ name: String?) -> MTLTexture? {
            guard let name else { return nil }
            return try? TextureLoader.loadSurface(name, device: device)
        }
        guard let placeholder = TextureLoader.makePlaceholder(device: device) else {
            RainRenderer.fail("could not create placeholder texture"); return nil
        }
        // A glyph set generated from an installed font, if one is asked for.
        // It replaces the bundled atlas and brings its own glyph count, grid
        // and blank cells with it — none of which the config could know.
        var customFont: FontDefinition?
        var customAtlas: MTLTexture?
        if config.font == Fonts.customName, let family = config.resolvedGlyphFont {
            do {
                let set = try CustomGlyphSet.resolve(fontNamed: family,
                                                     characters: config.customGlyphs,
                                                     fill: config.glyphLetterSize)
                customAtlas = try TextureLoader.loadImage(atPath: set.atlasURL.path,
                                                          device: device)
                customFont = set.definition
            } catch {
                // Falling back to the bundled atlas keeps the rain running;
                // an unreadable font should not leave a black screen.
                RainRenderer.fail("could not build a glyph set from '\(family)': \(error)")
            }
        }

        guard let glyphs = customAtlas ?? loadFont(config.glyphMSDF) else {
            RainRenderer.fail("could not load glyph atlas '\(config.glyphMSDF)'"); return nil
        }
        glyphMSDF = glyphs
        self.customFont = customFont
        // The glyph atlas, not the 1×1 placeholder. A placeholder reads as full
        // coverage in every cell, so sampling it for the glint fills the screen
        // rather than drawing nothing — which is a poor way for a missing
        // texture to fail. `ConfigParams` switches `isolateGlint` off when
        // there is no glint atlas, so this should never be reached; it is here
        // because a config built by hand does not pass through that.
        glintMSDF = loadFont(config.glintMSDF) ?? glyphs
        baseTexture = loadSurface(config.baseTextureName) ?? placeholder
        glintTexture = loadSurface(config.glintTextureName) ?? placeholder
        // The placeholder is a single white texel, so a missing tile leaves the
        // static a flat, uniform lift rather than a black screen — visible as
        // wrong without being alarming, which is the right way for an asset to
        // go missing.
        noiseTile = (try? TextureLoader.loadNoiseTile(device: device)) ?? placeholder

        // The picture the rain falls over, and optionally its colours.
        let backgroundSource = BackgroundImage.Source(configValue: config.background,
                                                      path: config.backgroundImagePath)
        let pictureURL = BackgroundImage.resolve(backgroundSource)
        if let pictureURL {
            // sRGB, so every read of it lands in linear light: this one gets
            // blurred, and averaging gamma-encoded values darkens what it
            // touches.
            pictureTexture = try? TextureLoader.loadImage(atPath: pictureURL.path,
                                                          device: device, srgb: true)
            if pictureTexture == nil {
                RainRenderer.fail("could not load background picture at \(pictureURL.path)")
            }
        } else {
            pictureTexture = nil
        }

        // Palette from the picture, when asked and when there is one to read.
        var paletteEntries = config.palette
        if config.paletteFromBackground, let pictureURL,
           let derived = BackgroundImage.palette(from: pictureURL,
                                                 saturationBoost: config.paletteSaturation) {
            paletteEntries = derived
        }

        guard let palette = TextureLoader.makePaletteTexture(paletteEntries, device: device) else {
            RainRenderer.fail("could not build palette texture"); return nil
        }
        paletteTexture = palette

        // Table of atlas cells the symbol pass may pick from. With
        // skipBlankGlyphs off this is the identity, matching the original.
        let font = customFont ?? Fonts.all[config.font]
        let usable = font?.usableGlyphIndices(skippingBlanks: config.skipBlankGlyphs)
            ?? Array(0..<config.glyphSequenceLength)
        guard let indexTable = TextureLoader.makeGlyphIndexTexture(usable, device: device) else {
            RainRenderer.fail("could not build the glyph index table"); return nil
        }
        glyphIndexTexture = indexTable

        // The message atlas: one cell per character anything might write.
        // Built from the same generator as a custom glyph set, so it is cached
        // on disk and costs nothing after the first time.
        textDirector = GridTextDirector(config: config)

        /// One atlas for one face. Returns nil when there is nothing to draw.
        func atlas(face: String, characters: String, fill: Double)
            -> (texture: MTLTexture, grid: SIMD2<Float>, index: [Character: Int])? {
            guard !characters.isEmpty else { return nil }
            guard let set = try? CustomGlyphSet.resolve(fontNamed: face,
                                                        characters: characters,
                                                        fill: fill),
                  let texture = try? TextureLoader.loadImage(atPath: set.atlasURL.path,
                                                             device: device)
            else {
                RainRenderer.fail("could not build a message glyph set")
                return nil
            }
            var map: [Character: Int] = [:]
            for (i, character) in set.characters.enumerated() { map[character] = i }
            return (texture, SIMD2(Float(set.definition.glyphTextureGridSize.0),
                                   Float(set.definition.glyphTextureGridSize.1)), map)
        }

        /// The clock's own alphabet, cut out of the matrix code's glyphs and
        /// shipped as an atlas rather than built from a typeface. Twelve cells,
        /// in a fixed order, so the map is the order.
        func codeAtlas() -> (texture: MTLTexture, grid: SIMD2<Float>, index: [Character: Int])? {
            guard let texture = try? TextureLoader.loadFont(MatrixConfig.clockCodeFont,
                                                            device: device)
            else {
                RainRenderer.fail("could not load the clock's own glyphs")
                return nil
            }
            var map: [Character: Int] = [:]
            for (i, character) in MatrixConfig.clockCodeCharacters.enumerated() {
                map[character] = i
            }
            return (texture,
                    SIMD2(Float(MatrixConfig.clockCodeGrid.columns),
                          Float(MatrixConfig.clockCodeGrid.rows)),
                    map)
        }

        var builtIndex: [Character: Int] = [:]
        var builtAtlas: MTLTexture?
        var builtClockIndex: [Character: Int] = [:]
        var builtClockAtlas: MTLTexture?
        if !textDirector.isIdle {
            let wordFace = config.resolvedMessageFont
            let clockFace = config.resolvedClockFont
            if config.clockUsesCode {
                // The clock is set in the rain's own code; the messages still
                // need a typeface of their own.
                if let code = codeAtlas() {
                    builtClockAtlas = code.texture
                    clockGrid = code.grid
                    builtClockIndex = code.index
                }
                if let words = atlas(face: wordFace,
                                     characters: textDirector.messageCharacters(),
                                     fill: config.messageLetterSize) {
                    builtAtlas = words.texture
                    messageGrid = words.grid
                    builtIndex = words.index
                }
            } else if wordFace == clockFace,
                      config.messageLetterSize == config.clockLetterSize {
                // The same face at the same size serves both, so build it once
                // and let the two share it — no second texture, no second
                // upload. The size has to match as well as the face, because it
                // is baked into the atlas rather than applied when drawing.
                if let one = atlas(face: wordFace,
                                   characters: textDirector.requiredCharacters(),
                                   fill: config.messageLetterSize) {
                    builtAtlas = one.texture
                    messageGrid = one.grid
                    builtIndex = one.index
                    builtClockAtlas = one.texture
                    clockGrid = one.grid
                    builtClockIndex = one.index
                }
            } else {
                if let words = atlas(face: wordFace,
                                     characters: textDirector.messageCharacters(),
                                     fill: config.messageLetterSize) {
                    builtAtlas = words.texture
                    messageGrid = words.grid
                    builtIndex = words.index
                }
                if let clock = atlas(face: clockFace,
                                     characters: textDirector.clockCharacters(),
                                     fill: config.clockLetterSize) {
                    builtClockAtlas = clock.texture
                    clockGrid = clock.grid
                    builtClockIndex = clock.index
                }
            }
        }
        messageIndex = builtIndex
        messageMSDF = builtAtlas ?? placeholder
        clockIndex = builtClockIndex
        clockMSDF = builtClockAtlas ?? builtAtlas ?? placeholder

        endEffect = EndEffect(configEffect: config.effect)
        stripeTexture = TextureLoader.make1DTexture(
            TextureLoader.stripeColors(for: config), device: device) ?? placeholder

        // The image and mirror effects take a picture — not the same thing as
        // the background picture, which is `pictureTexture` and is drawn behind
        // the rain rather than through it. The original fetches one over the
        // network; offline, it has to be a local file.
        //
        // The effect's own `effectImage` first, then `url`, because that is
        // what an original link means by it. They were one setting here for a
        // while, which meant choosing a picture for the effect silently changed
        // the backdrop. Without either, a white placeholder leaves the rain
        // visible rather than a black screen.
        if let path = config.effectImagePath ?? config.backgroundImagePath {
            if let loaded = try? TextureLoader.loadImage(atPath: path, device: device) {
                effectPictureTexture = loaded
            } else {
                RainRenderer.fail("could not load image at \(path); using a blank background")
                effectPictureTexture = placeholder
            }
        } else {
            effectPictureTexture = placeholder
        }

        // 1x1 black stands in for bloom until M5, so the palette maths is
        // already the final version rather than a special case.
        guard let black = device.makeTexture(descriptor: {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
            d.usage = [.shaderRead]; d.storageMode = .shared
            return d
        }()) else {
            RainRenderer.fail("could not create bloom placeholder"); return nil
        }
        var zero: [UInt8] = [0, 0, 0, 0]
        black.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                      withBytes: &zero, bytesPerRow: 4)
        blackTexture = black

        // Pipelines.
        func pipeline(_ vertexName: String, _ fragmentName: String,
                      format: MTLPixelFormat, additiveBlend: Bool = false,
                      overBlend: Bool = false,
                      tintAttachment: Bool = false) -> MTLRenderPipelineState? {
            guard let vf = library.makeFunction(name: vertexName),
                  let ff = Self.fragment(fragmentName, in: library, config: config) else {
                RainRenderer.fail("missing shader function \(vertexName)/\(fragmentName)")
                return nil
            }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vf
            d.fragmentFunction = ff
            d.colorAttachments[0].pixelFormat = format
            if additiveBlend {
                // The original's blend: src one, dst one.
                d.colorAttachments[0].isBlendingEnabled = true
                d.colorAttachments[0].rgbBlendOperation = .add
                d.colorAttachments[0].alphaBlendOperation = .add
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .one
                d.colorAttachments[0].destinationAlphaBlendFactor = .one
            }
            // The tint, beside the light and blended the same way, so it is
            // added up — or covered — exactly as the light is.
            let attachments = tintAttachment ? [0, 1] : [0]
            for i in attachments {
                let a = d.colorAttachments[i]!
                a.pixelFormat = format
                guard additiveBlend || overBlend else { continue }
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                // Over: what is drawn hides what is there by its alpha, its
                // cover. The light is already multiplied by it.
                a.destinationRGBBlendFactor = overBlend ? .oneMinusSourceAlpha : .one
                a.destinationAlphaBlendFactor = overBlend ? .oneMinusSourceAlpha : .one
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        guard let p1 = pipeline("computeVertex", "introFragment", format: Self.stateFormat),
              let p2 = pipeline("computeVertex", "raindropFragment", format: Self.stateFormat),
              let p3 = pipeline("computeVertex", "symbolFragment", format: Self.stateFormat),
              let p4 = pipeline("computeVertex", "effectFragment", format: Self.stateFormat),
              let p5 = pipeline("rainVertex", "rainFragment",
                                format: Self.outputFormat, additiveBlend: true),
              let p6 = pipeline("screenVertex", "paletteFragment", format: Self.screenFormat),
              let p7 = pipeline("screenVertex", "bloomHighPassFragment", format: Self.outputFormat),
              let p8 = pipeline("screenVertex", "bloomBlurFragment", format: Self.outputFormat),
              let p9 = pipeline("screenVertex", "bloomCombineFragment", format: Self.outputFormat),
              let p10 = pipeline("screenVertex", "stripeFragment", format: Self.screenFormat),
              let p11 = pipeline("screenVertex", "imageFragment", format: Self.screenFormat),
              let p12 = pipeline("screenVertex", "mirrorFragment", format: Self.screenFormat),
              let p13 = pipeline("screenVertex", "blitFragment", format: Self.screenFormat),
              let p14 = pipeline("screenVertex", "backgroundPaletteFragment",
                                 format: Self.screenFormat),
              // The picture is prepared in linear light, so these two write
              // half float rather than 8-bit — averaging linear values in 8
              // bits would band badly in the darks.
              let p15 = pipeline("screenVertex", "pictureHalveFragment",
                                 format: Self.pictureFormat),
              let p16 = pipeline("screenVertex", "pictureBlurFragment",
                                 format: Self.pictureFormat),
              let p17 = pipeline("screenVertex", "sheetBlurFragment",
                                 format: Self.outputFormat),
              // Additive, because a sheet joins the rain the same way every
              // other sheet does.
              let p18 = pipeline("screenVertex", "sheetCompositeFragment",
                                 format: Self.outputFormat, additiveBlend: true),
              // Additive, the way every other glyph in this app joins the
              // picture. It is drawn into whatever the colouring pass wrote,
              // which is the tube's source when there is a tube.
              let p19 = pipeline("counterVertex", "counterFragment",
                                 format: Self.screenFormat, additiveBlend: true),
              let p20 = pipeline("screenVertex", "clickWaveFragment",
                                 format: Self.screenFormat),
              let p21 = pipeline("rainVertex", "rainFragment",
                                 format: Self.outputFormat, overBlend: true),
              let p22 = pipeline("screenVertex", "sheetCompositeCoverFragment",
                                 format: Self.outputFormat, overBlend: true)
        else {
            RainRenderer.fail("pipeline creation failed"); return nil
        }
        introPipeline = p1; raindropPipeline = p2; symbolPipeline = p3
        effectPipeline = p4; rainPipeline = p5; palettePipeline = p6
        highPassPipeline = p7; blurPipeline = p8; combinePipeline = p9
        stripePipeline = p10; imagePipeline = p11; mirrorPipeline = p12; blitPipeline = p13
        backgroundPipeline = p14
        pictureHalvePipeline = p15; pictureBlurPipeline = p16
        sheetBlurPipeline = p17; sheetCompositePipeline = p18
        counterPipeline = p19
        wavePipeline = p20
        rainCoverPipeline = p21
        sheetCompositeCoverPipeline = p22

        // The colour system's pipelines, only when something asks for a
        // colour and the palette is what colours the rain (the stripes, the
        // image and the mirror have colours of their own, as on the web).
        // Should one fail to build, the rain goes on in the palette's colours.
        let endEffectNow = EndEffect(configEffect: config.effect)
        if config.anyLayerTint && endEffectNow == .palette {
            rainTintPipeline = pipeline("rainVertex", "rainTintFragment",
                                        format: Self.outputFormat, additiveBlend: true,
                                        tintAttachment: true)
            rainTintCoverPipeline = pipeline("rainVertex", "rainTintFragment",
                                             format: Self.outputFormat, overBlend: true,
                                             tintAttachment: true)
            tintHighPassPipeline = pipeline("screenVertex", "bloomTintHighPassFragment",
                                            format: Self.outputFormat)
            paletteTintPipeline = pipeline("screenVertex", "paletteTintFragment",
                                           format: Self.screenFormat)
            backgroundTintPipeline = pipeline("screenVertex", "backgroundPaletteTintFragment",
                                              format: Self.screenFormat)
        } else {
            rainTintPipeline = nil
            rainTintCoverPipeline = nil
            tintHighPassPipeline = nil
            paletteTintPipeline = nil
            backgroundTintPipeline = nil
        }
        tintOn = rainTintPipeline != nil && rainTintCoverPipeline != nil
            && tintHighPassPipeline != nil
            && paletteTintPipeline != nil && backgroundTintPipeline != nil
        if config.anyLayerTint && endEffectNow == .palette && !tintOn {
            RainRenderer.fail("the colour system could not be built; showing the palette's colours")
        }

        // The tube. Built only when it is switched on, so a saver that never
        // uses it never compiles the pipelines or allocates the buffers. The
        // glow writes half float: it holds linear light, and a slow decay
        // through eight bits stair-steps its way down where you can see it.
        if config.crt {
            crtPipeline = pipeline("screenVertex", "crtFragment", format: Self.screenFormat)
            crtGlowPipeline = pipeline("screenVertex", "crtGlowFragment",
                                       format: Self.pictureFormat)
            if crtPipeline == nil || crtGlowPipeline == nil {
                RainRenderer.fail("the CRT pass could not be built; showing the plain image")
            }
        } else {
            crtPipeline = nil
            crtGlowPipeline = nil
        }
        // The dive's one-glyph mask, when the dive can be on and it isn't
        // switched off (diveGlyphMask=false).
        diveMaskPipeline = config.diveWorks && config.diveGlyphMask
            ? pipeline("rainVertex", "diveMaskFragment", format: .rg8Unorm) : nil

        if config.filmGrain > 0 {
            grainPipeline = pipeline("screenVertex", "grainFragment", format: Self.screenFormat)
            if grainPipeline == nil {
                RainRenderer.fail("the film grain could not be built; showing the picture without it")
            }
        } else {
            grainPipeline = nil
        }

        // No depth buffer, deliberately.
        //
        // Glyph quads are drawn with additive blending, which is
        // order-independent, so depth testing buys nothing. Worse, it does
        // active harm in volumetric mode: a quad writes depth across its whole
        // rectangle, including the transparent area around the glyph, so
        // nearer quads punch black holes in the rain behind them. Since every
        // column shares one depth, those holes read as moving vertical bars.
        //
        // Verified against the live original, which reports DEPTH_TEST
        // disabled. (regl's source has a `stateFlag(S_DEPTH_ENABLE, ...)`
        // declaration that looks like it enables depth by default — it does
        // not describe the resolved runtime state.)

        // Matches the original: no bloom work at all when either knob is off.
        bloomEnabled = config.bloomSize > 0 && config.bloomStrength > 0

        guard makeStateTextures() else { return nil }
        makeCursorReadback()
        configureUniforms()
        configureCamera(aspect: 1)
        configureDive()
        if layer != nil { describeForPerf() }
    }

    /// Builds the projection and model transform for volumetric mode.
    /// Port of the camera/transform section of rainPass.js.
    private func configureCamera(aspect: Float) {
        if config.volumetric && config.isometric {
            cameraUniforms.transform =
                Matrices.rotationX(.pi / 8)
                * Matrices.rotationY(.pi / 4)
                * Matrices.translation(0, 0, -1)
                * Matrices.scale(1, 1, 2)
            cameraUniforms.camera = aspect > 1
                ? Matrices.orthographic(left: -1.5 * aspect, right: 1.5 * aspect,
                                        bottom: -1.5, top: 1.5, near: -1000, far: 1000)
                : Matrices.orthographic(left: -1.5, right: 1.5,
                                        bottom: -1.5 / aspect, top: 1.5 / aspect,
                                        near: -1000, far: 1000)
        } else {
            cameraUniforms.transform = Matrices.translation(0, 0, -1)
            cameraUniforms.camera = Matrices.perspective(
                fovyRadians: .pi / 2, aspect: aspect, near: 0.0001, far: 1000)
        }
    }

    /// Builds the stack of sheets: the faux-3D layers behind, the main rain,
    /// and anything in front.
    private func makeLayers() {
        func scaled(_ scale: Double) -> (Int, Int) {
            // Rows follow columns, because the grid is square in cells; the
            // screen's shape is handled separately.
            let columns = max(4, Int((Double(numColumns) * max(0.05, scale)).rounded()))
            let rows = max(4, Int((Double(numRows) * max(0.05, scale)).rounded()))
            return (columns, rows)
        }

        var built: [RainLayer] = []

        // Furthest away first.
        if config.layer2On {
            let (columns, rows) = scaled(config.layer2Scale)
            built.append(RainLayer(columns: columns, rows: rows,
                                   brightness: Float(config.layer2Brightness),
                                   fallSpeedScale: Float(config.layer2FallSpeed),
                                   cycleSpeedScale: Float(config.layer2CycleSpeed),
                                   dropLengthScale: Float(config.layer2Drops),
                                   blur: Float(config.layer2Blur),
                                   tint: Tint.layer(amount: config.layer2Tint,
                                                    hue: config.layer2TintHue)))
            built.last?.sheet = 2
        }
        if config.layer1On {
            let (columns, rows) = scaled(config.layer1Scale)
            built.append(RainLayer(columns: columns, rows: rows,
                                   brightness: Float(config.layer1Brightness),
                                   fallSpeedScale: Float(config.layer1FallSpeed),
                                   cycleSpeedScale: Float(config.layer1CycleSpeed),
                                   dropLengthScale: Float(config.layer1Drops),
                                   blur: Float(config.layer1Blur),
                                   tint: Tint.layer(amount: config.layer1Tint,
                                                    hue: config.layer1TintHue)))
            built.last?.sheet = 1
        }

        built.append(RainLayer(columns: numColumns, rows: numRows, isMain: true,
                               tint: Tint.layer(amount: config.mainTint,
                                                hue: config.mainTintHue)))

        if config.frontLayer {
            let (columns, rows) = scaled(config.frontScale)
            built.append(RainLayer(columns: columns, rows: rows,
                                   brightness: Float(config.frontBrightness),
                                   fallSpeedScale: Float(config.frontFallSpeed),
                                   cycleSpeedScale: Float(config.frontCycleSpeed),
                                   dropLengthScale: Float(config.frontDrops),
                                   blur: Float(config.frontBlur),
                                   tint: Tint.layer(amount: config.layer0Tint,
                                                    hue: config.layer0TintHue)))
            built.last?.sheet = 0
        }

        // Which sheets cover what is behind them (deep-matrix's opacity). The
        // main rain and the sheets behind cover by Opacity once there is a
        // sheet behind to cover; the sheet in front by its own, always.
        let covers = !config.volumetric && (config.layer1On || config.layer2On)
        let opacity = covers ? RainRenderer.unit(config.glyphOpacity) : 0
        for layer in built { layer.opacity = opacity }
        if config.frontLayer, let front = built.last, !front.isMain {
            front.opacity = RainRenderer.unit(config.layer0Opacity)
        }

        layers = built

        // The rain behind the glyph a dive flies into, when there can be one.
        if config.diveWorks {
            let inner = RainLayer(columns: numColumns, rows: numRows,
                                  tint: Tint.layer(amount: config.mainTint,
                                                   hue: config.mainTintHue))
            inner.isInner = true
            innerLayer = inner
            // And its faux 3D sheets behind: the world behind the glyph is a
            // screen like this one, sheets and all.
            innerSheets = built.compactMap { outer -> RainLayer? in
                guard let sheet = outer.sheet, sheet != 0 else { return nil }
                let copy = RainLayer(columns: outer.columns, rows: outer.rows,
                                     brightness: outer.brightness,
                                     fallSpeedScale: outer.fallSpeedScale,
                                     cycleSpeedScale: outer.cycleSpeedScale,
                                     dropLengthScale: outer.dropLengthScale,
                                     blur: 0, tint: outer.tint)
                copy.isInner = true
                copy.sheet = sheet
                copy.opacity = outer.opacity
                return copy
            }
        } else {
            innerLayer = nil
            innerSheets = []
        }
    }

    /// The rain behind the glyph a dive is flying into; nil without the dive.
    private var innerLayer: RainLayer?
    /// The dive as this frame sees it (`DiveView.frame`).
    private var diveFrame = DiveView.Frame()
    /// The glyph held still and lit while it is dived into, for the main
    /// rain's raindrop and symbol passes.
    private var diveHeld = DiveCellUniformsSwift()
    /// The faux 3D sheets of the world behind the glyph, furthest first.
    private var innerSheets: [RainLayer] = []
    /// B dealt afresh this frame; and A, backing out.
    private var reseedInner = false
    private var reseedMain = false
    /// The world behind the chosen glyph, drawn before the main rain, which
    /// shows it through the glyph's strokes; and its tint, with the tint on.
    private var diveWorld: MTLTexture?
    private var diveWorldTint: MTLTexture?
    /// The one-glyph mask (deep-matrix's diveGlyphMask): where the chosen
    /// glyph covers wholly (R), and where its strokes are at all (G).
    private var diveMaskPipeline: MTLRenderPipelineState?
    private var diveMaskTexture: MTLTexture?
    /// The sheets behind the main rain, faded out late in a dive once its
    /// chosen glyph leaves less of the screen than Stop in a dive to show
    /// them in (deep-matrix's hideOuter): 1 shown, 0 gone, and where it heads.
    private var outerShown = 1.0
    private var outerTarget = 1.0
    /// The main rain's cells, read back for the dive to pick from.
    private var diveReadRaindrop: MTLTexture?
    private var diveReadSymbol: MTLTexture?
    private var diveReadEffect: MTLTexture?
    private let diveCellsLock = NSLock()
    private var diveCellsLatest: DiveView.Cells?
    private var lastDiveTime: Float?
    /// The rain's own clock this frame, unshifted, for the rains worked out
    /// inside the glyphs.
    private var diveClock: Float = 0
    /// Every sheet whose state is worked out each frame.
    private var steppedLayers: [RainLayer] {
        layers + innerSheets + (innerLayer.map { [$0] } ?? [])
    }

    /// A setting's share, clamped to 0–1 where it is used: the boxes take
    /// anything, and a NaN is nothing.
    private static func unit(_ value: Double) -> Float {
        value.isFinite ? Float(max(0, min(1, value))) : 0
    }

    private func makeStateTextures() -> Bool {
        makeLayers()
        func pair(width: Int, height: Int) -> [MTLTexture]? {
            var out: [MTLTexture] = []
            for _ in 0..<2 {
                let d = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: Self.stateFormat, width: width, height: height, mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]
                d.storageMode = .private
                guard let t = device.makeTexture(descriptor: d) else { return nil }
                out.append(t)
            }
            return out
        }
        for layer in steppedLayers {
            guard let i = pair(width: layer.columns, height: 1),
                  let r = pair(width: layer.columns, height: layer.rows),
                  let s = pair(width: layer.columns, height: layer.rows),
                  let e = pair(width: layer.columns, height: layer.rows) else {
                RainRenderer.fail("could not allocate state textures")
                return false
            }
            layer.intro = i; layer.raindrop = r; layer.symbol = s; layer.effect = e
        }

        // Zero them before first use.
        //
        // The original creates these buffers with `data: Array(...).fill(0)`.
        // Freshly allocated private Metal textures hold whatever was in that
        // memory, and the raindrop pass reads `previous.b` — the "has this
        // cell been activated yet" flag — on its very first frame. Garbage
        // there activates the whole grid at once while the intro's progress
        // value is still far negative, and `max(0, 1 - progress * 5)` then
        // adds a huge amount of brightness: the entire screen goes white and
        // stays that way for several seconds until progress catches up.
        //
        // Only visible with skipIntro=false, which is why it survived until
        // the intro sweep was actually looked at.
        guard let commandBuffer = queue.makeCommandBuffer() else { return false }
        for texture in steppedLayers.flatMap({ $0.intro + $0.raindrop + $0.symbol + $0.effect }) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            commandBuffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        return true
    }

    /// Copies the config into the uniform blocks. Everything here is constant
    /// for the life of the renderer except time and tick.
    private func configureUniforms() {
        let c = config
        uniforms.numColumns = Float(numColumns)
        uniforms.numRows = Float(numRows)
        uniforms.animationSpeed = Float(c.animationSpeed)
        uniforms.fallSpeed = Float(c.fallSpeed)
        uniforms.cycleSpeed = Float(c.cycleSpeed)
        uniforms.cycleFrameSkip = Float(c.cycleFrameSkip)
        uniforms.brightnessDecay = Float(c.brightnessDecay)
        uniforms.raindropLength = Float(c.raindropLength)
        uniforms.glyphSequenceLength = Float(customFont?.glyphSequenceLength
                                             ?? c.glyphSequenceLength)
        uniforms.glyphHeightToWidth = Float(c.glyphHeightToWidth)
        uniforms.glyphVerticalSpacing = Float(c.glyphVerticalSpacing)
        uniforms.glyphEdgeCrop = Float(c.glyphEdgeCrop)
        uniforms.baseBrightness = Float(c.baseBrightness)
        uniforms.baseContrast = Float(c.baseContrast)
        uniforms.glintBrightness = Float(c.glintBrightness)
        uniforms.glintContrast = Float(c.glintContrast)
        uniforms.brightnessOverride = Float(c.brightnessOverride)
        uniforms.brightnessThreshold = Float(c.brightnessThreshold)

        let density = (c.volumetric && c.effect != "none") ? c.density : 1.0
        uniforms.density = Float(density)
        uniforms.forwardSpeed = Float(c.forwardSpeed)
        uniforms.msdfPxRange = 4

        // Ripple type: -1 none, 0 box, 1 circle. The rings' main switch
        // silences the version's own ripples too, as on the web.
        switch c.ripplesOn ? c.rippleTypeName : nil {
        case "box": uniforms.rippleType = 0
        case "circle": uniforms.rippleType = 1
        default: uniforms.rippleType = -1
        }
        uniforms.rippleScale = Float(c.rippleScale)
        uniforms.rippleSpeed = Float(c.rippleSpeed)
        uniforms.rippleThickness = Float(c.rippleThickness)

        uniforms.messageLegibility = Float(c.messageLegibility)
        uniforms.clockLegibility = Float(c.clockLegibility)
        uniforms.wordUsesCursorColor = c.messageColorSource == "cursor" ? 1 : 0
        uniforms.clockUsesCursorColor = c.clockColorSource == "cursor" ? 1 : 0
        uniforms.messageGridSize = messageGrid
        uniforms.messageMSDFSize = SIMD2(Float(messageMSDF.width), Float(messageMSDF.height))
        uniforms.clockGridSize = clockGrid
        uniforms.clockMSDFSize = SIMD2(Float(clockMSDF.width), Float(clockMSDF.height))

        uniforms.slantVec = SIMD2(Float(cos(c.slant)), Float(sin(c.slant)))
        uniforms.slantScale = Float(1 / (abs(sin(2 * c.slant)) * (2.0.squareRoot() - 1) + 1))

        uniforms.quadSize = SIMD2(1 / Float(numQuadColumns), 1 / Float(numQuadRows))
        uniforms.glyphTextureGridSize = customFont.map {
            SIMD2(Float($0.glyphTextureGridSize.0), Float($0.glyphTextureGridSize.1))
        } ?? SIMD2(Float(c.glyphTextureGridColumns), Float(c.glyphTextureGridRows))
        uniforms.glyphMSDFSize = SIMD2(Float(glyphMSDF.width), Float(glyphMSDF.height))
        uniforms.glintMSDFSize = SIMD2(Float(glintMSDF.width), Float(glintMSDF.height))

        // Scale then rotate, matching mat2.fromScaling + mat2.rotate.
        //
        // Convention note 4: the angle is negated. Our v axis points the
        // opposite way from WebGL's, so an unnegated angle would spin glyphs
        // the wrong way.
        let sx: Float = c.glyphFlip ? -1 : 1
        let theta = Float(-c.glyphRotation * .pi / 180)
        let sn = sin(theta), cs = cos(theta)
        uniforms.glyphTransform = matrix_float2x2(
            columns: (SIMD2(sx * cs, sn), SIMD2(-sx * sn, cs)))

        uniforms.skipIntro = c.skipIntro ? 1 : 0
        uniforms.loops = c.loops ? 1 : 0
        uniforms.showDebugView = (c.effect == "none") ? 1 : 0
        uniforms.volumetric = c.volumetric ? 1 : 0
        uniforms.isPolar = c.isPolar ? 1 : 0
        uniforms.isolateCursor = c.isolateCursor ? 1 : 0
        uniforms.isolateGlint = c.isolateGlint ? 1 : 0
        uniforms.hasThunder = c.hasThunder ? 1 : 0
        uniforms.hasBaseTexture = c.hasBaseTexture ? 1 : 0
        uniforms.hasGlintTexture = c.hasGlintTexture ? 1 : 0

        paletteUniforms.backgroundColor = c.backgroundColor.simd
        paletteUniforms.cursorColor = c.cursorColor.simd
        paletteUniforms.glintColor = c.glintColor.simd
        paletteUniforms.cursorIntensity = Float(c.cursorIntensity)
        paletteUniforms.glintIntensity = Float(c.glintIntensity)
        paletteUniforms.ditherMagnitude = Float(c.ditherMagnitude)
    }

    func resetClock() {
        startTime = CACurrentMediaTime()
        clock = nil
        tick = 0
    }

    // MARK: - Space pauses the rain (deep-matrix's spacePauses, 8 Dec)

    /// Paused, for every renderer, and outlasting one made afresh for a
    /// changed setting.
    static var paused = false
    /// How long the easing to a stop, and back up, takes, in seconds.
    static let pauseEase = 0.5
    private var clock: Double?
    private var clockWall: CFTimeInterval = 0
    private var clockRate = 1.0

    /// The rain's clock: wall time since the start, slowed to a standstill
    /// over half a second while paused, and back up.
    private func rainClock() -> Double {
        let wall = CACurrentMediaTime()
        guard var c = clock else {
            clock = wall - startTime
            clockWall = wall
            return clock!
        }
        let dt = max(0, min(0.25, wall - clockWall))
        clockWall = wall
        let target = Self.paused ? 0.0 : 1.0
        let step = dt / Self.pauseEase
        clockRate = target > clockRate ? min(target, clockRate + step)
            : max(target, clockRate - step)
        c += dt * clockRate
        clock = c
        return c
    }

    // MARK: - Per-frame

    private func makeRenderTarget(width: Int, height: Int,
                                  format: MTLPixelFormat) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    private func ensureOutput(width: Int, height: Int) -> MTLTexture? {
        if let existing = rainOutput, outputWidth == width, outputHeight == height {
            return existing
        }
        guard let t = makeRenderTarget(width: width, height: height, format: Self.outputFormat)
        else { return nil }
        rainOutput = t
        rainTint = tintOn ? makeRenderTarget(width: width, height: height,
                                             format: Self.outputFormat) : nil
        outputWidth = width
        outputHeight = height

        // Pyramid levels are scaled by bloomSize, then halved per level.
        if bloomEnabled {
            let scale = config.bloomSize
            func pyramid() -> [MTLTexture] {
                (0..<Self.pyramidHeight).compactMap { i in
                    let divisor = 1 << i
                    return makeRenderTarget(
                        width: Int(Double(width) * scale) / divisor,
                        height: Int(Double(height) * scale) / divisor,
                        format: Self.outputFormat)
                }
            }
            highPassPyramid = pyramid()
            hBlurPyramid = pyramid()
            vBlurPyramid = pyramid()
            bloomOutput = makeRenderTarget(width: width, height: height, format: Self.outputFormat)
            if tintOn {
                tintHighPassPyramid = pyramid()
                tintHBlurPyramid = pyramid()
                tintVBlurPyramid = pyramid()
                bloomTintOutput = makeRenderTarget(width: width, height: height,
                                                   format: Self.outputFormat)
            }
        }

        sheetTargets = sheetsNeedBlur
            ? (0..<2).compactMap {
                _ in makeRenderTarget(width: max(1, width / 2), height: max(1, height / 2),
                                      format: Self.outputFormat)
            }
            : []
        sheetTintTargets = sheetsNeedBlur && tintOn
            ? (0..<2).compactMap {
                _ in makeRenderTarget(width: max(1, width / 2), height: max(1, height / 2),
                                      format: Self.outputFormat)
            }
            : []

        return t
    }

    // MARK: - Words and a clock

    /// Rasterises whatever the rain is saying into a grid-sized texture.
    ///
    /// The part of the grid the screen actually shows.
    ///
    /// Much less of it than the grid suggests, and not the part anyone would
    /// guess. Two things crop it, and the first is the one that matters:
    ///
    /// **The quad is scaled by the aspect ratio.** `rainVertex` ends with
    /// `pos.xy *= u.screenSize`, and `screenSize` is `(1, aspect)` on a wide
    /// screen. So the sheet of rain is drawn *taller than the viewport* and
    /// only its middle band is ever rasterised — on 16:9 with eighty rows,
    /// rows 15 to 65. The band is **centred**, which is the part that catches
    /// you out: row 0 is exactly as invisible as row 79.
    ///
    /// **`getUV` divides the vertical coordinate by `glyphHeightToWidth`,**
    /// which narrows it further on versions that set it above 1.
    ///
    /// Everything outside is still simulated — the drops fall there, and a
    /// cursor one row below the last visible row is real enough to write a
    /// character. It is only never *drawn*. Text placed there looks, from the
    /// front, exactly like text that failed to appear.
    ///
    /// Volumetric mode projects through a camera instead, and polar mode
    /// remaps the plane into a spiral where no band of cells is "the visible
    /// part", so both keep the whole grid.
    /// When the opening sweep has finished switching every column on, in the
    /// same clock the text director is given.
    ///
    /// From `introFragment`, which sets a column's intro time to
    /// `(simTime + offset) * fallSpeed / numRows * 100` and switches a cell on
    /// once that passes `1 - y / numRows`. The last cell to go is the one at
    /// the far end of the worst-offset column, and the offsets are bounded: up
    /// to -4 from the random term, and -2.5 to -4.5 from the shaped one. So
    /// -8.5 is the latest any column can start, and the sweep is over at
    /// `numRows / (100 * fallSpeed) + 8.5` in simulation time.
    private var introEndsAt: Double {
        guard !config.skipIntro else { return 0 }
        // A rain that never falls has an intro that never finishes, and text
        // held back for ever is a worse answer than text over the sweep.
        guard config.fallSpeed > 0 else { return 0 }
        let sim = Double(numRows) / (100 * config.fallSpeed) + 8.5
        return sim / max(0.0001, config.animationSpeed)
    }

    private func visibleRegion(aspect: Float) -> GridText.Visible {
        let whole = GridText.Visible.all(columns: numColumns, rows: numRows)
        guard !config.volumetric, !config.isPolar else { return whole }

        // The same two numbers the vertex shader multiplies by.
        let across = Double(aspect > 1 ? 1 : 1 / aspect)
        let down = Double(aspect > 1 ? aspect : 1)
        let heightToWidth = max(0.01, config.glyphHeightToWidth)

        func band(_ count: Int, scale: Double, squeeze: Double) -> (Int, Int) {
            // uv runs 0…1 across the quad and is visible within half a
            // viewport of its middle; the grid coordinate is uv over the
            // squeeze. Rounded inwards, so a half-covered row is not offered.
            let centre = Double(count) / (2 * squeeze)
            let half = Double(count) / (2 * scale * squeeze)
            let first = max(0, Int((centre - half).rounded(.up)))
            let last = min(count - 1, Int((centre + half).rounded(.down)))
            return first <= last ? (first, last) : (0, count - 1)
        }

        let (firstColumn, lastColumn) = band(numColumns, scale: across, squeeze: 1)
        let (firstRow, lastRow) = band(numRows, scale: down, squeeze: heightToWidth)
        return GridText.Visible(firstColumn: firstColumn, lastColumn: lastColumn,
                                firstRow: firstRow, lastRow: lastRow)
    }

    /// Not every frame: the grid only changes when the text does, which for a
    /// clock is once a second, and it is compared before being uploaded so a
    /// second that reads the same as the last costs nothing at all.
    private func updateWrittenText(time: Float, aspect: Float) {
        guard !textDirector.isIdle else { return }

        let now = Double(time)
        textDirector.introEndsAt = introEndsAt
        // The glyph-space counter is drawn by the director, which does not
        // look at clocks; the number is measured here for both.
        textDirector.frameRate = frameRate
        // The column introFragment gives an offset of -1, where every other
        // column gets -2 or worse: it starts first and falls alone for a
        // moment, and that is the drop the first message is written by.
        textDirector.introFirstColumn = config.skipIntro ? nil : numColumns / 2
        // Last frame's cursors, fed in every frame. A cursor occupies a cell
        // for about one frame, so this cannot be throttled with the rest.
        textDirector.observe(cursors: cursorFlags, columns: numColumns, time: now)

        // Ten times a second is finer than anything here moves — a fade takes
        // the best part of a second — and it keeps the rasteriser off the
        // frame-rate treadmill. While a phrase is actually being written the
        // throttle comes off: each letter should appear as the drop reaches
        // it, not up to a tenth of a second afterwards.
        if !textDirector.isWritingNow {
            guard writtenAt < 0 || now - writtenAt >= 0.1 || now < writtenAt else { return }
        }
        writtenAt = now

        // Cheap first: if the rain is saying the same thing it was, there is
        // nothing to rasterise. A clock changes once a second, so this skips
        // nine tenths of the work even at the rate above.
        let signature = textDirector.signature(time: now)
        if signature == writtenSignature, writtenTextTexture != nil { return }
        writtenSignature = signature

        let grid = textDirector.grid(columns: numColumns, rows: numRows,
                                     visible: visibleRegion(aspect: aspect),
                                     time: now, screenAspect: aspect,
                                     indexOfClockCharacter: { self.clockIndex[$0] }) {
            character in messageIndex[character]
        }
        guard grid.cells != writtenGrid?.cells else { return }
        writtenGrid = grid

        if writtenTextTexture == nil
            || writtenTextTexture?.width != numColumns
            || writtenTextTexture?.height != numRows {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: numColumns, height: numRows,
                mipmapped: false)
            d.usage = [.shaderRead]
            d.storageMode = .shared
            writtenTextTexture = device.makeTexture(descriptor: d)
        }
        guard let texture = writtenTextTexture else { return }

        var bytes = [UInt8](repeating: 0, count: numColumns * numRows * 4)
        for index in grid.cells.indices {
            let cell = grid.cells[index]
            bytes[index * 4] = UInt8(max(0, min(255, (cell.emphasis * 255).rounded())))
            // Offset by one so that zero can mean "no letter here": a texture
            // has no way to hold -1.
            bytes[index * 4 + 1] = cell.letter >= 0 && cell.letter < 255
                ? UInt8(cell.letter + 1) : 0
            bytes[index * 4 + 2] = cell.isCursor ? 255 : 0
            // Which of the two put this cell here. The clock and the phrases
            // have their own typeface, legibility and colour, so the shader has
            // to be told per cell which set to use.
            bytes[index * 4 + 3] = cell.fromClock ? 255 : 0
        }
        bytes.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, numColumns, numRows),
                            mipmapLevel: 0, withBytes: raw.baseAddress!,
                            bytesPerRow: numColumns * 4)
        }
    }

    // MARK: - Click ripples

    /// Where and when the last few rings and waves started, oldest first. Kept
    /// apart, as each is set off on its own terms.
    private var ringClicks: [(position: SIMD2<Float>, time: Float)] = []
    private var waveClicks: [(position: SIMD2<Float>, time: Float)] = []
    /// The most recent frame's time, so a click can be stamped with it. The
    /// shader works in simulation time, which is the clock multiplied by
    /// `animationSpeed`, so the stamp has to be taken the same way.
    private var currentSimTime: Float = 0

    /// Records a click, as a ring, a wave, or both, as each is set to answer.
    ///
    /// `position` is in screen space with y measured from the bottom, matching
    /// the `screenPos` the shaders use. Nothing happens for a kind that is not
    /// set off by a click, so the caller does not have to know the settings.
    func addClickRipple(at position: SIMD2<Float>) {
        // Not at the pointer means somewhere new each time. Always the middle
        // would make every click identical, which stops being interesting on
        // the second one. Kept off the very edge so the ring is worth seeing.
        if config.ripplesOn, config.ringOnClick {
            fire(&ringClicks, at: config.ringAtPointer ? position : RainRenderer.somewhere())
        }
        if config.wavesOn, config.waveOnClick {
            fire(&waveClicks, at: config.waveAtPointer ? position : RainRenderer.somewhere())
        }
    }

    private func fire(_ list: inout [(position: SIMD2<Float>, time: Float)],
                      at centre: SIMD2<Float>) {
        list.append((centre, currentSimTime))
        // Five slots, matching the shader. The oldest ring is the faintest, so
        // dropping it is the least noticeable thing to do.
        if list.count > 5 { list.removeFirst(list.count - 5) }
    }

    /// Off the very edge, so a ring has room to be seen before it leaves.
    private static func somewhere() -> SIMD2<Float> {
        SIMD2(.random(in: 0.15...0.85), .random(in: 0.15...0.85))
    }

    /// When the next ring and wave set themselves off. Negative means "not
    /// scheduled".
    private var nextAutoRingAt: Float = -1
    private var nextAutoWaveAt: Float = -1

    /// Rings and waves nobody asked for.
    ///
    /// A click never reaches the installed screensaver — one dismisses it — so
    /// without this the whole feature is for the app and the full screen view
    /// only. Set an interval and the rain answers itself.
    private func advanceAutoRipples(simTime: Float) {
        advance(&nextAutoRingAt, every: config.ripplesOn ? Float(config.ringEvery) : 0,
                into: &ringClicks, simTime: simTime)
        advance(&nextAutoWaveAt, every: config.wavesOn ? Float(config.waveEvery) : 0,
                into: &waveClicks, simTime: simTime)
    }

    /// One timer. The gap is jittered by a fifth either way so they do not
    /// arrive like a metronome; the average is what was asked for.
    private func advance(_ next: inout Float, every: Float,
                         into list: inout [(position: SIMD2<Float>, time: Float)],
                         simTime: Float) {
        guard every > 0 else { next = -1; return }
        // Not on the very first frame: a ripple in the opening moment lands on
        // rain that has barely started falling. And a jump backwards in time —
        // a fresh renderer, or a preview restarting — reschedules rather than
        // firing everything it thinks it missed.
        if next < 0 || simTime < next - every * 1.2 {
            next = simTime + every * .random(in: 0.8...1.2)
            return
        }
        guard simTime >= next else { return }
        fire(&list, at: RainRenderer.somewhere())
        next = simTime + every * .random(in: 0.8...1.2)
    }

    private func clickRippleUniforms() -> ClickRipplesUniforms {
        var u = ClickRipplesUniforms()
        guard config.ringsPlay else { return u }

        // Its own shape, or whatever shape the version's own ripples are, so
        // a ring looks like it belongs. With no shape to borrow, a circle is
        // the one a click suggests.
        u.type = (config.ringShape ?? config.rippleTypeName) == "box" ? 0 : 1
        // Six half-screens a second at speed 1: the pace of a version's own
        // ripple (its scale of 30 at its speed of 0.2), now the ring's own.
        u.scale = 6
        u.speed = Float(config.ringSpeed)
        u.thickness = Float(config.ringWidth)
        u.glyphHeightToWidth = Float(config.glyphHeightToWidth)

        // Long enough for the ring to reach the far corner and fade, however
        // slowly it is travelling. A fixed lifetime would cut a slow ripple
        // off in the middle of the screen.
        let rate = max(0.01, Double(u.scale) * Double(u.speed))
        u.lifetime = Float(min(60, max(1, 1.5 * 2.9 / rate)))

        var slots = [SIMD3<Float>](repeating: SIMD3(0, 0, -1e9), count: 5)
        for (i, click) in ringClicks.suffix(5).enumerated() {
            slots[i] = SIMD3(click.position.x, click.position.y, click.time)
        }
        u.clicks = (slots[0], slots[1], slots[2], slots[3], slots[4])
        return u
    }

    // MARK: - Preparing the picture

    /// Must match `struct PictureBlurUniforms` in Rain.metal.
    ///
    /// Not to be confused with `BlurUniformsSwift` above, which belongs to the
    /// bloom pyramid — a different blur, on a different thing, every frame.
    private struct PictureBlurUniforms {
        var step = SIMD2<Float>(0, 0)
        var sigma: Float = 0
        var radius: Int32 = 0
    }

    /// Blurs the picture once and keeps the result.
    ///
    /// Nothing here runs per frame. The picture is still, so the only things
    /// that can invalidate the blurred copy are the blur setting — which
    /// rebuilds the whole renderer anyway — and the shape of the window, since
    /// the blur is specified against what is actually on screen. A resize is
    /// rare enough to pay for outright.
    ///
    /// Two steps, both in linear light:
    ///
    /// 1. **Halve, repeatedly**, until the blur is a handful of texels wide.
    ///    A wide blur has no fine detail left in it, so working small costs
    ///    nothing in quality and turns a several-hundred-tap kernel into a
    ///    couple of dozen. It also removes the detail that sparse taps used to
    ///    alias against, which is what made the old blur look chopped up.
    /// 2. **Two 1-D Gaussian passes**, horizontal then vertical.
    private func preparePicture(commandBuffer: MTLCommandBuffer, aspect: Float) {
        guard let picture = pictureTexture else { return }
        let blur = Float(config.backgroundBlur)

        guard blur > 0.001 else {
            preparedPicture = nil
            preparedForAspect = aspect
            return
        }
        // Already built for this shape.
        if preparedPicture != nil, abs(preparedForAspect - aspect) < 0.001 { return }
        preparedForAspect = aspect

        let scale = pictureCoverScale(pictureWidth: picture.width,
                                      pictureHeight: picture.height,
                                      screenAspect: aspect)

        // The blur is a fraction of the screen's height. Converting that into
        // texels needs the part of the picture actually visible, which is what
        // the crop describes — so the same setting looks the same whether the
        // picture is cropped hard or not at all.
        let visibleHeight = Float(picture.height) * scale.y
        var sigma = blur * 0.035 * visibleHeight

        // Step down until the kernel is small. Each halving doubles the blur's
        // width in texels, so this converges quickly.
        var width = picture.width
        var height = picture.height
        var source = picture
        while sigma > 6, width > 8, height > 8 {
            width = max(1, width / 2)
            height = max(1, height / 2)
            sigma /= 2
            guard let smaller = makePictureTexture(width: width, height: height) else { return }
            renderPicturePass(pictureHalvePipeline, into: smaller, from: source,
                              uniforms: nil, commandBuffer: commandBuffer)
            source = smaller
        }

        guard let horizontal = makePictureTexture(width: width, height: height),
              let vertical = makePictureTexture(width: width, height: height) else { return }

        // Three sigmas each side covers 99.7% of the curve; beyond that the
        // weights are too small to change an 8-bit result.
        let radius = Int32(min(48, max(1, (sigma * 3).rounded(.up))))

        var horizontalUniforms = PictureBlurUniforms(
            step: SIMD2(1 / Float(width), 0), sigma: sigma, radius: radius)
        renderPicturePass(pictureBlurPipeline, into: horizontal, from: source,
                          uniforms: &horizontalUniforms, commandBuffer: commandBuffer)

        var verticalUniforms = PictureBlurUniforms(
            step: SIMD2(0, 1 / Float(height)), sigma: sigma, radius: radius)
        renderPicturePass(pictureBlurPipeline, into: vertical, from: horizontal,
                          uniforms: &verticalUniforms, commandBuffer: commandBuffer)

        preparedPicture = vertical
    }

    private func makePictureTexture(width: Int, height: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pictureFormat,
            width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = [.shaderRead, .renderTarget]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    private func renderPicturePass(_ pipeline: MTLRenderPipelineState,
                                   into target: MTLTexture,
                                   from source: MTLTexture,
                                   uniforms: UnsafeRawPointer?,
                                   commandBuffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        if let uniforms {
            encoder.setFragmentBytes(uniforms, length: MemoryLayout<PictureBlurUniforms>.stride,
                                     index: 0)
        }
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// How wide a sheet's blur is at the top of the slider, in cells.
    ///
    /// In cells rather than in pixels so the slider means the same thing on a
    /// sheet of tiny distant glyphs as on a sheet of big near ones. Half a cell
    /// of radius spreads a glyph across about a cell either side, which is
    /// thoroughly out of focus and still leaves the sheet reading as rain.
    private static let sheetBlurCells = 0.5

    /// Draws one out-of-focus sheet, blurs the whole thing, and adds it in.
    ///
    /// The blur is done here, to the finished picture of the sheet, rather than
    /// inside each glyph — which is where it used to be and where it could not
    /// work, because one glyph's light could never reach another glyph's cell.
    /// See `sheetBlurFragment`.
    private func encodeBlurredSheet(_ layer: RainLayer,
                                    into output: MTLTexture,
                                    commandBuffer: MTLCommandBuffer,
                                    draw: (RainLayer, MTLRenderCommandEncoder) -> Void) {
        // A cell is the whole width divided by the columns on it — the sheet
        // spans the viewport horizontally whatever its scale. Halved once for
        // the half-size target, which is what `sheetTargets` are.
        let cellPixels = Double(sheetTargets.first?.width ?? 1) / Double(max(1, layer.columns))
        encodeBlurredPass(radius: Double(layer.blur) * RainRenderer.sheetBlurCells * cellPixels,
                          covers: layer.opacity > 0,
                          into: output, commandBuffer: commandBuffer) { encoder in
            draw(layer, encoder)
        }
    }

    /// Draws something into a target of its own, blurs it, and adds it to the
    /// rain.
    ///
    /// The one piece of machinery behind both blurs. A faux-3D sheet uses it
    /// because the whole sheet is out of focus by the same amount; a slice of
    /// volumetric depth uses it because every column in the slice is out of
    /// focus by nearly the same amount. Neither could be done inside the glyph:
    /// see `sheetBlurFragment`.
    ///
    /// Two scratch textures serve any number of calls, because the passes are
    /// encoded one after another and each is finished with before the next
    /// begins.
    ///
    /// Note the half size costs a little sharpness of its own, whatever the
    /// radius. It does not matter to a faux-3D sheet, which is being blurred on
    /// purpose, and it barely shows on the nearest band; it does mean the very
    /// first band starts from *slightly soft* rather than from sharp. The
    /// cross-fade covers the join — a column at the threshold is half in the
    /// full-size pass — and if it ever shows, the answer is to draw a band at
    /// full size when its radius is small.
    private func encodeBlurredPass(radius blurRadius: Double,
                                   covers: Bool = false,
                                   into output: MTLTexture,
                                   commandBuffer: MTLCommandBuffer,
                                   draw: (MTLRenderCommandEncoder) -> Void) {
        guard sheetTargets.count == 2 else { return }
        let source = sheetTargets[0], scratch = sheetTargets[1]
        // Its tint goes the same way beside it: drawn with it, blurred as it
        // is, and added in with it.
        let tint: (source: MTLTexture, scratch: MTLTexture, into: MTLTexture,
                   pipeline: MTLRenderPipelineState)? =
            sheetTintTargets.count == 2 && tintOn && rainTint != nil
                && rainTintPipeline != nil && rainTintCoverPipeline != nil
            ? (sheetTintTargets[0], sheetTintTargets[1], rainTint!,
               covers ? rainTintCoverPipeline! : rainTintPipeline!) : nil
        // A sheet whose glyphs cover is laid over the rain by its own blurred
        // cover; one that does not is added to it.
        let composite = covers ? sheetCompositeCoverPipeline : sheetCompositePipeline

        // Sharp, at half size.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = source
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let tint {
            pass.colorAttachments[1].texture = tint.source
            pass.colorAttachments[1].loadAction = .clear
            pass.colorAttachments[1].storeAction = .store
            pass.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(tint?.pipeline
                                           ?? (covers ? rainCoverPipeline : rainPipeline))
            draw(encoder)
            encoder.endEncoding()
        }

        let radius = Float(blurRadius)
        let texel = SIMD2<Float>(1 / Float(max(1, source.width)),
                                 1 / Float(max(1, source.height)))

        // Across, then down. Two lines of taps instead of a disc of them.
        var across = SheetBlurUniformsSwift(direction: SIMD2(1, 0), texelSize: texel,
                                            radius: radius)
        screenPass(sheetBlurPipeline, target: scratch, textures: [source], load: .dontCare,
                   uniforms: &across, uniformsLength: MemoryLayout<SheetBlurUniformsSwift>.stride,
                   commandBuffer: commandBuffer)

        var down = SheetBlurUniformsSwift(direction: SIMD2(0, 1), texelSize: texel,
                                          radius: radius)
        screenPass(sheetBlurPipeline, target: source, textures: [scratch], load: .dontCare,
                   uniforms: &down, uniformsLength: MemoryLayout<SheetBlurUniformsSwift>.stride,
                   commandBuffer: commandBuffer)

        // And in it goes, scaled back up by the sampler on the way.
        screenPass(composite, target: output, textures: [source], load: .load,
                   uniforms: nil, uniformsLength: 0, commandBuffer: commandBuffer)

        if let tint {
            screenPass(sheetBlurPipeline, target: tint.scratch, textures: [tint.source],
                       load: .dontCare, uniforms: &across,
                       uniformsLength: MemoryLayout<SheetBlurUniformsSwift>.stride,
                       commandBuffer: commandBuffer)
            screenPass(sheetBlurPipeline, target: tint.source, textures: [tint.scratch],
                       load: .dontCare, uniforms: &down,
                       uniformsLength: MemoryLayout<SheetBlurUniformsSwift>.stride,
                       commandBuffer: commandBuffer)
            screenPass(composite, target: tint.into, textures: [tint.source],
                       load: .load, uniforms: nil, uniformsLength: 0,
                       commandBuffer: commandBuffer)
        }
    }

    /// One full-screen triangle, one pipeline, one target.
    private func screenPass(_ pipeline: MTLRenderPipelineState,
                            target: MTLTexture,
                            textures: [MTLTexture],
                            load: MTLLoadAction,
                            uniforms: UnsafeRawPointer?,
                            uniformsLength: Int,
                            commandBuffer: MTLCommandBuffer) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = load
        descriptor.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
        else { return }
        encoder.setRenderPipelineState(pipeline)
        if let uniforms { encoder.setFragmentBytes(uniforms, length: uniformsLength, index: 0) }
        for (i, t) in textures.enumerated() { encoder.setFragmentTexture(t, index: i) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// High-pass, blur, and sum the pyramid into a single bloom texture.
    private func encodeBloom(source: MTLTexture, commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        guard bloomEnabled,
              let output = bloomOutput,
              highPassPyramid.count == Self.pyramidHeight,
              hBlurPyramid.count == Self.pyramidHeight,
              vBlurPyramid.count == Self.pyramidHeight else { return nil }

        func screenPass(_ pipeline: MTLRenderPipelineState,
                        target: MTLTexture,
                        textures: [MTLTexture],
                        uniforms: UnsafeRawPointer,
                        uniformsLength: Int) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(uniforms, length: uniformsLength, index: 0)
            for (i, t) in textures.enumerated() { encoder.setFragmentTexture(t, index: i) }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        for i in 0..<Self.pyramidHeight {
            let high = highPassPyramid[i]
            let hBlur = hBlurPyramid[i]
            let vBlur = vBlurPyramid[i]

            var highUniforms = HighPassUniformsSwift(threshold: Float(config.highPassThreshold))
            screenPass(highPassPipeline, target: high,
                       textures: [i == 0 ? source : highPassPyramid[i - 1]],
                       uniforms: &highUniforms,
                       uniformsLength: MemoryLayout<HighPassUniformsSwift>.stride)

            // NOTE: width and height are deliberately swapped, reproducing
            // bloomPass.js. See the comment in bloomBlurFragment.
            let swappedWidth = Float(high.height)
            let swappedHeight = Float(high.width)

            var hUniforms = BlurUniformsSwift(direction: SIMD2(1, 0),
                                              width: swappedWidth, height: swappedHeight)
            screenPass(blurPipeline, target: hBlur, textures: [high],
                       uniforms: &hUniforms,
                       uniformsLength: MemoryLayout<BlurUniformsSwift>.stride)

            var vUniforms = BlurUniformsSwift(direction: SIMD2(0, 1),
                                              width: swappedWidth, height: swappedHeight)
            screenPass(blurPipeline, target: vBlur, textures: [hBlur],
                       uniforms: &vUniforms,
                       uniformsLength: MemoryLayout<BlurUniformsSwift>.stride)
        }

        var combineUniforms = CombineUniformsSwift(bloomStrength: Float(config.bloomStrength))
        screenPass(combinePipeline, target: output, textures: vBlurPyramid,
                   uniforms: &combineUniforms,
                   uniformsLength: MemoryLayout<CombineUniformsSwift>.stride)

        // The tint's glow: kept as the light's high pass keeps the light, at
        // each level against the light that level was made from, then blurred
        // and summed the same way.
        if let tint = rainTint, let tintHighPass = tintHighPassPipeline,
           let tintOutput = bloomTintOutput,
           tintHighPassPyramid.count == Self.pyramidHeight,
           tintHBlurPyramid.count == Self.pyramidHeight,
           tintVBlurPyramid.count == Self.pyramidHeight {
            for i in 0..<Self.pyramidHeight {
                let high = tintHighPassPyramid[i]
                var highUniforms = HighPassUniformsSwift(threshold: Float(config.highPassThreshold))
                screenPass(tintHighPass, target: high,
                           textures: [i == 0 ? tint : tintHighPassPyramid[i - 1],
                                      i == 0 ? source : highPassPyramid[i - 1]],
                           uniforms: &highUniforms,
                           uniformsLength: MemoryLayout<HighPassUniformsSwift>.stride)
                let swappedWidth = Float(high.height)
                let swappedHeight = Float(high.width)
                var hUniforms = BlurUniformsSwift(direction: SIMD2(1, 0),
                                                  width: swappedWidth, height: swappedHeight)
                screenPass(blurPipeline, target: tintHBlurPyramid[i], textures: [high],
                           uniforms: &hUniforms,
                           uniformsLength: MemoryLayout<BlurUniformsSwift>.stride)
                var vUniforms = BlurUniformsSwift(direction: SIMD2(0, 1),
                                                  width: swappedWidth, height: swappedHeight)
                screenPass(blurPipeline, target: tintVBlurPyramid[i],
                           textures: [tintHBlurPyramid[i]],
                           uniforms: &vUniforms,
                           uniformsLength: MemoryLayout<BlurUniformsSwift>.stride)
            }
            screenPass(combinePipeline, target: tintOutput, textures: tintVBlurPyramid,
                       uniforms: &combineUniforms,
                       uniformsLength: MemoryLayout<CombineUniformsSwift>.stride)
        }

        return output
    }

    /// The shared uniforms, adjusted to describe one sheet of rain.
    ///
    /// Everything a layer changes is a multiplier on something the main sheet
    /// already has, so this is where a distant layer becomes small, dim, slow
    /// and sparse all at once.
    private func layerUniforms(_ layer: RainLayer) -> RainUniforms {
        var u = uniformsForFrame
        u.numColumns = Float(layer.columns)
        u.numRows = Float(layer.rows)
        u.fallSpeed = Float(config.fallSpeed) * layer.fallSpeedScale
        u.cycleSpeed = Float(config.cycleSpeed) * layer.cycleSpeedScale
        u.raindropLength = Float(config.raindropLength) * layer.dropLengthScale
        u.layerBrightness = layer.brightness
        u.glyphOpacity = layer.opacity
        if !layer.isMain {
            // Faux 3D is flat sheets; the volumetric machinery belongs to the
            // main one, and asking for layers switches it off anyway.
            u.volumetric = 0
            u.quadSize = SIMD2(1, 1)
        }
        diveAdjust(&u, for: layer)
        return u
    }

    /// The uniforms as set up for this frame, before any layer adjusts them.
    private var uniformsForFrame = RainUniforms()

    /// Renders one frame into `target`.
    @discardableResult
    private func encode(into finalTarget: MTLTexture,
                        commandBuffer firstBuffer: MTLCommandBuffer,
                        time: Float) -> MTLCommandBuffer {
        // Cut into a buffer a part while the performance box times the frame
        // (`perfCut`); the last one, which the caller commits, is returned.
        var commandBuffer = firstBuffer
        // With film grain on, everything below draws into a buffer of its own
        // and the grain is laid over it on the way to the screen.
        let grainInto = grainTarget(like: finalTarget)
        let target = grainInto ?? finalTarget
        uniforms.time = time
        uniforms.tick = Float(tick)
        paletteUniforms.time = time
        currentSimTime = time * Float(config.animationSpeed)
        advanceAutoRipples(simTime: currentSimTime)
        diveClock = time
        stepDive(time: time, width: target.width, height: target.height)

        // Aspect handling, from the original's setSize.
        let aspect = Float(target.width) / Float(max(1, target.height))
        uniforms.screenSize = aspect > 1 ? SIMD2(1, aspect) : SIMD2(1 / aspect, 1)
        configureCamera(aspect: aspect)
        uniformsForFrame = uniforms

        let front = tick % 2
        let back = (tick + 1) % 2

        // --- the four state passes, once per sheet of rain ---
        updateWrittenText(time: time, aspect: aspect)
        var ripples = clickRippleUniforms()

        let diveSteps = config.diveWorks
        for layer in diveSteps ? steppedLayers : layers {
            uniforms = layerUniforms(layer)
            var held = diveCells(for: layer)
            let heldLength = MemoryLayout<DiveCellUniformsSwift>.stride
            runComputePass(introPipeline, target: layer.intro[front],
                           inputs: [layer.intro[back]], commandBuffer: commandBuffer)
            runComputePass(raindropPipeline, target: layer.raindrop[front],
                           inputs: [layer.raindrop[back], layer.intro[front]],
                           commandBuffer: commandBuffer,
                           extraUniforms: &held, extraLength: heldLength)
            // Only the main sheet is written into; the others get a blank
            // grid, so a word does not appear three times at three sizes.
            runComputePass(symbolPipeline, target: layer.symbol[front],
                           inputs: [layer.symbol[back], layer.raindrop[front], glyphIndexTexture,
                                    layer.isMain ? (writtenTextTexture ?? blackTexture)
                                                 : blackTexture],
                           commandBuffer: commandBuffer,
                           extraUniforms: &held, extraLength: heldLength)
            // Ripples run on the screen's clock, not a dive's slowed one.
            uniforms.time = uniformsForFrame.time
            uniforms.tick = uniformsForFrame.tick
            runComputePass(effectPipeline, target: layer.effect[front],
                           inputs: [layer.effect[back]], commandBuffer: commandBuffer,
                           extraUniforms: &ripples,
                           extraLength: MemoryLayout<ClickRipplesUniforms>.stride)

            // Copy the main sheet's cursors out for the text director.
            //
            // Riding along in this frame's command buffer and read on the
            // *next* one: asking the GPU for them now would mean waiting for
            // it to finish, every frame, which is exactly the stall worth
            // avoiding. A sixtieth of a second late is not visible, and it is
            // the simulation's own state rather than a prediction of it.
            if layer.isMain, diveSteps {
                readDiveCells(layer, front: front, commandBuffer: commandBuffer)
            }
            if layer.isMain, let readback = cursorReadback {
                if let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.copy(from: layer.raindrop[front], sourceSlice: 0, sourceLevel: 0,
                              sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                              sourceSize: MTLSize(width: layer.columns,
                                                  height: layer.rows, depth: 1),
                              to: readback, destinationSlice: 0, destinationLevel: 0,
                              destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
                    blit.endEncoding()
                }
                commandBuffer.addCompletedHandler { [weak self] _ in
                    self?.collectCursors()
                }
            }
        }

        // --- glyphs ---
        commandBuffer = perfCut(commandBuffer, "state")

        let scale = max(0.05, config.resolution)
        let rainWidth = max(1, Int(Double(target.width) * scale))
        let rainHeight = max(1, Int(Double(target.height) * scale))
        guard let output = ensureOutput(width: rainWidth, height: rainHeight) else {
            return commandBuffer
        }

        let rainPass = MTLRenderPassDescriptor()
        rainPass.colorAttachments[0].texture = output
        rainPass.colorAttachments[0].loadAction = .clear
        rainPass.colorAttachments[0].storeAction = .store
        rainPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        // The tint beside it, when there is one (see `Tint`).
        let tint = tintOn ? rainTint : nil
        if let tint {
            rainPass.colorAttachments[1].texture = tint
            rainPass.colorAttachments[1].loadAction = .clear
            rainPass.colorAttachments[1].storeAction = .store
            rainPass.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }

        // (Set below, once the dive's state is known.)
        var masked = false
        var outerFade = 1.0
        func draw(_ layer: RainLayer, into encoder: MTLRenderCommandEncoder,
                  slice: (lo: Double, hi: Double, fade: Double)? = nil,
                  readsWorld: Bool = true, over: DiveDrawUniformsSwift? = nil,
                  mask: Float = 0) {
            var u = layerUniforms(layer)
            if let slice {
                u.sliceLo = Float(slice.lo)
                u.sliceHi = Float(slice.hi)
                u.sliceFade = Float(slice.fade)
            }
            var quadGrid = SIMD2<UInt32>(UInt32(layer.isMain ? numQuadColumns : 1),
                                         UInt32(layer.isMain ? numQuadRows : 1))
            var cam = cameraUniforms
            encoder.setVertexBytes(&u, length: MemoryLayout<RainUniforms>.stride, index: 0)
            encoder.setVertexBytes(&quadGrid, length: MemoryLayout<SIMD2<UInt32>>.stride,
                                   index: 1)
            encoder.setVertexBytes(&cam, length: MemoryLayout<CameraUniforms>.stride, index: 2)
            encoder.setFragmentBytes(&u, length: MemoryLayout<RainUniforms>.stride, index: 0)
            if tintOn {
                // The sheet's own colour, then the table its cells name.
                var block = [layer.tint] + tintTable
                encoder.setFragmentBytes(&block,
                                         length: MemoryLayout<SIMD4<Float>>.stride * block.count,
                                         index: 1)
            }

            encoder.setVertexTexture(layer.raindrop[front], index: 0)
            encoder.setVertexTexture(layer.symbol[front], index: 1)
            encoder.setVertexTexture(layer.effect[front], index: 2)

            encoder.setFragmentTexture(layer.raindrop[front], index: 0)
            encoder.setFragmentTexture(layer.symbol[front], index: 1)
            encoder.setFragmentTexture(layer.effect[front], index: 2)
            encoder.setFragmentTexture(glyphMSDF, index: 3)
            encoder.setFragmentTexture(glintMSDF, index: 4)
            encoder.setFragmentTexture(baseTexture, index: 5)
            encoder.setFragmentTexture(glintTexture, index: 6)
            encoder.setFragmentTexture(messageMSDF, index: 7)
            encoder.setFragmentTexture(clockMSDF, index: 8)
            // The dive: how this sheet is seen, and the world behind the
            // chosen glyph (never while it is being drawn into).
            var dd = over ?? diveDraw(for: layer)
            dd.mask = masked ? mask : 0
            if isOuterSheet(layer), over == nil { dd.fadeOut = Float(1 - outerFade) }
            encoder.setFragmentTexture(masked ? diveMaskTexture : blackTexture, index: 12)
            encoder.setFragmentBytes(&dd, length: MemoryLayout<DiveDrawUniformsSwift>.stride,
                                     index: 2)
            encoder.setFragmentTexture(glyphIndexTexture, index: 9)
            encoder.setFragmentTexture(readsWorld ? (diveWorld ?? blackTexture) : blackTexture,
                                       index: 10)
            encoder.setFragmentTexture(readsWorld ? (diveWorldTint ?? blackTexture) : blackTexture,
                                       index: 11)

            let quads = layer.isMain ? numQuadRows * numQuadColumns : 1
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: quads * 6)
        }

        // The near columns, cut into bands of depth.
        //
        // Each band is drawn and blurred exactly as a faux-3D sheet is, because
        // within a band every column is out of focus by nearly the same amount.
        // The bands **overlap by half their width**, and a column's share of
        // each rises and falls linearly, so the shares of the two bands it
        // falls between always add to one and its light slides from the
        // narrower blur to the wider one as it comes on. Four bands therefore
        // read as a continuous ramp rather than as four steps.
        let bands: [(lo: Double, hi: Double)] = nearBlurActive
            ? (0..<RainRenderer.nearBlurSlices).map { i in
                let width = (1 - config.nearBlurFrom) / Double(RainRenderer.nearBlurSlices)
                let lo = config.nearBlurFrom + Double(i) * width
                return (lo, lo + width)
            }
            : []
        // Half a band's width, so a column is only ever shared between two.
        let bandWidth = (1 - config.nearBlurFrom) / Double(RainRenderer.nearBlurSlices)
        let fade = bands.isEmpty ? 0 : bandWidth / 2

        // Every band edge but the last has a neighbour ramping up as it ramps
        // down, so the two shares add to one and a column loses nothing on the
        // way across. The **last** edge is at the lens, where there is no band
        // beyond to take the light — so a column fades out over the final
        // stretch, arriving at roughly three quarters of its brightness.
        //
        // Left that way on purpose. Closing it costs three more lines and
        // Hugo could not tell the two apart; the rain already fades *in* from
        // the far distance (brightness runs with depth), so fading out at the
        // near end is of a piece with it rather than a defect. The light check
        // in the render tests is widened to suit, and says exactly which loss
        // it is prepared to accept.
        // Everything from the far distance up to where blurring starts. The
        // lower edge is put below zero rather than at it: depth wraps there,
        // and a ramp across the wrap would fade a column in as it arrives from
        // the far end for no reason.
        let sharpBand = (lo: -1.0, hi: config.nearBlurFrom, fade: fade)

        // Every sheet, furthest first. Sharp ones that follow each other share
        // an encoder; a blurred one is drawn, blurred and laid in on its own.
        //
        // The order matters now. It used not to — the blending was additive,
        // so the blurred sheets were pulled out and added back afterwards —
        // but a sheet whose glyphs cover (deep-matrix's opacity) hides only
        // what has been drawn before it, so the stack is drawn back to front.
        // The dive's world: B drawn first into a picture of its own, which
        // the main rain shows through the chosen glyph's strokes. Once
        // through, there is nothing else, and B is drawn straight in instead.
        let diving = config.diveWorks && diveFrame.active
        let through = diving && diveFrame.through
        // The world: B's sheets, furthest first, then B, then the front rain
        // glued to the chosen glyph, in front of it all.
        let world: [RainLayer] = innerSheets + (innerLayer.map { [$0] } ?? [])
        let frontOver = config.diveWorks && config.diveFront ? diveFrame.front : 0
        let worldW = rainWidth, worldH = rainHeight
        hideOuterSheets(diving: diving, through: through, time: time)
        worldScale = Float(diveWorldScale())
        outerFade = Self.smoothstep(outerShown)
        // The one-glyph mask, drawn first, inside the chosen glyph's cell.
        masked = diving && !through
            && encodeDiveMask(width: rainWidth, height: rainHeight, target: target,
                              commandBuffer: commandBuffer) { draw(mainLayer, into: $0) }
        if diving, !through, diveFrame.open > 0,
           let worldTexture = ensureDiveWorld(width: rainWidth, height: rainHeight) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = worldTexture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            if let worldTint = diveWorldTint {
                pass.colorAttachments[1].texture = worldTint
                pass.colorAttachments[1].loadAction = .clear
                pass.colorAttachments[1].storeAction = .store
                pass.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0,
                                                                    alpha: 0)
            }
            // Only inside the chosen glyph's cell, the one place it shows
            // until it is gone through (the web's pick box).
            var box: MTLScissorRect?
            if let b = diveFrame.pickBox {
                let k = Double(worldW) / Double(max(1, target.width))
                let x0 = max(0, min(worldW, Int(floor(b.x * k))))
                let y0 = max(0, min(worldH, Int(floor(b.y * k))))
                let x1 = max(x0, min(worldW, Int(ceil((b.x + b.z) * k))))
                let y1 = max(y0, min(worldH, Int(ceil((b.y + b.w) * k))))
                box = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            }
            // The world's own sheets at a share of the world's resolution
            // (diveWorldSheetResolution): drawn first into a picture of their
            // own, smaller still, then laid in under the world's rain.
            let wss = config.diveWorldSheetResolution.isFinite
                ? max(0.1, min(1, config.diveWorldSheetResolution)) : 1
            var sheetsPicture: MTLTexture?
            if wss < 1, diveWorldTint == nil, !innerSheets.isEmpty,
               box.map({ $0.width > 0 && $0.height > 0 }) ?? true {
                let k = Double(worldScale) * wss
                let w = max(1, Int((Double(worldW) * k).rounded()))
                let h = max(1, Int((Double(worldH) * k).rounded()))
                if scaledSheetTargets[100].map({ $0.light.width != w || $0.light.height != h })
                    ?? true, let t = makeRenderTarget(width: w, height: h,
                                                      format: Self.outputFormat) {
                    scaledSheetTargets[100] = (t, nil)
                }
                let small = MTLRenderPassDescriptor()
                small.colorAttachments[0].texture = scaledSheetTargets[100]?.light
                small.colorAttachments[0].loadAction = .clear
                small.colorAttachments[0].storeAction = .store
                small.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0,
                                                                     blue: 0, alpha: 0)
                if small.colorAttachments[0].texture != nil,
                   let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: small) {
                    if let box {
                        let x0 = min(w - 1, Int(floor(Double(box.x) * wss * Double(worldScale))))
                        let y0 = min(h - 1, Int(floor(Double(box.y) * wss * Double(worldScale))))
                        let x1 = min(w, Int(ceil(Double(box.x + box.width) * k)))
                        let y1 = min(h, Int(ceil(Double(box.y + box.height) * k)))
                        encoder.setScissorRect(MTLScissorRect(x: x0, y: y0,
                                                              width: max(1, x1 - x0),
                                                              height: max(1, y1 - y0)))
                    }
                    for layer in innerSheets {
                        encoder.setRenderPipelineState(layer.opacity > 0
                            ? rainCoverPipeline : rainPipeline)
                        draw(layer, into: encoder, readsWorld: false)
                    }
                    encoder.endEncoding()
                    sheetsPicture = scaledSheetTargets[100]?.light
                }
            }
            if box.map({ $0.width > 0 && $0.height > 0 }) ?? true,
               let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
                // At a resolution of its own, drawn small into the corner.
                let ws = Double(worldScale)
                if ws < 1 {
                    encoder.setViewport(MTLViewport(originX: 0, originY: 0,
                                                    width: Double(worldW) * ws,
                                                    height: Double(worldH) * ws,
                                                    znear: 0, zfar: 1))
                }
                if var box {
                    if ws < 1 {
                        let x1 = min(worldW, Int(ceil(Double(box.x + box.width) * ws)))
                        let y1 = min(worldH, Int(ceil(Double(box.y + box.height) * ws)))
                        box.x = Int(floor(Double(box.x) * ws))
                        box.y = Int(floor(Double(box.y) * ws))
                        box.width = max(1, x1 - box.x)
                        box.height = max(1, y1 - box.y)
                    }
                    encoder.setScissorRect(box)
                }
                let tinted = diveWorldTint != nil
                if let sheetsPicture {
                    encoder.setRenderPipelineState(innerSheets.contains { $0.opacity > 0 }
                        ? sheetCompositeCoverPipeline : sheetCompositePipeline)
                    encoder.setFragmentTexture(sheetsPicture, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                for layer in world {
                    if sheetsPicture != nil, layer.sheet != nil { continue }
                    let covers = layer.opacity > 0
                    encoder.setRenderPipelineState(tinted
                        ? (covers ? rainTintCoverPipeline! : rainTintPipeline!)
                        : (covers ? rainCoverPipeline : rainPipeline))
                    draw(layer, into: encoder, readsWorld: false, mask: 2)
                }
                if let over = diveOver(level: frontOver, wash: 0) {
                    encoder.setRenderPipelineState(tinted ? rainTintPipeline! : rainPipeline)
                    draw(mainLayer, into: encoder, readsWorld: false, over: over, mask: 2)
                }
                encoder.endEncoding()
            }
        }
        // Through the glyph, the world behind is the screen; the main rain
        // and its sheets are behind the camera.
        commandBuffer = perfCut(commandBuffer, "dive world")
        let drawn: [RainLayer] = through ? world : layers

        var sharp: MTLRenderCommandEncoder?
        var cleared = false
        func openSharp() -> MTLRenderCommandEncoder? {
            if let sharp { return sharp }
            for i in tint != nil ? [0, 1] : [0] {
                rainPass.colorAttachments[i].loadAction = cleared ? .load : .clear
            }
            cleared = true
            sharp = commandBuffer.makeRenderCommandEncoder(descriptor: rainPass)
            return sharp
        }
        for layer in drawn {
            // (The sheets behind, once they can no longer be seen: Stop in a dive.)
            if diving, !through, isOuterSheet(layer), outerShown <= 0 { continue }
            if layer.blur <= 0, sheetScale(layer) < 1 {
                // A sheet at a resolution of its own: drawn small, stretched up.
                if !cleared { _ = openSharp() }
                sharp?.endEncoding()
                sharp = nil
                encodeScaledSheet(layer, scale: sheetScale(layer), into: output, tint: tint,
                                  commandBuffer: commandBuffer) { draw($0, into: $1) }
            } else if layer.blur <= 0 {
                guard let encoder = openSharp() else { continue }
                // Mid-dive the main rain's open glyphs cover what is behind.
                let covers = layer.opacity > 0 || (diving && layer.isMain)
                encoder.setRenderPipelineState(tint != nil
                    ? (covers ? rainTintCoverPipeline! : rainTintPipeline!)
                    : (covers ? rainCoverPipeline : rainPipeline))
                // The sheets behind skip what the chosen glyph covers wholly.
                draw(layer, into: encoder,
                     slice: nearBlurActive && layer.isMain ? sharpBand : nil,
                     mask: isOuterSheet(layer) ? 1 : 0)
            } else {
                // Cleared first, if nothing has been, so it lands on black.
                if !cleared { _ = openSharp() }
                sharp?.endEncoding()
                sharp = nil
                encodeBlurredSheet(layer, into: output, commandBuffer: commandBuffer) {
                    draw($0, into: $1)
                }
            }
        }
        // Over it all: through the glyph, the front rain flown through and the
        // chosen glyph's glow lasting; after arriving, the front rain
        // lingering and the glow washed over the rain arrived at.
        if config.diveWorks {
            var overs: [DiveDrawUniformsSwift] = []
            if through, let o = diveOver(level: frontOver, wash: diveFrame.chosenGlow) {
                overs.append(o)
            }
            if let l = diveFrame.linger, let o = diveOver(level: l.front, wash: 0, linger: true) {
                overs.append(o)
            }
            if !through, let o = diveOver(level: 0, wash: diveFrame.wash) { overs.append(o) }
            for over in overs {
                guard let encoder = openSharp() else { break }
                encoder.setRenderPipelineState(tint != nil ? rainTintPipeline! : rainPipeline)
                draw(mainLayer, into: encoder, over: over)
            }
        }
        if !cleared { _ = openSharp() }
        sharp?.endEncoding()
        sharp = nil

        if !bands.isEmpty, !through, let main = layers.first(where: { $0.isMain }) {
            // Measured against the target the blur happens in, which is half
            // the rain's size on each side.
            let fullRadius = config.nearBlur * RainRenderer.nearBlurScreenShare
                * Double(sheetTargets.first?.height ?? 1)
            // The straight ramp bent, if asked. The setting is an exponent of
            // 3, so it runs from a cube root at -1, through the straight line
            // at 0, to a cube at +1 — a range wide enough to be worth having
            // and narrow enough that four bands still read as a ramp. Bend it
            // much harder and the first bands carry no blur at all, which puts
            // the whole change into the last one and undoes the cross-fade.
            let shape = pow(3.0, config.nearBlurCurve)
            for (i, band) in bands.enumerated() {
                // The radius at the band's own centre. The nearest band comes
                // close to the full amount without reaching it, which is
                // honest: no column ever sits at the lens exactly.
                let travelled = (Double(i) + 0.5) / Double(RainRenderer.nearBlurSlices)
                let radius = fullRadius * pow(travelled, shape)
                encodeBlurredPass(radius: radius, into: output,
                                  commandBuffer: commandBuffer) { encoder in
                    draw(main, into: encoder, slice: (band.lo, band.hi, fade))
                }
            }
        }

        commandBuffer = perfCut(commandBuffer, "rain")

        // Leave the shared uniforms describing the main sheet, since
        // everything after this point is about the finished image.
        uniforms = layerUniforms(mainLayer)

        // --- the picture, blurred once and kept ---
        preparePicture(commandBuffer: commandBuffer, aspect: aspect)

        // --- bloom ---
        let bloom = encodeBloom(source: output, commandBuffer: commandBuffer) ?? blackTexture
        // The glow's tint, or none: with no bloom there is no glow to colour.
        let bloomTint = bloom === blackTexture ? blackTexture : (bloomTintOutput ?? blackTexture)
        commandBuffer = perfCut(commandBuffer, "bloom")

        // --- colour ---
        //
        // Straight to the drawable, unless the tube is on — in which case the
        // colour pass draws the picture and the tube draws the screen it is
        // being shown on.
        let showing = config.crtFade(at: Double(time))
        let tube = crtActive(width: target.width, height: target.height, showing: showing)

        // Where the colouring pass lands. The wave, when one is running, reads
        // every pixel at an offset, so it cannot read the texture it writes:
        // the colouring goes into a buffer of its own and the wave resamples it
        // into whatever would have received it. Everything downstream — the
        // counter, the tube — is untouched by the detour.
        let simTime = time * Float(config.animationSpeed)
        let colourInto = tube ? (crtSource ?? target) : target
        let waveBuffer = waveIsLive(simTime: simTime)
            ? waveTarget(width: target.width, height: target.height) : nil

        let colorPass = MTLRenderPassDescriptor()
        colorPass.colorAttachments[0].texture = waveBuffer ?? colourInto
        colorPass.colorAttachments[0].loadAction = .clear
        colorPass.colorAttachments[0].storeAction = .store
        colorPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: colorPass) {
            var pu = paletteUniforms
            let paletteLength = MemoryLayout<PaletteUniforms>.stride

            switch endEffect {
            case .palette where pictureTexture != nil:
                // Same colouring as the palette pass, over a picture. The
                // picture arrives already blurred — see preparePicture.
                let source = preparedPicture ?? pictureTexture!
                encoder.setRenderPipelineState(tint != nil ? backgroundTintPipeline!
                                                           : backgroundPipeline)
                var bg = BackgroundUniformsSwift(
                    texelSize: SIMD2(1 / Float(max(1, source.width)),
                                     1 / Float(max(1, source.height))),
                    dim: Float(config.backgroundDim),
                    blur: Float(config.backgroundBlur),
                    // From the original's shape, not the blurred copy's: the
                    // copy is a scaled-down version of the same picture, and
                    // rounding its size to whole texels would drift the crop.
                    pictureScale: pictureCoverScale(pictureWidth: pictureTexture!.width,
                                                    pictureHeight: pictureTexture!.height,
                                                    screenAspect: aspect))
                encoder.setFragmentBytes(&pu, length: paletteLength, index: 0)
                encoder.setFragmentBytes(&bg, length: MemoryLayout<BackgroundUniformsSwift>.stride,
                                         index: 1)
                encoder.setFragmentTexture(output, index: 0)
                encoder.setFragmentTexture(bloom, index: 1)
                encoder.setFragmentTexture(paletteTexture, index: 2)
                encoder.setFragmentTexture(source, index: 3)
                if let tint {
                    var white = Self.tintCursorWhite
                    encoder.setFragmentBytes(&white, length: MemoryLayout<Float>.stride, index: 2)
                    encoder.setFragmentTexture(tint, index: 4)
                    encoder.setFragmentTexture(bloomTint, index: 5)
                }

            case .palette:
                encoder.setRenderPipelineState(tint != nil ? paletteTintPipeline! : palettePipeline)
                encoder.setFragmentBytes(&pu, length: paletteLength, index: 0)
                encoder.setFragmentTexture(output, index: 0)
                encoder.setFragmentTexture(bloom, index: 1)
                encoder.setFragmentTexture(paletteTexture, index: 2)
                if let tint {
                    var white = Self.tintCursorWhite
                    encoder.setFragmentBytes(&white, length: MemoryLayout<Float>.stride, index: 2)
                    encoder.setFragmentTexture(tint, index: 3)
                    encoder.setFragmentTexture(bloomTint, index: 4)
                }

            case .stripe:
                encoder.setRenderPipelineState(stripePipeline)
                encoder.setFragmentBytes(&pu, length: paletteLength, index: 0)
                encoder.setFragmentTexture(output, index: 0)
                encoder.setFragmentTexture(bloom, index: 1)
                encoder.setFragmentTexture(stripeTexture, index: 2)

            case .image:
                encoder.setRenderPipelineState(imagePipeline)
                var imageScale = pictureCoverScale(pictureWidth: effectPictureTexture.width,
                                                   pictureHeight: effectPictureTexture.height,
                                                   screenAspect: aspect)
                encoder.setFragmentBytes(&imageScale, length: MemoryLayout<SIMD2<Float>>.stride,
                                         index: 0)
                encoder.setFragmentTexture(output, index: 0)
                encoder.setFragmentTexture(bloom, index: 1)
                encoder.setFragmentTexture(effectPictureTexture, index: 2)

            case .mirror:
                encoder.setRenderPipelineState(mirrorPipeline)
                var mu = MirrorUniforms()
                mu.time = time
                mu.aspectRatio = aspect
                mu.sourceAspectRatio = Float(effectPictureTexture.width)
                    / Float(max(1, effectPictureTexture.height))
                encoder.setFragmentBytes(&mu, length: MemoryLayout<MirrorUniforms>.stride, index: 0)
                encoder.setFragmentTexture(output, index: 0)
                encoder.setFragmentTexture(bloom, index: 1)
                encoder.setFragmentTexture(effectPictureTexture, index: 2)

            case .none:
                // The original drops the colouring pass entirely and shows the
                // rain pass's debug view. Here that means a straight copy.
                encoder.setRenderPipelineState(blitPipeline)
                encoder.setFragmentTexture(output, index: 0)
            }

            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        // --- water ---
        if let waveBuffer {
            encodeWave(from: waveBuffer, into: colourInto, commandBuffer: commandBuffer,
                       simTime: simTime, aspect: aspect)
        }

        // --- the instrument ---
        //
        // Over the coloured frame and under the tube, so the counter lives in
        // the picture: scanlines, curvature and phosphor all reach it.
        encodeCounter(into: colourInto, commandBuffer: commandBuffer)

        commandBuffer = perfCut(commandBuffer, "colour")

        // --- the screen it is being shown on ---
        if tube {
            encodeCRT(into: target, commandBuffer: commandBuffer, time: time, showing: showing)
        }

        commandBuffer = perfCut(commandBuffer, "tube")

        // --- the film it was shot on ---
        if let grainInto {
            encodeGrain(from: grainInto, into: finalTarget, commandBuffer: commandBuffer)
        }

        lastFrameTime = time
        tick += 1
        return commandBuffer
    }

    // MARK: - The lean shader

    /// The rain's fragment functions, specialised with its fixed settings as
    /// function constants (leanShader, on by default as on the web), so the
    /// code they switch off is left out; the rest as they are.
    private static let leanFunctions: Set<String> = ["rainFragment", "rainTintFragment"]
    fileprivate static func fragment(_ name: String, in library: MTLLibrary,
                                     config: MatrixConfig) -> MTLFunction? {
        guard leanFunctions.contains(name) else { return library.makeFunction(name: name) }
        let values = MTLFunctionConstantValues()
        func set(_ on: Bool, _ index: Int) {
            var v = on
            values.setConstantValue(&v, type: .bool, index: index)
        }
        set(config.leanShader, 20)
        set(config.diveWorks, 21)
        set(config.madeOfRain && !config.volumetric, 22)
        set((config.layer0Rain && !config.volumetric) || config.diveWorks, 23)
        set(config.volumetric, 24)
        set(config.isPolar, 25)
        set(config.effect == "none", 26)
        return try? library.makeFunction(name: name, constantValues: values)
    }

    // MARK: - Each layer's resolution

    /// The share of the picture's resolution a faux 3D sheet behind is drawn
    /// at (deep-matrix's sheetResolutionMiddle / sheetResolutionBack, falling
    /// back to sheetResolution).
    private func sheetScale(_ layer: RainLayer) -> Double {
        guard layer.sheet == 1 || layer.sheet == 2 else { return 1 }
        let own = layer.sheet == 1 ? config.sheetResolutionMiddle : config.sheetResolutionBack
        let s = own ?? config.sheetResolution
        return s.isFinite ? max(0.1, min(1, s)) : 1
    }

    /// The world inside the dive's glyph, at diveWorldResolution while it is
    /// small on screen, eased to full as its glyph fills the screen.
    private var worldScale: Float = 1
    private func diveWorldScale() -> Double {
        let r = config.diveWorldResolution
        guard r.isFinite, r < 1 else { return 1 }
        let fill = Self.smoothstep(1 - diveFrame.sheetsShow)
        return max(0.1, r) + (1 - max(0.1, r)) * fill
    }

    private var scaledSheetTargets: [Int: (light: MTLTexture, tint: MTLTexture?)] = [:]

    /// Draws a sheet into a target of its own at `scale` of the picture's
    /// size, then lays it over the rain, stretched up by the sampler: its
    /// glyphs cover what is behind by their own cover, as when drawn sharp.
    private func encodeScaledSheet(_ layer: RainLayer, scale: Double, into output: MTLTexture,
                                   tint: MTLTexture?, commandBuffer: MTLCommandBuffer,
                                   draw: (RainLayer, MTLRenderCommandEncoder) -> Void) {
        let w = max(1, Int((Double(output.width) * scale).rounded()))
        let h = max(1, Int((Double(output.height) * scale).rounded()))
        let key = layer.sheet ?? 0
        if scaledSheetTargets[key].map({ $0.light.width != w || $0.light.height != h
                                         || ($0.tint != nil) != (tint != nil) }) ?? true {
            guard let light = makeRenderTarget(width: w, height: h, format: Self.outputFormat)
            else { return }
            scaledSheetTargets[key] = (light, tint != nil
                ? makeRenderTarget(width: w, height: h, format: Self.outputFormat) : nil)
        }
        guard let targets = scaledSheetTargets[key] else { return }
        let covers = layer.opacity > 0
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.light
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let tinted = tint != nil && targets.tint != nil
        if tinted {
            pass.colorAttachments[1].texture = targets.tint
            pass.colorAttachments[1].loadAction = .clear
            pass.colorAttachments[1].storeAction = .store
            pass.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.setRenderPipelineState(tinted
                ? (covers ? rainTintCoverPipeline! : rainTintPipeline!)
                : (covers ? rainCoverPipeline : rainPipeline))
            draw(layer, encoder)
            encoder.endEncoding()
        }
        let composite = covers ? sheetCompositeCoverPipeline : sheetCompositePipeline
        screenPass(composite, target: output, textures: [targets.light], load: .load,
                   uniforms: nil, uniformsLength: 0, commandBuffer: commandBuffer)
        if tinted, let tint, let small = targets.tint {
            screenPass(composite, target: tint, textures: [small], load: .load,
                       uniforms: nil, uniformsLength: 0, commandBuffer: commandBuffer)
        }
    }

    // MARK: - The dive's cost: the one-glyph mask, and Stop in a dive

    private static func smoothstep(_ x: Double) -> Double {
        let t = max(0, min(1, x))
        return t * t * (3 - 2 * t)
    }

    /// A faux 3D sheet behind the main rain (not the world's own).
    private func isOuterSheet(_ layer: RainLayer) -> Bool {
        !layer.isInner && (layer.sheet == 1 || layer.sheet == 2)
    }

    /// Fades the sheets behind out once less of the screen than Stop in a
    /// dive can still show them (the chosen glyph's strokes cover the rest),
    /// then they're not drawn at all; back in once more than half as much
    /// again shows, backing out. 0 draws them till through, as ever.
    private var lastHideTime: Float?
    private func hideOuterSheets(diving: Bool, through: Bool, time: Float) {
        let elapsed = Double(max(0, min(0.1, time - (lastHideTime ?? time))))
        lastHideTime = time
        let stop = max(0, config.diveSheetsStop) / 100
        guard diving else { outerShown = 1; outerTarget = 1; return }
        if through || stop <= 0 {
            outerShown = through ? 0 : 1
            outerTarget = outerShown
            return
        }
        let show = diveFrame.sheetsShow
        if show < stop { outerTarget = 0 } else if show > stop * 1.5 { outerTarget = 1 }
        let step = elapsed / 0.5
        outerShown = outerTarget > outerShown ? min(outerTarget, outerShown + step)
            : max(outerTarget, outerShown - step)
    }

    /// The one-glyph mask (deep-matrix's diveMaskAt with diveMaskGlyph): the
    /// main rain drawn once more, with its own geometry and bindings, inside
    /// the chosen glyph's cell only. The world behind it then skips what's
    /// outside its strokes, where it is never seen, and the sheets behind what
    /// they cover wholly. (A first try drew it as a screen pass, whose
    /// coordinates aren't quite the rain's: late in a dive whole strokes went
    /// unmasked-in, and the world was missing there.) False when there's none this frame.
    private func encodeDiveMask(width: Int, height: Int, target: MTLTexture,
                                commandBuffer: MTLCommandBuffer,
                                draw: (MTLRenderCommandEncoder) -> Void) -> Bool {
        guard let pipeline = diveMaskPipeline, diveFrame.open > 0 || config.madeOfRain,
              diveFrame.pick.x >= 0 else { return false }
        if diveMaskTexture?.width != width || diveMaskTexture?.height != height {
            diveMaskTexture = makeRenderTarget(width: width, height: height, format: .rg8Unorm)
        }
        guard let mask = diveMaskTexture else { return false }
        var box: MTLScissorRect?
        if let b = diveFrame.pickBox {
            let k = Double(width) / Double(max(1, target.width))
            let x0 = max(0, min(width, Int(floor(b.x * k))))
            let y0 = max(0, min(height, Int(floor(b.y * k))))
            let x1 = max(x0, min(width, Int(ceil((b.x + b.z) * k))))
            let y1 = max(y0, min(height, Int(ceil((b.y + b.w) * k))))
            box = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = mask
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return false
        }
        if let box {
            if box.width == 0 || box.height == 0 { encoder.endEncoding(); return true }
            encoder.setScissorRect(box)
        }
        // The main rain's own geometry and bindings, so the strokes are
        // found exactly where its draw finds them.
        encoder.setRenderPipelineState(pipeline)
        draw(encoder)
        encoder.endEncoding()
        return true
    }

    // MARK: - The performance box's timing (Perf.swift)

    /// The frame being timed, while the performance box is shown or a
    /// recording runs; nil otherwise, and then `perfCut` does nothing.
    private var perfFrame: PerfProbe.Frame?
    private var perfMark: CFTimeInterval = 0

    /// Ends a part of the frame: its encoding time on the processor, and its
    /// buffer committed with a note of how long the graphics card took over
    /// it. Returns the buffer to go on in.
    private func perfCut(_ buffer: MTLCommandBuffer, _ part: String) -> MTLCommandBuffer {
        guard let frame = perfFrame, let next = queue.makeCommandBuffer() else { return buffer }
        let now = CACurrentMediaTime()
        frame.cpu[part, default: 0] += (now - perfMark) * 1000
        perfMark = now
        PerfProbe.shared.timeGPU(buffer, part: part, of: frame)
        buffer.commit()
        return next
    }

    /// What was drawn this frame, for the box and the recording.
    private func perfNote(drawable: MTLTexture) -> PerfProbe.Note {
        var n = PerfProbe.Note()
        n.drawable = SIMD2(drawable.width, drawable.height)
        n.rain = SIMD2(outputWidth, outputHeight)
        n.sheets = layers.filter { !$0.isMain }.count
        let diving = config.diveWorks && diveFrame.active
        n.diving = diving
        n.through = diving && diveFrame.through
        n.zoom = diveFrame.za
        n.arrivals = dive.arrivals
        n.progress = dive.progress
        if diving, !n.through, diveFrame.open > 0 {
            if let b = diveFrame.pickBox {
                let k = Double(outputWidth) / Double(max(1, drawable.width))
                n.world = SIMD2(Int((b.z * k).rounded()), Int((b.w * k).rounded()))
            } else {
                n.world = n.rain
            }
        }
        return n
    }

    /// What doesn't change between frames, for the box: set when made.
    private func describeForPerf() {
        let probe = PerfProbe.shared
        probe.about = PerfProbe.About(
            columns: config.numColumns,
            glyphs: Int(uniforms.glyphSequenceLength),
            mode: config.volumetric ? "3D" : config.isPolar ? "polar"
                : abs(config.slant) > 1e-6 ? "slanted" : "flat",
            fps: config.fps,
            resolution: config.resolution,
            gpu: device.name,
            tint: PerfProbe.tailTint(config.palette))
    }

    // MARK: - Film grain

    /// The buffer the picture is drawn into while the grain is on, or nil.
    private func grainTarget(like target: MTLTexture) -> MTLTexture? {
        guard grainPipeline != nil else { return nil }
        if let existing = grainSource, existing.width == target.width,
           existing.height == target.height {
            return existing
        }
        grainSource = makeRenderTarget(width: target.width, height: target.height,
                                       format: Self.screenFormat)
        return grainSource
    }

    private func encodeGrain(from source: MTLTexture, into target: MTLTexture,
                             commandBuffer: MTLCommandBuffer) {
        guard let grainPipeline else { return }
        // A whole new grain each frame of the rain's clock: it runs at the
        // animation speed, as the web's does, and holds still at 0.
        grainFrame += max(0, config.animationSpeed)
        var u = SIMD3<Float>(Float(max(0, config.filmGrain)),
                             Float(max(0.5, config.filmGrainSize)),
                             Float((floor(grainFrame) * 7.31).truncatingRemainder(dividingBy: 1000)))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(grainPipeline)
        // Three floats, packed as the shader's struct has them.
        withUnsafeBytes(of: &u) { encoder.setFragmentBytes($0.baseAddress!, length: 12, index: 0) }
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    // MARK: - The screen itself

    // MARK: - The click wave

    /// Whether a click is still worth drawing a wave for.
    ///
    /// The wave has no lifetime of its own — its 1/t falloff sees to that, the
    /// way the original relies on — so the only question here is when it has
    /// faded far enough to stop paying for the pass. Half a minute after a
    /// click the wavefront is long gone and what is left is under a thousandth.
    /// How long a travelling wave takes to cross the screen and go.
    ///
    /// The front moves at half the speed setting per second, and the furthest
    /// any pixel can be from a click is under two units once the aspect is in
    /// it — so about four seconds at speed 1 to reach everywhere, and this
    /// leaves a little after that to fade out in.
    private var waveLifetime: Double {
        min(60, max(2, 5 / max(0.05, config.waveSpeed)))
    }

    private func waveIsLive(simTime: Float) -> Bool {
        guard config.wavesPlay else { return false }
        // The film's own never quite ends, so it is given a flat horizon; the
        // travelling one ends on its own and is asked when.
        let horizon = config.waveTravels ? Float(waveLifetime) : 30
        return waveClicks.contains { simTime - $0.time < horizon && simTime >= $0.time }
    }

    /// The buffer the colouring pass writes into while the wave is running.
    private func waveTarget(width: Int, height: Int) -> MTLTexture? {
        if let existing = waveSource, waveTargetWidth == width, waveTargetHeight == height {
            return existing
        }
        guard let made = makeRenderTarget(width: width, height: height,
                                          format: Self.screenFormat) else { return nil }
        waveSource = made
        waveTargetWidth = width
        waveTargetHeight = height
        return made
    }

    private func encodeWave(from source: MTLTexture, into target: MTLTexture,
                            commandBuffer: MTLCommandBuffer,
                            simTime: Float, aspect: Float) {
        var u = WaveUniformsSwift()
        u.time = simTime
        u.aspectRatio = aspect
        u.strength = Float(max(0, config.waveStrength))
        u.speed = Float(max(0.01, config.waveSpeed))
        u.travels = config.waveTravels ? 1 : 0
        u.width = Float(max(0.005, config.waveWidth))
        u.lifetime = Float(waveLifetime)

        // The clicks are stored with y measured from the bottom, matching the
        // `screenPos` the simulation passes work in; a screen pass has v = 0 at
        // the top, so they are turned over here rather than in the shader.
        var slots = [SIMD3<Float>](repeating: SIMD3(0, 0, -1e9), count: 5)
        for (i, click) in waveClicks.suffix(5).enumerated() {
            slots[i] = SIMD3(click.position.x, 1 - click.position.y, click.time)
        }
        u.clicks = (slots[0], slots[1], slots[2], slots[3], slots[4])

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }
        encoder.setRenderPipelineState(wavePipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<WaveUniformsSwift>.stride, index: 0)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Whether the tube is on and has somewhere to draw, building its buffers
    /// the first time and after a resize.
    private func crtActive(width: Int, height: Int, showing: Double) -> Bool {
        guard config.crt, crtPipeline != nil, crtGlowPipeline != nil else { return false }
        // While the effect is faded out there is nothing for the pass to do but
        // copy, and a copy through it is not quite an identity — the edge of
        // the picture still lands inside the softening at the rim of the tube.
        // Skipping it is both cheaper and more exactly nothing.
        guard showing > 0.002 else { return false }
        if crtSource != nil, crtGlow.count == 2,
           crtTargetWidth == width, crtTargetHeight == height {
            return true
        }
        guard let source = makeRenderTarget(width: width, height: height,
                                            format: Self.screenFormat),
              let a = makeRenderTarget(width: width, height: height, format: Self.pictureFormat),
              let b = makeRenderTarget(width: width, height: height, format: Self.pictureFormat)
        else {
            RainRenderer.fail("could not make the CRT buffers; showing the plain image")
            return false
        }
        crtSource = source
        crtGlow = [a, b]
        crtGlowNeedsClearing = true
        crtTargetWidth = width
        crtTargetHeight = height
        return true
    }

    /// The afterglow, then the tube.
    private func encodeCRT(into target: MTLTexture,
                           commandBuffer: MTLCommandBuffer,
                           time: Float, showing: Double) {
        guard let crtPipeline, let crtGlowPipeline,
              let source = crtSource, crtGlow.count == 2 else { return }

        var u = crtUniforms(width: target.width, height: target.height,
                            time: time, showing: showing)
        let length = MemoryLayout<CRTUniformsSwift>.stride
        let front = tick % 2
        let back = (tick + 1) % 2

        // A freshly made texture holds whatever was in that memory. The glow
        // reads its own previous frame, so on the first one there is no
        // previous frame to read and it has to be told that in so many words.
        if crtGlowNeedsClearing {
            for texture in crtGlow {
                let descriptor = MTLRenderPassDescriptor()
                descriptor.colorAttachments[0].texture = texture
                descriptor.colorAttachments[0].loadAction = .clear
                descriptor.colorAttachments[0].storeAction = .store
                descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0,
                                                                          blue: 0, alpha: 1)
                commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)?.endEncoding()
            }
            crtGlowNeedsClearing = false
        }

        func pass(_ pipeline: MTLRenderPipelineState,
                  into destination: MTLTexture,
                  textures: [MTLTexture]) {
            let descriptor = MTLRenderPassDescriptor()
            descriptor.colorAttachments[0].texture = destination
            descriptor.colorAttachments[0].loadAction = .dontCare
            descriptor.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
            else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&u, length: length, index: 0)
            for (i, t) in textures.enumerated() { encoder.setFragmentTexture(t, index: i) }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        // The phosphor is on the face of the tube, so this happens before any
        // geometry: the curve is only how the face is shaped.
        pass(crtGlowPipeline, into: crtGlow[front], textures: [source, crtGlow[back]])
        pass(crtPipeline, into: target, textures: [source, crtGlow[front], noiseTile])
    }

    /// Turns the settings into the numbers the tube shader wants.
    ///
    /// The overall strength is folded in here rather than in the shader, so
    /// each value arrives final and there is one less thing to remember to
    /// multiply by.
    private func crtUniforms(width: Int, height: Int, time: Float,
                             showing: Double) -> CRTUniformsSwift {
        let c = config
        // The fade rides on the strength, which is what makes it one number to
        // scale rather than twenty to animate. The group switches ride on it
        // too, each silencing its own set while leaving every setting inside
        // exactly where it was.
        let strength = Float(max(0, min(1, c.crtStrength)) * max(0, min(1, showing)))
        let tube = c.crtTube ? strength : 0
        let raster = c.crtRaster ? strength : 0
        let phosphor = c.crtPhosphor ? strength : 0
        let faults = c.crtFaults ? strength : 0
        var u = CRTUniformsSwift()
        u.outputSize = SIMD2(Float(max(1, width)), Float(max(1, height)))

        // Lottes' own barrel amounts are 0.031 and 0.041 — a very slight bulge.
        // The range here reaches about eight times that, because a green
        // terminal wants a face you can see the shape of, and the setting is
        // asked to cover both.
        let curve = Float(c.crtCurvature) * tube
        u.warp = SIMD2(curve * 0.25, curve * 0.33)
        u.fill = c.crtFillScreen ? 1 : 0
        u.corner = Float(c.crtCorner) * tube
        u.vignette = Float(c.crtVignette) * tube
        u.bezel = Float(c.crtBezel)

        u.scanSpacing = Float(max(1, c.crtScanlineSpacing))
        u.scanStrength = Float(c.crtScanlineStrength) * raster
        u.beamBloom = Float(c.crtBeamBloom)
        // The raster grows with a dive, painted on the main rain.
        if c.crtRasterDive, c.diveWorks {
            let f = diveFrame
            u.rasterZoom = Float(max(1, min(1e6, f.rasterZoom)))
            u.rasterShift = SIMD2(Float(f.rasterShift.x), Float(f.rasterShift.y))
            u.rasterShare = f.rasterZoom > 1 ? Float(f.rasterShare) : 0
            let darkest = Float(c.crtScanlineDiveStrength) * raster
            u.paintedStrength = u.scanStrength
                + (darkest - u.scanStrength) * (1 - 1 / u.rasterZoom)
        }

        u.maskKind = Int32(max(0, MatrixConfig.crtMasks.firstIndex(of: c.crtMask) ?? 0))
        u.maskPitch = Float(max(2, c.crtMaskPitch))
        u.maskStrength = Float(c.crtMaskStrength) * raster
        // Eased towards 1 as the effect leaves, or the picture would still be
        // sitting at a preset's gain at the moment the pass is dropped and
        // jump when it goes.
        u.brightness = 1 + (Float(c.crtBrightness) - 1) * strength

        // A white tint means "follow the image", which is how the glow takes
        // the palette's own colours without being told what they are.
        u.glowTint = c.crtAfterglowTint.map { $0.simd } ?? SIMD3(1, 1, 1)
        u.decay = crtDecay(seconds: c.crtAfterglow * Double(phosphor), time: time)

        // Mains hum. A sine at fifty or sixty hertz sampled once a frame is
        // aliased down to a constant, so the wobble is drawn from the frame
        // number instead — three periods that do not divide each other, which
        // never quite repeats and is closer to what a tired power supply does.
        //
        // The first version of this reached six percent at full and could not
        // be seen at all. Brightness is not something the eye reads absolutely:
        // a few percent between one frame and the next is below noticing,
        // especially over rain that is already changing everywhere.
        let wobble = sin(Double(tick) * 2.399963) * 0.5
                   + sin(Double(tick) * 0.9) * 0.3
                   + sin(Double(tick) * 0.37) * 0.2
        u.flickerGain = 1 + Float(wobble * c.crtFlicker * Double(phosphor) * 0.30)

        u.roll = Float(c.crtRoll) * phosphor
        u.rollPosition = Float((Double(time) * c.crtRollSpeed).truncatingRemainder(dividingBy: 1))

        u.time = time
        u.noise = Float(c.crtNoise) * faults
        u.noiseSize = Float(c.crtNoiseSize)
        u.frameIndex = UInt32(truncatingIfNeeded: tick)
        u.jitter = Float(c.crtJitter) * faults
        u.jitterHeight = Float(max(1, c.crtJitterHeight))
        u.vertical = c.crtVertical ? 1 : 0
        // Glass in front of the raster, so it goes with the lines.
        u.lens = Float(max(0, c.crtLens)) * raster
        u.rgbShift = Float(c.crtRGBShift) * faults
        u.ambient = Float(c.crtAmbient) * faults
        return u
    }

    /// What fraction of the glow survives one frame.
    ///
    /// Set from seconds rather than from a per-frame figure, so the afterglow
    /// lasts as long as it says it does whatever the frame rate is. Three time
    /// constants leaves about five percent, which is where it stops being
    /// visible — so that is what the setting means by "gone".
    private func crtDecay(seconds: Double, time: Float) -> Float {
        guard seconds > 0.001 else { return 0 }
        let delta = lastFrameTime < 0 ? 1.0 / 60 : Double(max(0, time - lastFrameTime))
        // A stalled frame must not wipe the glow out; a paused screensaver
        // coming back should pick up roughly where it left off.
        let step = min(delta, 0.25)
        return Float(exp(-step / (seconds / 3)))
    }

    private func runComputePass(_ pipeline: MTLRenderPipelineState,
                                target: MTLTexture,
                                inputs: [MTLTexture],
                                commandBuffer: MTLCommandBuffer,
                                extraUniforms: UnsafeRawPointer? = nil,
                                extraLength: Int = 0) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        var u = uniforms
        encoder.setFragmentBytes(&u, length: MemoryLayout<RainUniforms>.stride, index: 0)
        if let extraUniforms {
            encoder.setFragmentBytes(extraUniforms, length: extraLength, index: 1)
        }
        for (i, texture) in inputs.enumerated() {
            encoder.setFragmentTexture(texture, index: i)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    // MARK: - Frames a second
    //
    // Measured on the live path only, which is the only path where the number
    // means anything: the headless one runs as fast as it is asked to and the
    // preview capture renders exactly one frame.
    //
    // Smoothed, because a raw reciprocal of one frame's interval is unreadable
    // — a single late frame throws it by ten. A tenth weight settles in about
    // half a second, which is roughly how long the readout holds a number for
    // anyway.
    private var lastFrameClock: CFTimeInterval = 0
    private var frameRate: Double = 0

    /// What the counter says, and when it last changed its mind.
    ///
    /// Held for half a second rather than read out every frame. Not for the
    /// rasteriser's sake any more — the counter is its own pass and costs the
    /// same whatever it says — but for the reader's: a number flickering
    /// between 59 and 60 sixty times a second cannot be read at all.
    private var shownRate = 0
    private var rateShownAt: CFTimeInterval = 0

    private func measureFrameRate() {
        let now = CACurrentMediaTime()
        defer { lastFrameClock = now }
        guard lastFrameClock > 0 else { return }
        let interval = now - lastFrameClock
        // A frame that took a second is the screensaver having been paused, not
        // the card struggling; letting it in would drag the average down for
        // seconds afterwards.
        guard interval > 0.0005, interval < 0.5 else { return }
        let measured = 1 / interval
        frameRate = frameRate > 0 ? frameRate * 0.9 + measured * 0.1 : measured
    }

    private func rateText() -> String {
        let now = CACurrentMediaTime()
        // `shownRate == 0` refreshes without waiting: the first frame is
        // measured against nothing and reads nought, and half a second of a
        // counter insisting the rain has stopped is half a second of it being
        // wrong on the only reading anyone would call a fault.
        if rateShownAt == 0 || shownRate == 0
            || now - rateShownAt >= 0.5 || now < rateShownAt {
            shownRate = max(0, min(999, Int(frameRate.rounded())))
            rateShownAt = now
        }
        return String(shownRate)
    }

    /// The counter, drawn over the coloured frame and under the tube.
    ///
    /// Its own quad in screen space, because the grid it used to live in has no
    /// fixed screen position once the rain has depth — see the comment on
    /// `counterVertex`.
    private func encodeCounter(into target: MTLTexture,
                               commandBuffer: MTLCommandBuffer) {
        // The corridor only. Everywhere else the counter is written into the
        // rain's own grid, in the rain's own glyphs — see `drawFrameRate`.
        // A grid cell has a fixed place on screen until the rain has depth,
        // and while it has one the in-universe version is the better picture.
        guard config.fpsCounter, config.volumetric else { return }
        let text = rateText()
        let indices = text.compactMap { clockIndex[$0] }
        guard indices.count == text.count, !indices.isEmpty else { return }

        var u = CounterUniformsSwift()
        u.atlasGrid = clockGrid
        u.atlasSize = SIMD2(Float(clockMSDF.width), Float(clockMSDF.height))
        // The same range the atlases were built with; see `msdfPxRange`.
        u.pxRange = 4
        u.count = Float(min(4, indices.count))
        for (position, index) in indices.prefix(4).enumerated() {
            u.digits[position] = Float(index)
        }

        // A digit is square on screen, so its width is its height corrected for
        // the shape of the target rather than a second setting nobody wants.
        let height = Float(max(0.001, config.fpsSize))
        let width = height * Float(target.height) / Float(max(1, target.width))
        u.cellSize = SIMD2(width, height)

        // The inset counts the counter's own glyphs, not the rain's cells: it
        // then means the same thing at any column count, which is the whole
        // point of the counter having a size of its own.
        let inset = Float(max(0, config.fpsInset))
        let block = width * u.count
        let corner = config.fpsCorner.lowercased()
        let left = corner.contains("left")
        let bottom = corner.contains("bottom")
        u.origin = SIMD2(left ? inset * width : 1 - inset * width - block,
                         bottom ? 1 - inset * height - height : inset * height)
        u.color = counterColor()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }
        encoder.setRenderPipelineState(counterPipeline)
        encoder.setVertexBytes(&u, length: MemoryLayout<CounterUniformsSwift>.stride, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<CounterUniformsSwift>.stride, index: 0)
        encoder.setFragmentTexture(clockMSDF, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    /// The clock's own colour rule, applied on the processor so the pass needs
    /// no palette texture: `cursor` is the cursor colour, usually white, and
    /// `palette` is the brightest colour the rain has.
    private func counterColor() -> SIMD3<Float> {
        if config.clockColorSource == "cursor" {
            let c = config.cursorColor
            return SIMD3(Float(c.r), Float(c.g), Float(c.b))
        }
        guard let brightest = config.palette.max(by: { $0.at < $1.at })?.color else {
            return SIMD3(1, 1, 1)
        }
        return SIMD3(Float(brightest.r), Float(brightest.g), Float(brightest.b))
    }

    /// Live path.
    func draw() {
        guard let layer else { return }
        let size = layer.drawableSize
        guard size.width >= 1, size.height >= 1 else { return }
        measureFrameRate()
        let timed = PerfProbe.shared.frameBegin()
        guard let drawable = layer.nextDrawable(),
              let firstBuffer = queue.makeCommandBuffer() else { return }
        perfFrame = timed
        perfMark = timed?.at ?? 0

        let commandBuffer = encode(into: drawable.texture,
                                   commandBuffer: firstBuffer,
                                   time: Float(rainClock()))

        if let timed {
            let now = CACurrentMediaTime()
            timed.cpu["grain", default: 0] += (now - perfMark) * 1000
            PerfProbe.shared.timeGPU(commandBuffer, part: "grain", of: timed)
            timed.note = perfNote(drawable: drawable.texture)
            perfFrame = nil
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
        if let timed { PerfProbe.shared.frameEnd(timed) }
    }

    /// Headless path. Runs `warmupFrames` state steps first, because the rain
    /// builds up over time and frame zero is nearly empty.
    /// The main sheet's raindrop state, straight out of the texture.
    ///
    /// Ground truth for where the rain's cursors are. Reading the rendered
    /// *image* cannot answer that — bloom and the palette pass sit between the
    /// state and the pixels, so what comes back is no longer the simulation's
    /// numbers. One entry per cell, row 0 at the top, matching the grid
    /// convention `gridCoords` uses.
    ///
    /// Stalls on the GPU, so this is for tests. The live path uses
    /// `cursorFlags`, which is the same data a frame late and free.
    ///
    /// Returns the slot last written, so call it after rendering a frame.
    func debugRaindropCursors() -> (columns: Int, rows: Int, isCursor: [Bool])? {
        // `tick` has already been advanced past the frame just drawn, so the
        // slot that frame wrote to is the one before the current front.
        let written = (tick + 1) % 2
        let texture = mainLayer.raindrop[written]

        // The state textures are `.private`, which cannot be read directly —
        // copy to a shared one first.
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.stateFormat, width: texture.width, height: texture.height,
            mipmapped: false)
        d.usage = [.shaderRead]
        d.storageMode = .shared
        guard let readable = device.makeTexture(descriptor: d),
              let commandBuffer = queue.makeCommandBuffer(),
              let blit = commandBuffer.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
                  to: readable, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let count = texture.width * texture.height
        var pixels = [UInt16](repeating: 0, count: count * 4)
        pixels.withUnsafeMutableBytes { raw in
            readable.getBytes(raw.baseAddress!,
                              bytesPerRow: texture.width * 4 * MemoryLayout<UInt16>.size,
                              from: MTLRegionMake2D(0, 0, texture.width, texture.height),
                              mipmapLevel: 0)
        }
        let flags = (0..<count).map { Self.isCursor(pixels, at: $0) }
        return (texture.width, texture.height, flags)
    }

    /// True while a phrase is on screen in any state. For tests and probes.
    var debugPhraseIsUp: Bool {
        (writtenGrid?.cells.contains { $0.emphasis > 0.01 }) ?? false
    }

    // MARK: - Cursor readback
    //
    // Where the rain's own drops are, handed to the text director so that a
    // written phrase is revealed by a real cursor rather than an invented one.
    //
    // This replaced a CPU port of `getRainBrightness`. The port was correct
    // line for line and still disagreed with the GPU about where the cursors
    // were, because `randomFloat` multiplies a sine by 43758.5453 and keeps the
    // fraction — which turns a last-bit difference between two compilers'
    // `sinf` into an unrelated number. Measured: matching cursor rows in one
    // column out of twelve. Reading the answer cannot drift; deriving it twice
    // always will.

    /// Grid-sized, shared, written by a blit each frame.
    private var cursorReadback: MTLTexture?
    private let cursorLock = NSLock()
    private var cursorFlagsStorage: [Bool] = []

    /// The most recent frame's cursors, one per cell, row 0 at the top.
    var cursorFlags: [Bool] {
        cursorLock.lock()
        defer { cursorLock.unlock() }
        return cursorFlagsStorage
    }


    /// Half-precision bits compared as integers.
    ///
    /// For positive values a half's bit pattern rises with the value, so
    /// testing against 0.5's pattern (0x3800) is an ordinary numeric
    /// comparison and no conversion is needed. Anything with the sign bit set
    /// is negative and therefore below a half.
    ///
    /// Written this way originally because `Float16` was unavailable in the
    /// x86_64 half of the universal build. That build is gone, but reading the
    /// bits is still the cheaper of the two and needs no conversion at all.
    private static func halfExceedsHalf(_ bits: UInt16) -> Bool {
        bits >= 0x3800 && bits < 0x8000
    }

    /// Whether one cell of the raindrop state holds a cursor anybody can see.
    ///
    /// G carries the cursor flag and B says whether the column has been
    /// switched on yet, and **both** are needed. G alone is a ghost: the
    /// intro sweeps columns into life one at a time, but the raindrop pass
    /// computes a cursor for every cell whether or not its column is showing
    /// anything, so during the sweep there are cursors in columns that are
    /// still black. Text anchored to one of them is written by a drop nobody
    /// can see — the first message appearing letter by letter with nothing
    /// falling through it.
    ///
    /// One function, used by both readbacks. It was fixed once before, in the
    /// debug path only, and the live path went on reading G alone: the same
    /// bug survived its own fix because the rule was written down twice.
    static func isCursor(_ pixels: [UInt16], at cell: Int) -> Bool {
        halfExceedsHalf(pixels[cell * 4 + 1]) && halfExceedsHalf(pixels[cell * 4 + 2])
    }

    private func makeCursorReadback() {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.stateFormat, width: numColumns, height: numRows,
            mipmapped: false)
        d.usage = [.shaderRead]
        d.storageMode = .shared
        cursorReadback = device.makeTexture(descriptor: d)
    }

    /// Runs on a GPU completion thread, so the flags are behind a lock.
    private func collectCursors() {
        guard let readback = cursorReadback else { return }
        let count = readback.width * readback.height
        var pixels = [UInt16](repeating: 0, count: count * 4)
        pixels.withUnsafeMutableBytes { raw in
            readback.getBytes(raw.baseAddress!,
                              bytesPerRow: readback.width * 4 * MemoryLayout<UInt16>.size,
                              from: MTLRegionMake2D(0, 0, readback.width, readback.height),
                              mipmapLevel: 0)
        }
        let flags = (0..<count).map { Self.isCursor(pixels, at: $0) }
        cursorLock.lock()
        cursorFlagsStorage = flags
        cursorLock.unlock()
    }

    func renderOffscreen(width: Int, height: Int, time: Float,
                         warmupFrames: Int = 0, from start: Float = 0) -> CGImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.screenFormat, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: d) else { return nil }

        // Step the simulation up to `time` so the state textures are populated.
        let frames = max(0, warmupFrames)
        if frames > 0 {
            for i in 0..<frames {
                guard let warm = queue.makeCommandBuffer() else { return nil }
                // Measured here too, so a capture shows a counter reading
                // something rather than a stuck nought. Headless frames come
                // as fast as the card will make them and the number says so,
                // which is the truth about this path.
                measureFrameRate()
                // From `start`, so a second capture carries on from the first.
                let t = start + (time - start) * Float(i + 1) / Float(frames)
                encode(into: texture, commandBuffer: warm, time: t)
                warm.commit()
                warm.waitUntilCompleted()
            }
        } else {
            guard let cb = queue.makeCommandBuffer() else { return nil }
            encode(into: texture, commandBuffer: cb, time: time)
            cb.commit()
            cb.waitUntilCompleted()
        }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        pixels.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: bytesPerRow,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }

        let bitmapInfo = CGBitmapInfo(rawValue:
            CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: bitmapInfo, provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Renders the configured glyph atlas full-frame with the MSDF decoded.
    ///
    /// This exists to validate the M2 asset pipeline: comparing the result
    /// against the source PNG proves the texture's orientation and cell
    /// layout survived the trip into the bundle. Not part of the effect.
    func renderAtlas(width: Int, height: Int, glint: Bool = false) -> CGImage? {
        guard let vf = library.makeFunction(name: "screenVertex"),
              let ff = library.makeFunction(name: "atlasFragment") else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vf
        d.fragmentFunction = ff
        d.colorAttachments[0].pixelFormat = Self.screenFormat
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }

        let td = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.screenFormat, width: width, height: height, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .shared
        guard let target = device.makeTexture(descriptor: td),
              let commandBuffer = queue.makeCommandBuffer() else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(glint ? glintMSDF : glyphMSDF, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        return Self.image(from: target)
    }

    static func image(from texture: MTLTexture) -> CGImage? {
        let width = texture.width, height = texture.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        pixels.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: bytesPerRow,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let bitmapInfo = CGBitmapInfo(rawValue:
            CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: bitmapInfo, provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    private static func fail(_ message: String) {
        lastError = message
        NSLog("[GlyphOverflow] %@", message)
    }
}


// MARK: - The dive
//
// The renderer's side of deep-matrix's dive (see `DiveView` for the flight).
// Two real rains take turns: the main one (A) and the one behind the glyph
// flown into (B, `innerLayer`), each with its own seed. While the glyph is
// still to be gone through, B is drawn first into a picture of its own (the
// world), and the main rain, zoomed, shows it through the chosen glyph's
// strokes; once through, B is all there is, drawn straight to the screen. On
// arriving B's state is handed to A — the two layers swap textures — and B is
// dealt afresh.

extension RainRenderer {

    /// Each faux 3D sheet's seed, a multiple of its rain's, so no two sheets
    /// share their columns (deep-matrix's sheetSeed).
    static func sheetSeedScale(_ sheet: Int?) -> Float {
        switch sheet {
        case 0: return 1.93
        case 1: return 1.37
        case 2: return 1.71
        default: return 1
        }
    }
    /// The front rain's.
    static let frontSeedScale: Float = 2.13

    /// Sets the dive up for this renderer: its settings, its grid and every
    /// glyph's deepest points, the messages' and the clock's letters too.
    fileprivate func configureDive() {
        dive.configure(on: config.diveWorks, auto: config.diveAuto, config: config,
                       columns: numColumns)
        guard config.diveWorks else { return }
        let crop = Float(max(0, min(1, 1 - config.glyphEdgeCrop)))
        let transform = uniforms.glyphTransform
        func table(_ atlas: MTLTexture, _ grid: SIMD2<Float>, _ count: Int) -> [GlyphShape?] {
            GlyphDepth.table(atlas: atlas, grid: grid, count: max(1, count),
                             transform: transform, crop: crop) ?? []
        }
        let grid = uniforms.glyphTextureGridSize
        let glyphs = GlyphDepth.table(atlas: glyphMSDF, grid: grid,
                                      count: max(1, Int(grid.x) * Int(grid.y)),
                                      transform: transform, crop: crop)
        if let glyphs {
            let letters = messageIndex.isEmpty ? []
                : table(messageMSDF, uniforms.messageGridSize, messageIndex.count)
            let clock = clockIndex.isEmpty ? []
                : table(clockMSDF, uniforms.clockGridSize,
                        Int(uniforms.clockGridSize.x * uniforms.clockGridSize.y))
            dive.setDepths(DiveView.Depths(glyph: glyphs, letter: letters, clock: clock))
        } else {
            dive.setDepths(nil)
        }
        func shared() -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.stateFormat, width: numColumns, height: numRows,
                mipmapped: false)
            d.usage = [.shaderRead]
            d.storageMode = .shared
            return device.makeTexture(descriptor: d)
        }
        diveReadRaindrop = shared()
        diveReadSymbol = shared()
        diveReadEffect = shared()
    }

    /// A point of the view, where the shaders measure it (a share of it
    /// across, and up from the bottom), as the dive's square (vUV).
    private func diveVUV(_ position: SIMD2<Float>, _ viewSize: CGSize) -> SIMD2<Double> {
        let w = Double(viewSize.width), h = Double(viewSize.height)
        let b = max(w, h, 1)
        return SIMD2(0.5 + (Double(position.x) - 0.5) * w / b,
                     0.5 + (0.5 - Double(position.y)) * h / b)
    }

    /// A click. Picks the glyph there to dive into.
    func diveTap(at position: SIMD2<Float>, viewSize: CGSize) {
        guard config.diveWorks else { return }
        dive.tap(at: diveVUV(position, viewSize))
    }

    /// The scroll wheel or a pinch, about a point: `factor` above 1 zooms in,
    /// into the glyph there; below 1 back out. `notch`: a wheel's step, which
    /// Smooth wheel glides in.
    func diveZoom(at position: SIMD2<Float>, viewSize: CGSize, factor: Double, notch: Bool) {
        guard config.diveWorks else { return }
        dive.zoomBy(at: diveVUV(position, viewSize), factor, notch: notch)
    }

    /// Whether a click on the rain belongs to the dive.
    var divesOnClick: Bool { config.diveWorks }

    /// Moves the dive on a frame, before the rain is worked out.
    fileprivate func stepDive(time: Float, width: Int, height: Int) {
        guard config.diveWorks else {
            diveFrame = DiveView.Frame()
            diveHeld = DiveCellUniformsSwift()
            return
        }
        let elapsed = Double(max(0, time - (lastDiveTime ?? time)))
        lastDiveTime = time
        dive.setGeometry(width: Double(width), height: Double(height),
                         scale: Double(layer?.contentsScale ?? 1))
        if dive.wantsCells {
            diveCellsLock.lock()
            let cells = diveCellsLatest
            diveCellsLock.unlock()
            if let cells { dive.takeCells(cells) }
        }
        dive.step(dt: min(elapsed, 0.1), elapsed: elapsed)
        if dive.takePending() != nil, let inner = innerLayer {
            // Arriving, B's rain becomes the screen's; backing out, the
            // screen's becomes B's again: either way the two swap their state,
            // and so do their faux 3D sheets.
            func swapState(_ a: RainLayer, _ b: RainLayer) {
                swap(&a.intro, &b.intro)
                swap(&a.raindrop, &b.raindrop)
                swap(&a.symbol, &b.symbol)
                swap(&a.effect, &b.effect)
            }
            swapState(mainLayer, inner)
            for sheet in innerSheets {
                if let outer = layers.first(where: { !$0.isMain && $0.sheet == sheet.sheet }),
                   outer.columns == sheet.columns, outer.rows == sheet.rows {
                    swapState(outer, sheet)
                }
            }
        }
        let reseeds = dive.takeReseeds()
        reseedInner = reseeds.b
        reseedMain = reseeds.a
        diveFrame = dive.frame()
        var held = DiveCellUniformsSwift()
        if diveFrame.heldCell.x >= 0 {
            held.heldCell = SIMD2(Float(diveFrame.heldCell.x), Float(diveFrame.heldCell.y))
            held.heldFloor = diveFrame.heldFloor
            held.heldFreeze = diveFrame.heldFreeze ? 1 : 0
            held.heldSymbol = Float(diveFrame.heldSymbol)
        }
        diveHeld = held
    }

    /// What a sheet's state passes hold still for the dive: only the main
    /// rain's glyph dived into.
    private func diveCells(for layer: RainLayer) -> DiveCellUniformsSwift {
        layer.isMain ? diveHeld : DiveCellUniformsSwift()
    }

    /// Adjusts a sheet's uniforms for the dive: each rain its seed, the main
    /// one slowed as its glyphs grow, the rains behind with no intro, and the
    /// sheets fading as they are flown past and back in on arriving.
    private func diveAdjust(_ u: inout RainUniforms, for layer: RainLayer) {
        guard config.diveWorks else { return }
        let f = diveFrame
        let scale = Self.sheetSeedScale(layer.sheet)
        if layer.isInner {
            u.columnSeed = DiveView.seedOffset(f.seedB) * scale
            u.skipIntro = 1
            if reseedInner { u.tick = 0 }
            // The world behind the glyph comes in once the glyph has lost its
            // own colour.
            if f.active { u.layerBrightness *= Float(f.inner) }
            return
        }
        u.columnSeed = DiveView.seedOffset(f.seedA) * scale
        if reseedMain {
            u.tick = 0
            u.skipIntro = 1
        }
        if layer.isMain {
            u.time -= Float(f.shiftA)
            u.cycleSpeed *= Float(f.rateA)
        } else if layer.sheet == 0 {
            // The front sheet is flown past as its glyphs outgrow the screen.
            let z = f.active ? pow(f.za, f.powers.z) : 1
            let big = Double(max(outputWidth, outputHeight, 1))
            let small = Double(max(1, min(outputWidth, outputHeight)))
            let cellPx = big / Double(layer.columns) * z
            let t = max(0, min(1, (cellPx / small - 0.6) / 0.9))
            u.layerBrightness *= Float((1 - t * t * (3 - 2 * t)) * f.nearIn)
        }
    }

    /// What every draw of a sheet needs whether or not a dive is under way:
    /// Made of rain, the front sheet's rain, the worked rains' clock.
    private func diveBase(for layer: RainLayer) -> DiveDrawUniformsSwift {
        var d = DiveDrawUniformsSwift()
        let n = Double(numColumns)
        let ghw = max(0.01, config.glyphHeightToWidth)
        let big = Double(max(outputWidth, outputHeight, 1))
        let f = diveFrame
        let diving = config.diveWorks
        d.home = SIMD2(0.5, Float(0.5 / ghw))
        d.worldSize = SIMD2(Float(max(1, outputWidth)), Float(max(1, outputHeight)))
        d.worldScale = worldScale
        d.floorLight = Float(config.diveFloor)
        d.workedTime = diveClock * Float(config.animationSpeed)
        d.normalPx = Float(diving ? f.normalPx : big / n)
        d.cellPx = Float(big / Double(layer.columns))
        d.glow = Float(diving ? f.glow : 1)
        let made = config.madeOfRain && !config.volumetric
        d.madeOn = made ? 1 : 0
        d.madeOwn = Float(config.madeOwn)
        d.madeSpeed = Float(config.madeSpeed)
        d.madeBright = Float(config.madeBright)
        d.glyphColumns = Float(diving ? f.glyphColumns : max(3, config.madeColumns.rounded()))
        d.seed = Float((layer.isInner ? f.seedB : f.seedA) % 30000)
        if made, layer.isMain || (layer.isInner && layer.sheet == nil) {
            d.made = 1
        }
        if layer.sheet == 0, !layer.isInner, config.layer0Rain, !config.volumetric {
            d.winOn = 2
            d.winColumns = Float(max(2, config.layer0Columns.rounded()))
            d.winSeed = DiveView.seedOffset(diving ? f.seedA : 0) * Self.sheetSeedScale(0) + 7.71
            d.winOwn = Float(config.layer0Own)
            d.winCellPx = Float(big / Double(layer.columns)
                                * (diving && f.active ? pow(f.za, f.powers.z) : 1))
            d.winTime = diveClock * Float(config.animationSpeed)
        }
        return d
    }

    /// How a sheet is seen this frame of the dive.
    private func diveDraw(for layer: RainLayer) -> DiveDrawUniformsSwift {
        var d = diveBase(for: layer)
        let f = diveFrame
        guard config.diveWorks, f.active || layer.isInner else { return d }
        let n = Double(numColumns)
        func uv(_ v: SIMD2<Double>) -> SIMD2<Float> { SIMD2(Float(v.x / n), Float(v.y / n)) }
        let big = Double(max(outputWidth, outputHeight, 1))
        let scale = big / n
        d.on = 1
        let power = layer.sheet == 2 ? f.powers.y : layer.sheet == 1 ? f.powers.x : f.powers.z
        if layer.isInner {
            let z = layer.sheet == nil ? f.zb : pow(f.zb, power)
            d.centre = d.home
            d.aim = uv(f.aimOnScreen)
            d.scale = Float(1 / z)
            d.cellPx = Float(big / Double(layer.columns) * z)
            d.shape = 1
        } else if layer.isMain {
            d.centre = uv(f.centre)
            d.aim = .zero
            d.scale = Float(1 / f.za)
            d.cellPx = Float(scale * f.za)
            d.portal = f.through ? 0 : 1
            d.open = Float(f.open)
            d.bright = Float(f.bright)
            d.fill = Float(f.fill)
            d.chosenFill = Float(f.chosenGlow)
            d.flash = Float(f.flash)
            d.pick = SIMD2(Float(f.pick.x), Float(f.pick.y))
            d.inner = Float(f.inner)
            d.frontLevel = f.front > 0 ? Float(max(f.front, 1 - f.inner)) : 0
            setFront(&d, f)
        } else {
            // A faux 3D sheet grows as a power of the main rain's zoom: the
            // middle one slower, the back one slower still, the front faster.
            let z = pow(f.za, power)
            d.centre = uv(f.aim)
            d.aim = uv(f.aimOnScreen)
            d.scale = Float(1 / z)
            d.cellPx = Float(big / Double(layer.columns) * z)
            d.shape = 1
            let opens = layer.sheet == 1 ? config.diveSheetRain1
                : layer.sheet == 2 ? config.diveSheetRain2 : false
            if opens, !config.volumetric {
                d.winOn = 1
                d.winColumns = Float(max(2, config.diveSheetColumns.rounded()))
                d.winSeed = DiveView.seedOffset(f.seedA) * Self.sheetSeedScale(layer.sheet) + 5.17
                d.winOwn = Float(f.fill)
                d.winOpenAt = Float(config.diveSheetOpenAt)
                d.winCellPx = d.cellPx
            }
        }
        return d
    }

    /// The front rain as it is now: glued to the chosen glyph.
    private func setFront(_ d: inout DiveDrawUniformsSwift, _ f: DiveView.Frame) {
        d.frontShift = SIMD2(Float(f.frontShift.x), Float(f.frontShift.y))
        d.frontAim = SIMD2(Float(f.aimOnScreen.x), Float(f.aimOnScreen.y))
        d.frontTurnX = SIMD2(Float(f.frontTurn.columns.0.x), Float(f.frontTurn.columns.0.y))
        d.frontTurnY = SIMD2(Float(f.frontTurn.columns.1.x), Float(f.frontTurn.columns.1.y))
        d.frontScale = Float(1 / max(1e-12, f.zf))
        d.frontPx = Float(f.normalPx * f.zf)
        d.frontSeed = DiveView.seedOffset(f.seedB) * Self.frontSeedScale
        d.madeFront = SIMD2(Float(f.made.y), Float(f.made.z))
        d.madeFrontSeed = Float(f.made.x)
        d.chosenTint = f.chosenTint
    }

    /// The front rain alone, at `level`, and the chosen glyph's light washed
    /// over everything at `wash`: drawn over the world behind the glyph, or
    /// over the screen once through it, and lingering after arriving.
    fileprivate func diveOver(level: Double, wash: Double,
                              linger: Bool = false) -> DiveDrawUniformsSwift? {
        let f = diveFrame
        guard config.diveWorks, level > 0 || wash > 0 else { return nil }
        var d = diveBase(for: mainLayer)
        d.on = 1
        d.made = 0
        d.winOn = 0
        d.frontOver = Float(max(0, level))
        setFront(&d, f)
        if linger, let l = f.linger {
            d.frontShift = SIMD2(Float(l.shift.x), Float(l.shift.y))
            d.frontAim = SIMD2(Float(l.aimOnScreen.x), Float(l.aimOnScreen.y))
            d.frontTurnX = SIMD2(Float(l.turn.columns.0.x), Float(l.turn.columns.0.y))
            d.frontTurnY = SIMD2(Float(l.turn.columns.1.x), Float(l.turn.columns.1.y))
            d.frontScale = Float(1 / max(1e-12, l.zf))
            d.frontPx = Float(f.normalPx * l.zf)
            d.frontSeed = DiveView.seedOffset(l.seed) * Self.frontSeedScale
            d.madeFront = SIMD2(Float(l.made.y), Float(l.made.z))
            d.madeFrontSeed = Float(l.made.x)
        }
        if wash > 0 {
            // The chosen glyph's own light, as its drop left it.
            let u = uniforms
            var base = f.chosenRaw * u.baseContrast + u.baseBrightness
            if u.brightnessOverride > 0, base > u.brightnessThreshold { base = u.brightnessOverride }
            d.wash = Float(wash) * max(0, min(1, base))
        }
        return d
    }

    /// The world behind the chosen glyph, the size of the rain's picture.
    fileprivate func ensureDiveWorld(width: Int, height: Int) -> MTLTexture? {
        if let world = diveWorld, world.width == width, world.height == height,
           (diveWorldTint != nil) == tintOn {
            return world
        }
        diveWorld = makeRenderTarget(width: width, height: height, format: Self.outputFormat)
        diveWorldTint = tintOn ? makeRenderTarget(width: width, height: height,
                                                  format: Self.outputFormat) : nil
        return diveWorld
    }

    /// Copies the main rain's cells out, for the dive to pick from a frame on.
    private func readDiveCells(_ layer: RainLayer, front: Int,
                                   commandBuffer: MTLCommandBuffer) {
        guard let raindrop = diveReadRaindrop, let symbol = diveReadSymbol,
              let effect = diveReadEffect,
              let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        let size = MTLSize(width: min(layer.columns, raindrop.width),
                           height: min(layer.rows, raindrop.height), depth: 1)
        for (from, to) in [(layer.raindrop[front], raindrop), (layer.symbol[front], symbol),
                           (layer.effect[front], effect)] {
            blit.copy(from: from, sourceSlice: 0, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: size,
                      to: to, destinationSlice: 0, destinationLevel: 0,
                      destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        blit.endEncoding()
        let contrast = uniforms.baseContrast, brightness = uniforms.baseBrightness
        let override = uniforms.brightnessOverride, threshold = uniforms.brightnessThreshold
        commandBuffer.addCompletedHandler { [weak self] _ in
            guard let self else { return }
            let cells = Self.diveCells(raindrop: raindrop, symbol: symbol, effect: effect,
                                       contrast: contrast,
                                       brightness: brightness, override: override,
                                       threshold: threshold)
            self.diveCellsLock.lock()
            self.diveCellsLatest = cells
            self.diveCellsLock.unlock()
        }
    }

    /// The cells as the dive reads them: how lit each is as shown, its raw
    /// drop, its glyph and its kind.
    fileprivate static func diveCells(raindrop: MTLTexture, symbol: MTLTexture,
                                      effect: MTLTexture,
                                      contrast: Float, brightness: Float, override: Float,
                                      threshold: Float) -> DiveView.Cells {
        let w = raindrop.width, h = raindrop.height
        func read(_ t: MTLTexture) -> [Float16] {
            var pixels = [Float16](repeating: 0, count: w * h * 4)
            pixels.withUnsafeMutableBytes { raw in
                t.getBytes(raw.baseAddress!, bytesPerRow: w * 4 * MemoryLayout<Float16>.size,
                           from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            }
            return pixels
        }
        let r = read(raindrop), s = read(symbol), e = read(effect)
        var tint = [SIMD2<Float>](repeating: .zero, count: w * h)
        var lit = [Float](repeating: 0, count: w * h)
        var raw = [Float](repeating: 0, count: w * h)
        var index = [Int](repeating: 0, count: w * h)
        var kind = [Int](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let drop = Float(r[i * 4])
            let cursor = Float(r[i * 4 + 1]) > 0.5
            let on = Float(r[i * 4 + 2]) > 0.5
            var base = drop * contrast + brightness
            if override > 0, base > threshold, !cursor { base = override }
            lit[i] = on ? max(0, min(1, base)) : 0
            raw[i] = drop
            index[i] = Int(Float(s[i * 4]).rounded())
            kind[i] = Int(Float(s[i * 4 + 2]).rounded())
            tint[i] = SIMD2(Float(e[i * 4 + 2]), Float(e[i * 4 + 3]))
        }
        return DiveView.Cells(columns: w, rows: h, lit: lit, raw: raw, index: index, kind: kind,
                              tint: tint)
    }
}
