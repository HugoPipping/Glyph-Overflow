import Foundation

// Most of what follows is Rezmason's, ported from config.js — © 2018 Rezmason,
// MIT license. Anything marked "not in the original" is ours.

/// Every knob the effect exposes.
///
/// Port of the `defaults` object in `js/config.js`. Field names and default
/// values are kept identical to the original so the two can be compared
/// line by line — including the ones we don't use (see `Unused` below).
struct MatrixConfig {

    /// The widest grid anything will build, in cells each way.
    ///
    /// Lives here rather than in the renderer because both the door and the
    /// point of use need it, and they are in different halves of the program.
    /// Metal's own texture limit is 16384; the real ceiling is lower, since the
    /// grid's state is four textures doubled for ping-pong. Four thousand
    /// columns renders; nothing sane asks for more, and a link asking for
    /// eighteen quintillion used to abort the process.
    static let gridLimit = 4096


    // MARK: Glyphs
    var font = "matrixcode"
    /// Post-processing effect: palette | plain | pride | stripes | image | mirror | none
    var effect = "palette"
    /// Texture layered over the base glyph layer.
    var baseTexture: String?
    /// Texture layered over the glint layer.
    var glintTexture: String?

    // MARK: Colour
    /// The colour "behind" the glyphs.
    var backgroundColor = MatrixColor.hsl(0, 0, 0)
    /// Whether the "cursor" — the brightest glyph at the bottom of a
    /// raindrop — gets its own colour.
    var isolateCursor = true
    var cursorColor = MatrixColor.hsl(0.242, 1, 0.73)
    var cursorIntensity: Double = 2
    /// Whether per-glyph highlights ("glints") appear.
    var isolateGlint = false
    var glintColor = MatrixColor.hsl(0, 0, 1)
    var glintIntensity: Double = 1
    /// The ramp glyph brightness is mapped through.
    var palette: [PaletteEntry] = [
        PaletteEntry(color: .hsl(0.3, 0.9, 0.0), at: 0.0),
        PaletteEntry(color: .hsl(0.3, 0.9, 0.2), at: 0.2),
        PaletteEntry(color: .hsl(0.3, 0.9, 0.7), at: 0.7),
        PaletteEntry(color: .hsl(0.3, 0.9, 0.8), at: 0.8),
    ]

    // MARK: Motion
    /// Global multiplier on every animation.
    var animationSpeed: Double = 1
    var fps: Double = 60
    /// How fast volumetric rain approaches the eye.
    var forwardSpeed: Double = 0.25
    /// How fast raindrops descend.
    var fallSpeed: Double = 0.3
    /// How fast glyphs change symbol.
    var cycleSpeed: Double = 0.03
    /// Minimum frames between glyph changes.
    var cycleFrameSkip: Int = 1

    // MARK: Bloom
    var bloomStrength: Double = 0.7
    var bloomSize: Double = 0.4
    /// Minimum brightness that still gets blurred.
    var highPassThreshold: Double = 0.1

    // MARK: Brightness
    var baseBrightness: Double = -0.5
    var baseContrast: Double = 1.1
    var glintBrightness: Double = -1.5
    var glintContrast: Double = 2.5
    /// Global brightness override. Only applied when > 0.
    var brightnessOverride: Double = 0.0
    /// Below this, a glyph counts as invisible.
    var brightnessThreshold: Double = 0
    /// Rate at which glyphs light up and dim.
    var brightnessDecay: Double = 1.0
    /// Random per-pixel dimming, to hide colour banding.
    var ditherMagnitude: Double = 0.05

    // MARK: Grid
    /// Longest dimension of the glyph grid, in glyphs.
    var numColumns: Int = 80
    /// In volumetric mode, actual columns relative to the grid.
    var density: Double = 1
    var glyphEdgeCrop: Double = 0.0
    var glyphHeightToWidth: Double = 1
    var glyphVerticalSpacing: Double = 1
    var glyphFlip = false
    /// Degrees. The original only really supports multiples of 90.
    var glyphRotation: Double = 0
    /// Angle rain falls at, in **radians**.
    var slant: Double = 0
    /// Whether glyphs arc around a centre instead of sitting in a grid.
    var isPolar = false
    /// Frequency and length of raindrops within a column.
    var raindropLength: Double = 0.75
    /// Render scale multiplier.
    var resolution: Double = 0.75
    var volumetric = false
    var isometric = false

    // MARK: Blur up close (volumetric only)
    //
    // Not in the original. Not a focal plane either, any more: nothing in the
    // distance blurs. A column blurs once it is nearer than a chosen depth, and
    // goes on blurring more the nearer it gets, which is what coming at a lens
    // actually looks like and is one setting fewer to explain.
    //
    // Done to whole slices of depth rather than to each glyph. Depth belongs to
    // the *column* here — one hash of the column index decides it, so a column
    // moves forward as a body — which makes a band of depth a set of whole
    // columns, and a set of whole columns is something that can be drawn into a
    // target of its own and blurred as a picture.

    /// How far the nearest columns blur. 0 turns the whole thing off.
    var nearBlur: Double = 0
    /// The depth blurring starts at, in the same 0...1 the rain uses:
    /// 0 is furthest away, 1 is at the lens. Nothing beyond this softens.
    var nearBlurFrom: Double = 0.6
    /// The shape of the ramp between the two. 0 is a straight line; below 0
    /// the blur arrives early and levels off, above 0 it holds back and
    /// gathers near the lens. Read as an exponent of 3, so -1 is a cube root
    /// of the distance travelled and +1 is a cube.
    var nearBlurCurve: Double = 0

    // MARK: Written text in the corridor
    //
    // In volumetric mode a column's distance and its vertical offset are both
    // functions of the column alone — `rand(vec2(aPosition.x, 0.))` and
    // `rand(vec2(aPosition.x, 1.))` in `rainVertex`. So a phrase written down
    // one column shares one depth and one offset and holds together, while
    // anything spanning columns is scattered across distances. That is why
    // volumetric folds text to vertical letters; see `ConfigParams.build`.
    //
    // Which column a phrase lands in therefore decides how far away it is, and
    // a phrase that spawns at the far end of the corridor is too small to read
    // by the time anyone notices it. So the column is chosen for its distance.

    /// Where a written phrase is placed, in the same 0…1 the rain uses: 0 is
    /// furthest away, 1 is at the lens.
    var volumetricTextDepth: Double = 0.65
    /// How far either side of that a column may be and still be chosen.
    ///
    /// A fence, and inside the fence a preference: a column at the asked-for
    /// distance is far likelier to be picked than one at the edge of the band.
    /// A hard gate with a flat interior was why the setting above did so
    /// little — at the default spread half the corridor qualified and every
    /// part of it equally.
    var volumetricTextDepthSpread: Double = 0.25

    /// Keep every cell of a phrase inside the frame.
    ///
    /// The two ends of the corridor fail for different reasons, so only one of
    /// them is a bound worth having. Near the lens it is geometry: a phrase of
    /// n cells spans `n / (rows · (1 − depth))` of the screen's height, so past
    /// a certain distance it is simply taller than the screen and you are
    /// reading two letters of eleven. Far away it is only dimness — small and
    /// faint, but legible, and rather the point of a corridor.
    var volumetricTextOnScreen = true
    /// How strongly a phrase is drawn towards the middle of the screen, 0 for
    /// not at all. Sharpens as a column nears the lens, where an off-centre
    /// phrase is both enormous and half out of frame.
    var volumetricTextCentreBias: Double = 1.5
    /// The smallest a glyph may be and still be worth writing on, as a share of
    /// the screen's height.
    ///
    /// Depends on the column count and nothing else the settings say: at 80
    /// columns a glyph is a fortieth of the screen at the far end, at 400 it is
    /// a two-hundredth. Yields to the bound above when the two together would
    /// leave a phrase nowhere at all — small beats absent.
    var volumetricTextMinGlyph: Double = 0.015

    // MARK: Set dressing
    var hasThunder = false
    /// "box" | "circle" | nil
    var rippleTypeName: String?
    var rippleThickness: Double = 0.2
    var rippleScale: Double = 30
    var rippleSpeed: Double = 0.2
    var skipIntro = true
    /// Skip the blank cells in a glyph atlas — space characters that the
    /// original happily draws, leaving occasional holes in the rain.
    ///
    /// **This defaults to on, which differs from the original.** Set
    /// `skipBlankGlyphs=false` to get the original's behaviour back.
    var skipBlankGlyphs = true

    // MARK: Clicking
    //
    // Not in the original, whose only click response is in the webcam mirror
    // effect. The screensaver never sees a click — one dismisses it — so this
    // is for the app and the full screen view.

    // Rings and waves each have settings of their own, spelled as on the web
    // (deep-matrix, 27 Oct). They shared one switch, one timer and one speed,
    // with a style saying which of them played; links and settings written
    // that way are read into these by `ConfigParams.upgradeRipples`.

    /// The rings' main switch: off silences every ring, and the version's own
    /// ripples, without changing any setting under it.
    var ripplesOn = true
    /// The waves' main switch, the same way.
    var wavesOn = true

    /// A ring is this app's own: an expanding hoop of lit cells in the rain's
    /// grid, fading as it goes. A click or tap sets one off.
    var ringOnClick = false
    /// Where it was clicked; off, each starts somewhere new at random.
    var ringAtPointer = true
    /// Average seconds between rings that set themselves off, with nothing
    /// clicked; 0 is never. The only kind the installed screensaver can show.
    /// Jittered a fifth either way, so they do not arrive like a metronome.
    var ringEvery: Double = 0
    /// "box" | "circle"; nil follows the version's own ripple, a circle if it
    /// has none.
    var ringShape: String?
    /// How fast the ring spreads: 1 is six half-screens a second, the pace of a
    /// version's own ripple.
    var ringSpeed: Double = 1
    /// How thick the hoop is, as a share of half the screen.
    var ringWidth: Double = 0.2

    /// A wave is Rezmason's water, lifted out of the mirror effect: a train of
    /// concentric rings that bends the whole finished picture and brightens it.
    var waveOnClick = false
    var waveAtPointer = true
    /// As `ringEvery`, for waves.
    var waveEvery: Double = 0
    /// How fast the front travels outward. 1 is the speed it was drawn at.
    var waveSpeed: Double = 1
    /// How hard the wave pushes, the bend and the brightening together. 1 is
    /// the original's own figure.
    var waveStrength: Double = 1
    /// Carry the wave in a packet that travels, rather than the film's sinc.
    ///
    /// The original's `sin(t * 40) / t` is not zero anywhere, so the instant a
    /// click lands the whole screen is already ringing — faithful, and it reads
    /// as the screen being struck rather than a place on it. With this on the
    /// ringing is carried in a window that sits on the wavefront: it starts at
    /// the click, moves outward, weakens as it spreads and then goes entirely.
    var waveTravels = true
    /// How broad the travelling wave is, as a share of the screen's height.
    var waveWidth: Double = 0.11

    /// Whether anything can set a ring off, with the section switched on.
    var ringsPlay: Bool { ripplesOn && (ringOnClick || ringEvery > 0) }
    /// Whether anything can set a wave off, with the section switched on.
    var wavesPlay: Bool { wavesOn && (waveOnClick || waveEvery > 0) }
    /// Whether a click on the rain belongs to the rain.
    var clicksPlay: Bool {
        (ripplesOn && ringOnClick) || (wavesOn && waveOnClick) || diveWorks
    }

    // MARK: The dive
    //
    // deep-matrix's: click a glyph and fly into it, out into a rain of its
    // own behind it, until that rain is the screen. Spelled as on the web.

    /// Click (or tap) a glyph to fly into it. The installed screensaver never
    /// sees a click, so there it needs `diveAuto`.
    var dive = false
    /// Dive on its own, again and again, into well-lit glyphs near the middle.
    var diveAuto = false
    /// How bright a glyph the auto-dive picks, at least, against the brightest.
    var diveAutoMin: Double = 0.3
    /// And at most.
    var diveAutoMax: Double = 0.75
    /// How fast a click flies in and the auto-dive goes: at 1, four seconds.
    var diveSpeed: Double = 0.2
    /// Columns of the rain behind a glyph across it when the dive begins, and
    /// so how far behind the glyph that rain lies.
    var diveColumns: Double = 40
    /// How much the rain dived out of slows as its glyphs grow, 1 to a stop.
    var diveSlow: Double = 0.75
    /// How brightly the picked glyph lights up, for a moment, as the dive starts.
    var diveFlash: Double = 1
    /// How low the chosen glyph may fade, as a share of its brightness when
    /// picked: 1 not at all, 0 as the rain.
    var diveHold: Double = 1
    /// How dark the rain seen inside a glyph may go as the glyph fades.
    var diveFloor: Double = 0.35
    /// How far into the dive the glyph opens onto its rain: 0 at once, 1 when
    /// it fills the screen.
    var diveOpen: Double = 0.1
    /// How fast the rain behind grows, against the glyph, until through it.
    var diveParallax: Double = 0.5
    /// Over how much of the way in the picked glyph glides to the centre.
    var diveCentring: Double = 0.33
    /// Over how much of the way in the aim drifts from the pointer onto a stroke.
    var diveSnap: Double = 0.2
    /// How long the rain behind takes to come to rest, once through.
    var diveSettle: Double = 1
    /// How bright rain too small to read is shown, against its true brightness.
    var diveGlow: Double = 1
    /// With faux 3D sheets, how much slower than their rain they grow.
    var diveSheetParallax: Double = 0.5
    /// The glyph dived into stops changing at once; else it slows with the rain.
    var diveFreeze = true
    /// How big a glyph has grown (a share of the screen's long side) when the
    /// rain has slowed to a stop.
    var diveFreezeSize: Double = 0.1
    /// A rain in front of the one behind the chosen glyph, its glyphs as big as
    /// the other glyphs' rains': what the chosen glyph shows first.
    var diveFront = true
    /// Seconds before going through that the front rain starts fading.
    var diveFrontFadeStart: Double = 2
    /// Seconds it takes to fade away.
    var diveFrontFadeLength: Double = 3
    /// Seconds past arriving it may stay, over the rain arrived at.
    var diveFrontLinger: Double = 2
    /// How little of its own colour the chosen glyph has left when the rain
    /// behind starts to show in it (with the front rain).
    var diveInnerAt: Double = 0.08
    /// How far in the chosen glyph starts losing its own colour, and has lost it.
    var diveColourFrom: Double = 0
    var diveColourTo: Double = 1
    /// How much further its glow fades on past Colour gone, in shares of the way in.
    var diveGlowFade: Double = 0.08
    /// How much slower the auto-dive goes as it crosses into the new rain, and
    /// over which stretch of the way in.
    var diveAutoSlow: Double = 0.5
    var diveAutoSlowFrom: Double = 0.75
    var diveAutoSlowTo: Double = 1.25
    /// A scroll wheel's notches glide into the zoom instead of stepping, over
    /// this many seconds each.
    var diveWheelSmooth = false
    var diveWheelGlide: Double = 0.2
    /// The dive's one-glyph mask (deep-matrix's diveGlyphMask).
    var diveGlyphMask = true
    /// Stop in a dive, in % of the screen (deep-matrix's diveSheetsStop).
    var diveSheetsStop: Double = 3
    /// Each layer's resolution (deep-matrix's, 8 Dec): the sheets behind at
    /// this share of the picture's (each its own, or nil for the shared one),
    /// and the world inside the dive's glyph, eased to full as it fills the
    /// screen.
    var sheetResolution: Double = 1
    var sheetResolutionMiddle: Double?
    var sheetResolutionBack: Double?
    var diveWorldResolution: Double = 1
    /// The world's own sheets at this share of what they'd otherwise be.
    var diveWorldSheetResolution: Double = 1
    /// Space pauses the rain and sets it going again (deep-matrix's spacePauses).
    var spacePauses = true
    /// The rain's fixed settings written into its shader as function constants
    /// (deep-matrix's leanShader).
    var leanShader = true
    /// The faux 3D sheets' glyphs open onto rain as they grow in the dive.
    var diveSheetRain1 = true
    var diveSheetRain2 = true
    /// How big a cell of the rain inside a sheet's glyphs is, in pixels, when
    /// they start to open; and its columns across a glyph.
    var diveSheetOpenAt: Double = 2
    var diveSheetColumns: Double = 12

    // MARK: Made of rain (deep-matrix)

    /// Every glyph of the main rain is a small rain of its own, the very rain
    /// the dive opens onto.
    var madeOfRain = false
    /// Columns of that rain across each glyph.
    var madeColumns: Double = 8
    /// How much of each glyph's own colour shows behind its rain.
    var madeOwn: Double = 0.3
    /// How fast the rain inside falls and cycles, against the main rain.
    var madeSpeed: Double = 1
    /// How bright the rain inside is.
    var madeBright: Double = 1
    /// The front sheet's glyphs made of rain of their own, that many columns
    /// across, over that much of their own colour.
    var layer0Rain = true
    var layer0Columns: Double = 6
    var layer0Own: Double = 0.3

    /// Whether this rain can be dived into at all: flat rain only.
    var diveWorks: Bool { dive && !volumetric }

    // MARK: Faux 3D
    //
    // Not in the original. Extra sheets of 2D rain behind (and optionally in
    // front of) the main one, each at its own scale, brightness and speed.
    // Cheaper than the volumetric mode and a different look: flat planes at
    // different distances rather than a corridor of glyphs coming at you.
    //
    // Every layer's size is a *multiple* of the main column count rather than
    // an absolute number, so changing the main grid keeps the whole stack in
    // proportion instead of quietly breaking it.

    /// The two sheets behind the main rain, each on its own switch.
    ///
    /// This was a count — none, one or two — which is why the panel had a popup
    /// where everything else in the app has a checkbox, and why the far sheet
    /// could not be had without the near one. Two switches say the same thing
    /// and say it better. `layers=2` in a link still sets both, so nothing
    /// saved before this stops meaning what it meant.
    var layer1On = false
    var layer2On = false
    /// A sheet in front, usually large and out of focus.
    var frontLayer = false

    // deep-matrix's defaults (Hugo, 30 Oct): the middle sheet at three times
    // the columns, dimmer, slower and sparser; the back sheet at six. They
    // were 1.7, 0.55, 0.6 and 1.3, and 2.8.
    var layer1Scale: Double = 3
    var layer1Brightness: Double = 0.47
    var layer1FallSpeed: Double = 0.41
    var layer1Drops: Double = 1.42
    var layer1CycleSpeed: Double = 0.7
    var layer1Blur: Double = 0

    var layer2Scale: Double = 6
    var layer2Brightness: Double = 0.32
    var layer2FallSpeed: Double = 0.38
    var layer2Drops: Double = 1.6
    var layer2CycleSpeed: Double = 0.5
    var layer2Blur: Double = 0.15

    var frontScale: Double = 0.45
    var frontBrightness: Double = 0.5
    var frontFallSpeed: Double = 1.5
    var frontDrops: Double = 2.2
    var frontCycleSpeed: Double = 1.2
    var frontBlur: Double = 0.6

    /// How much the nearer layers' glyphs cover the rain behind them, once
    /// there is a sheet behind: a lit glyph's strokes wholly, a fading one
    /// less. 0 adds every layer's light together, the film's own look. From
    /// deep-matrix, where Hugo made it 1, opaque, the default.
    var glyphOpacity: Double = 1
    /// The same for the sheet in front (`layer0` on the web), on its own.
    var layer0Opacity: Double = 0.6

    /// True when anything beyond the main sheet is being drawn.
    var hasExtraLayers: Bool { layer1On || layer2On || frontLayer }

    // MARK: Each layer's own colour
    //
    // From deep-matrix (js/regl/tint.js), and spelled as it is there so a link
    // from the web gives the same look: `main` is the main rain, `layer0` the
    // sheet in front (`frontLayer` here), `layer1` and `layer2` the two behind.
    //
    // How much of the layer's light is turned to its own hue, keeping how
    // bright and how white it is — 0 leaves the palette's colours alone — and
    // the hue, in degrees round the colour wheel (0 red, 120 green, 240 blue).
    // Its glow takes the colour too. Both are clamped where they are used
    // (0–1, 0–360, as the web reads them) rather than where they are read, so
    // the box beside the slider takes whatever is typed into it.

    var mainTint: Double = 0
    var mainTintHue: Double = 200
    var layer0Tint: Double = 0
    var layer0TintHue: Double = 200
    var layer1Tint: Double = 0
    var layer1TintHue: Double = 200
    var layer2Tint: Double = 0
    var layer2TintHue: Double = 200

    /// Whether any sheet that is actually drawn asks for a colour of its own.
    ///
    /// The renderer draws the second picture — the tint — only when this is
    /// true, so a look with every colour at 0 costs exactly what it did before
    /// the colours existed. A colour on a sheet that is switched off asks for
    /// nothing.
    var anyLayerTint: Bool {
        guard effectColoursByPalette else { return false }
        return
            mainTint > 0 || (frontLayer && layer0Tint > 0)
            || (layer1On && layer1Tint > 0) || (layer2On && layer2Tint > 0)
    }

    /// Whether the palette is what colours the rain — the effects the colour
    /// system works with. The stripes, the image and the mirror bring colours
    /// of their own, and "none" is the debug view. Matches `EndEffect`.
    var effectColoursByPalette: Bool {
        !["none", "customStripes", "stripes", "pride", "transPride", "trans",
          "image", "mirror"].contains(effect)
    }

    // MARK: Text in the rain
    //
    // Not in the original. Words and a clock, written into the rain's own grid
    // of cells — see Sources/GridText.

    /// Show the time.
    var clock = false
    /// "shape" draws it large, picked out of the rain; "glyphs" writes it at
    /// the rain's own scale, one character per cell.
    var clockStyle = "shape"
    var clock24 = true
    var clockSeconds = false
    var clockDate = false
    /// Cap height as a share of the grid's height, in shape style.
    var clockSize: Double = 0.3
    /// "horizontal" · "vertical" — down a column, as the code falls.
    ///
    /// In letters style a vertical clock is written by one of the rain's own
    /// drops, the way a message is, and the date carries on down the same
    /// column beneath the time.
    var clockOrientation = "horizontal"
    /// The date's size, as a share of the time's. Shape style only — in letters
    /// style everything is one character per cell and there is no size to set.
    var clockDateSize: Double = 0.42
    /// How far the date sits below the time, as a share of the time's size.
    var clockDateGap: Double = 0.18
    /// "centre" · "top" · "bottom" · "random"
    var clockPosition = "centre"

    /// A frame-rate readout, drawn the way the clock is.
    ///
    /// Kept next to the clock rather than off in a debug corner of its own,
    /// because it is the same thing: a number written into the rain's grid in
    /// the clock's face and the clock's colour. It is a diagnostic, so it sits
    /// in a corner and stays there — no schedule, no fade, no waiting for a
    /// drop to write it.
    var fpsCounter = false
    /// Which corner: topLeft | topRight | bottomLeft | bottomRight.
    var fpsCorner = "topRight"
    /// How large a digit is, as a share of the screen's height.
    ///
    /// Its own size rather than the rain's cell size, because the counter is
    /// drawn in screen space and the rain's cells have no size there once the
    /// rain has depth. The default is about one rain glyph at eighty columns,
    /// which is where it started.
    var fpsSize: Double = 0.025
    /// How many of the counter's own glyphs in from that corner, on both
    /// sides. A counter hard against the edge is the first thing a curved tube
    /// throws away.
    var fpsInset: Double = 2
    /// Seconds between appearances. 0 keeps it on screen, which is what a
    /// clock is usually for.
    var clockEvery: Double = 0
    /// How long it stays, when it is not always on.
    var clockHold: Double = 10

    /// Words woven into the rain, separated by newlines or vertical bars.
    var messages = ""
    /// Whether those words are actually shown.
    ///
    /// Separate from `words` on purpose: clearing the list used to be the only
    /// way to turn phrases off, which meant switching them off threw the
    /// phrases away. This keeps them.
    var showMessages = true
    /// Let the first message be written during the opening sweep.
    ///
    /// Everything written into the rain otherwise waits for the intro to
    /// finish passing. This is the exception, and it exists because the intro
    /// sends a few drops down ahead of the rest: with this on, one of those
    /// leading drops writes the first message onto an otherwise empty screen.
    /// Only the first — the ones after it wait like everything else, and the
    /// clock waits regardless.
    var introWritesMessage = false
    var messageStyle = "glyphs"
    /// Cap height as a share of the grid's height, in shape style.
    var messageSize: Double = 0.25
    /// "random" · "centre"
    var messagePlacement = "random"
    /// "horizontal" · "vertical" — down a column, as the film's code falls.
    var messageOrientation = "horizontal"
    /// "sequential" · "random" — which phrase comes next.
    ///
    /// In turn by default: a list is written in an order, and reading it in
    /// that order is usually what was meant by writing it that way.
    var messageOrder = "sequential"
    /// How a word arrives and leaves, in letters style.
    ///
    /// "cursor" writes it a character at a time behind a falling cursor and
    /// erases it the same way, which is how the film does it. "fade" brings
    /// the whole thing up at once, which is easier to read.
    var messageReveal = "cursor"
    /// How a phrase leaves, once the rain has taken its letters back.
    ///
    /// The exit has two stages. First the letters **corrupt**: each one, at its
    /// own moment, stops being a character and goes back to cycling matrix
    /// glyphs like any other cell, while keeping the phrase's brightness. Only
    /// when all of them have gone back to code does the block itself leave —
    /// by fading from the top, or by being wiped as the next drop falls
    /// through it.
    ///
    /// "either" is whichever of those happens first, which is the cinematic
    /// answer and the default.
    var messageExit = "either"
    /// Seconds for the corruption to spread across the whole phrase.
    var messageCorrupt: Double = 2

    /// How long a cell takes to go dark once the rain's cursor has left it.
    ///
    /// Read straight out of the shader's own arithmetic rather than guessed at.
    /// `getRainBrightness` is `1 - fract(rainTime)`, and `rainTime` advances by
    /// `fallSpeed × speedOffset / raindropLength` for every second of
    /// simulation time — so one whole cycle, full brightness down to nothing,
    /// takes the reciprocal of that. `animationSpeed` scales simulation time
    /// against the clock.
    ///
    /// The per-column speed offset is a random 0.5…1, so a fixed 0.75 stands in
    /// for it: some columns fade a little quicker than this and some a little
    /// slower, which is true of the rain itself. Looping mode pins it at 0.5.
    ///
    /// Text written into the rain fades over exactly this, so a phrase dies
    /// away at the same rate as the code around it. About three and a third
    /// seconds at the defaults.
    var rainTrailSeconds: Double {
        let offset = loops ? 0.5 : 0.75
        let rate = max(0.0001, fallSpeed * offset * animationSpeed)
        return min(60, max(0.05, raindropLength / rate))
    }

    /// **The gap timer.** Seconds from one phrase's display timer running out
    /// to the next phrase becoming due — not from the last one leaving, so a
    /// phrase still corrupting and fading does not hold up its successor.
    var messageEvery: Double = 12
    /// **The display timer.** How long a phrase stands before it is allowed to
    /// start coming apart.
    ///
    /// A vertical phrase starts it when the writing starts: one drop writes the
    /// whole thing in a moment. A horizontal one starts it when the last
    /// character lands, because its characters wait for a drop down their own
    /// column and the line can take a while to fill in.
    var messageHold: Double = 5

    // MARK: How each of the two looks
    //
    // Words and the clock keep their own copy of all of this rather than
    // sharing one. They are usually doing different jobs at the same time — a
    // clock drawn large as a shape while phrases are written at the rain's own
    // scale — and a setting that suits one then cannot suit the other. The
    // older shared names (`textLegibility` and the rest) are still accepted as
    // parameters and set both, so existing links keep working.

    /// How hard the clock insists on being read: at 0 it only shows where rain
    /// happens to be falling, at 1 it is lit whether or not anything is there.
    var clockLegibility: Double = 0.5
    /// Seconds of fade at each end of an appearance. Shape style only —
    /// glyph-space text fades over `rainTrailSeconds` instead.
    var clockFade: Double = 0.8
    /// Typeface for the clock. Empty means the rain's own code — see
    /// `clockCodeFont`.
    var clockFont = ""
    /// Draw the clock in the family's bold face.
    ///
    /// Worth knowing: bold is not free in an MSDF. Heavy strokes at the atlas's
    /// cell size start to close their own counters — the holes in a, e and g —
    /// so a very heavy family may need a larger cell rather than this flag.
    var clockBold = false
    /// "palette" takes the rain's own colours; "cursor" uses the cursor colour,
    /// which is usually white and makes the clock stand out.
    var clockColorSource = "palette"

    /// How large the clock's letters are drawn, in letters style.
    ///
    /// 1 puts capitals at the height of a glyph of the film's own code, which
    /// is what makes written text sit in the rain rather than beside it. It is
    /// a setting rather than a constant because how loud letters should be next
    /// to the code is a matter of taste: Latin letterforms carry more detail
    /// per glyph than the code does, and matching it exactly can read as
    /// shouting.
    ///
    /// Baked into the alphabet's atlas rather than applied when drawing, so
    /// changing it builds a new one. Anything that would push a font's
    /// ascenders or descenders out of their cells is quietly held back — a
    /// clipped letter is worse than a slightly small one.
    var clockLetterSize: Double = 1

    /// The same six, for phrases.
    /// How many cells past a letter the drop must be before that letter
    /// appears, on top of the one cell that means "has left it".
    ///
    /// 0, the default, lights the letter the instant the drop moves on — the
    /// rain's own timing, and the one that reads as code being written rather
    /// than text appearing. Higher and the cell keeps falling as ordinary code
    /// for a moment first, so the message is left behind by the rain instead.
    var messageWriteDelay: Double = 0

    var messageLegibility: Double = 0.5
    var messageFade: Double = 0.8
    var messageFont = ""
    var messageBold = false
    var messageColorSource = "palette"
    var messageLetterSize: Double = 1

    /// What `clockFont` and `messageFont` fall back to.
    ///
    /// A shared baseline and a single scale mean the whole alphabet has to fit
    /// one band, so the default wants moderate ascenders and an open lowercase.
    /// Placeholder until the specimen is identified.
    /// (`resolvedClockFont` and `resolvedMessageFont`, which turn these plus the
    /// bold flags into concrete faces, live beside `FontOutlines` — the config
    /// layer is built on its own for the parity test and cannot see the font
    /// code.)
    static let defaultTextFont = "Optima"

    /// The clock's own alphabet, cut out of the matrix code's own glyphs.
    ///
    /// A clock needs ten digits, a colon and a full stop, and the film's font
    /// very nearly has them already — some the right way round, some mirrored,
    /// the 3 upside down, and a 6 that is a 9 turned over. So the default clock
    /// is set in the rain's own code rather than in a typeface that has nothing
    /// to do with it. Naming a typeface in `clockFont` replaces it.
    ///
    /// Built by `make clock-glyphs`; see Tools/ClockGlyphs.
    static let clockCodeFont = "clockcode_msdf"
    /// What that atlas holds, in the order it holds it.
    ///
    /// The last two are for a clock written *downward*, where the first two are
    /// wrong: a full stop sits on the baseline, which down a column puts it
    /// under the digit above rather than between two, and a colon's stacked
    /// dots are just more things in the stack. So `·` is the code's own centred
    /// dot and `︓` is the colon lying across the column — the same substitution
    /// Unicode's Vertical Forms block exists to make. See `verticalMark`.
    static let clockCodeCharacters = "0123456789:.·︓"
    static let clockCodeGrid = (columns: 4, rows: 4)

    // MARK: Glyphs from any font
    //
    // Not in the original, which only has the ten atlases it ships. With
    // `font=custom` the atlas is generated from an installed typeface instead.

    /// The picture the `image` and `mirror` effects show through the rain.
    ///
    /// Its own setting rather than the background picture's `url`, which the
    /// original uses for both. Sharing one meant choosing a picture for the
    /// effect silently changed the backdrop and the other way about. An
    /// original link saying `url=` is still honoured when this is unset, so a
    /// link from rezmason.github.io reads exactly as it did.
    var effectImagePath: String?

    /// Font family (`"Menlo"`) or a path to a font file. Only read when
    /// `font` is `custom`.
    var customFontName: String?
    /// The characters the rain is made of. Empty means the default alphabet.
    var customGlyphs = ""
    /// Build the atlas from the family's bold face, where it has one.
    ///
    /// Names a real face rather than emboldening a path — see
    /// `FontOutlines.boldFace`. A family with no bold quietly stays as it is.
    ///
    /// On by default. A regular weight at the size a column of rain gives a
    /// glyph is thin enough to disappear into the background at any distance,
    /// and the film's own code is heavy; bold is what makes a generated set sit
    /// in the rain rather than beside it.
    var glyphBold = true
    /// How much of its cell a generated glyph fills, as a multiple of the
    /// builder's own. Baked into the atlas, so two sizes are two atlases.
    var glyphLetterSize: Double = 1


    // MARK: Background picture
    //
    // Not in the original. The rain falls *over* a picture, rather than the
    // `image` effect's behaviour of revealing a picture only where rain is.

    /// "none" · "desktop" (the current wallpaper, app only — the sandboxed
    /// screensaver cannot read it) · "file" (uses `url`)
    var background = "none"
    /// How far the picture is darkened, 0 (untouched) to 1 (black).
    var backgroundDim: Double = 0.45
    /// How far the picture is blurred, 0 to 1.
    var backgroundBlur: Double = 0.25
    /// Take the rain's colours from the picture.
    var paletteFromBackground = false
    /// Multiplies the extracted saturation, for when a photo is too muted.
    var paletteSaturation: Double = 1.0

    // MARK: The screen itself
    //
    // Not in the original. Everything above describes what is *on* the screen;
    // this describes the screen it is being shown on — a cathode ray tube, with
    // a curved face, a raster of scanlines, phosphor that keeps glowing after
    // the beam has left, and mains hum in the brightness.
    //
    // ## Why almost none of the published CRT wisdom applies
    //
    // Nearly every CRT shader in the world exists to upscale a 240-line game to
    // a modern panel, and most of the advice that comes with them — integer
    // scaling, sharp-versus-soft pixel filters, one scanline per source line —
    // is about lining the output up with a source resolution. The rain has no
    // source resolution. It is drawn at whatever the display is, continuously.
    // So the scanline spacing here is a **setting in physical pixels**, not
    // something derived, and there is nothing to align to.
    //
    // Two things do carry over, and both are load-bearing:
    //
    // - The mask and the scanlines tile against **physical pixels**, never
    //   points. On a Retina display a "one pixel" stripe drawn in points covers
    //   two real pixels and the pattern beats against the panel's own grid.
    // - All of it happens in **linear light**. Multiplying by a mask in sRGB
    //   space is what makes CRT filters look muddy rather than dim; see the
    //   note above the picture blur, which makes the same argument at length.

    /// Film grain over the finished picture, 0 to 1. Off means no pass at all.
    var filmGrain: Double = 0
    /// How big a grain is, in screen pixels.
    var filmGrainSize: Double = 1.5

    /// Show the whole effect. Off means the pass is not even encoded.
    var crt = false
    /// Scales every part of the effect at once, for taste without ten edits.
    var crtStrength: Double = 1

    /// How far the face of the tube bulges, 0 (flat) to 1.
    var crtCurvature: Double = 0.3
    /// Scale the warped image back up until it covers every pixel.
    ///
    /// Warping shrinks the picture, which leaves black at the corners — a
    /// monitor standing in a dark room, and the more convincing of the two. The
    /// cost is that the rain no longer fills the screen and anything written
    /// near an edge bends away out of the frame, so the safe one is the default.
    var crtFillScreen = true
    /// How far the corners are rounded off, 0 to 1. Only visible when the image
    /// is not filling the screen.
    var crtCorner: Double = 0.15
    /// Darkening towards the edges, 0 to 1.
    var crtVignette: Double = 0.3
    /// How dark the surround is, where the image does not reach.
    var crtBezel: Double = 0.85

    /// Distance from one scanline to the next, in physical pixels.
    var crtScanlineSpacing: Double = 4
    /// How dark the gaps between scanlines go, 0 to 1.
    var crtScanlineStrength: Double = 0.55
    /// The scanlines and mask grow with a dive's zoom, painted on the rain, and
    /// hand back to their own size as the rain inside takes over.
    var crtRasterDive = false
    /// With that: how dark the lines get as they grow.
    var crtScanlineDiveStrength: Double = 1
    /// How far a bright line spills across its gap, 0 to 1.
    ///
    /// This one behaviour is most of the difference between a real tube and a
    /// picture of stripes laid over the image. A dim line sits thin inside its
    /// scanline and the gap above stays black; a bright one blooms across the
    /// gap until the scanlines all but disappear.
    var crtBeamBloom: Double = 0.5
    /// The tube on its side: the scanlines run down the screen, as on some of
    /// the film's monitors, and the mask, jitter, roll and static turn with them.
    var crtVertical = false
    /// Ribbed glass, 0 to 1: each scanline a little cylinder lens, drawing the
    /// picture in toward its middle with a glint along each ridge.
    var crtLens: Double = 0

    /// "none" · "aperture" · "slot" · "dot" — the phosphor layout.
    ///
    /// Aperture grille (Sony's Trinitron) is vertical stripes, and the only one
    /// of the three that survives a 1080p display. Slot is the staggered
    /// arrangement of a television, dot the triads of a PC monitor; both want
    /// 1440p at least, and 4K to look right.
    var crtMask = "none"
    /// One full red-green-blue group, in physical pixels.
    var crtMaskPitch: Double = 3
    /// How strongly the mask is applied, 0 to 1.
    var crtMaskStrength: Double = 0.5
    /// Gain applied after the mask, on top of its own compensation.
    var crtBrightness: Double = 1

    /// Seconds for the afterglow to fall to nothing. 0 turns it off.
    ///
    /// Real phosphor keeps emitting after the beam has moved on. Here that is a
    /// feedback loop: each frame keeps the brighter of the decayed previous
    /// frame and the new one. It suits this screensaver unusually well, since
    /// the rain's trails are already decay — the glow reads as the same physics
    /// one level further down.
    var crtAfterglow: Double = 0.6
    /// The glow's own colour, as "r,g,b" in 0…1. Empty takes the palette's.
    ///
    /// Old phosphor keeps its hue whatever the signal is, so a green glow under
    /// differently coloured rain is the more honest behaviour — but following
    /// the palette needs no maintenance when the palette changes, so that is
    /// what happens unless this is set.
    var crtAfterglowTint: MatrixColor?

    /// Brightness wobble, 0 to 1. Mains hum, roughly.
    var crtFlicker: Double = 0.12
    /// A soft bright band drifting down the screen, 0 to 1.
    ///
    /// What you see filming a CRT, when the camera's shutter and the tube's
    /// refresh disagree. Restful at a crawl and unbearable at speed, hence the
    /// narrow range, and off unless asked for.
    var crtRoll: Double = 0
    /// How fast that band travels, in screen heights per second.
    var crtRollSpeed: Double = 0.2

    // MARK: Faults in the signal
    //
    // All four off unless asked for. These are not what a working tube does —
    // they are what a tired one, or a poor cable, does to the picture on its
    // way in. Kept apart from the settings above for that reason.

    /// Snow on the face, 0 to 1.
    ///
    /// One control that changes shape as it rises, not just amount: low down it
    /// is an even grain sitting on the glass, and by the top it has gone sparse
    /// and bright, which is what a picture arriving through a weak signal
    /// actually looks like.
    var crtNoise: Double = 0
    /// How big one grain of it is, in screen pixels.
    ///
    /// A grain of one pixel is below what the eye resolves on a dense display,
    /// which is why the static used to wash out to nothing. The grain's cell is
    /// wider than it is tall — see `crtFragment` — so this is its height.
    var crtNoiseSize: Double = 2
    /// Losing horizontal sync: whole scanlines start late, 0 to 1.
    var crtJitter: Double = 0
    /// How tall a band of lines that start late together is, in pixels.
    ///
    /// Apart from the scanlines, so a fine fraying and coarse lines can be had
    /// at once. One frays every row on its own; higher tears in thicker strips.
    /// Two, as on the web.
    var crtJitterHeight: Double = 2
    /// The three guns landing in slightly different places, 0 to 1.
    ///
    /// Worth knowing before turning it up: the default palette is monochrome
    /// green, and splitting the channels of a green picture makes coloured
    /// fringes rather than the misconvergence it is imitating. It reads as
    /// intended on a palette that already has more than one colour in it.
    var crtRGBShift: Double = 0
    /// Light in the room falling on the glass, 0 to 1.
    ///
    /// What stops black from being black. Of everything here it is the least
    /// dramatic and probably does the most for believing the picture is behind
    /// glass rather than in it.
    var crtAmbient: Double = 0

    // MARK: Switching parts of it off
    //
    // Each of these silences a whole group without touching the settings inside
    // it, so a combination can be tried and taken back rather than dialled out
    // and dialled in again from memory.

    /// The shape of the tube: curvature, corners, vignette, surround.
    var crtTube = true
    /// Scanlines and the phosphor mask.
    var crtRaster = true
    /// Afterglow, flicker and the rolling bar.
    var crtPhosphor = true
    /// Static, jitter, colour fringing and room light.
    var crtFaults = true

    // MARK: Arriving and leaving
    //
    // The whole effect over time, as a multiplier on `crtStrength` — which is
    // already folded into every value the shader receives, so fading is a
    // matter of scaling one number rather than animating twenty.
    //
    // Timed from when the screensaver started. Set a fade in and the rain
    // begins sharp and gathers its tube around it; set a fade out and it begins
    // as a tube and clears into the Matrix; set both and it does the first and
    // then the second.

    /// Seconds spent arriving. 0 with a delay set means it simply appears.
    var crtFadeIn: Double = 0
    /// When that arrival begins, in seconds from the start.
    var crtFadeInAt: Double = 0
    /// Seconds spent leaving.
    var crtFadeOut: Double = 0
    /// When that departure begins, in seconds from the start.
    ///
    /// Both of these at 0 means no fading out at all, which is why a departure
    /// is off by default rather than being a departure that has already
    /// happened.
    var crtFadeOutAt: Double = 0

    /// Whether the effect ever comes and goes, rather than simply being on.
    var crtFades: Bool {
        crtFadeIn > 0 || crtFadeInAt > 0 || crtFadeOut > 0 || crtFadeOutAt > 0
    }

    /// How much of the effect is showing, `seconds` after the start.
    ///
    /// Lives here rather than in the renderer so that it can be checked without
    /// a GPU: it is the one piece of this feature that is pure arithmetic, and
    /// every interesting case of it is a moment in time rather than a picture.
    ///
    /// Smoothed rather than linear. A straight ramp has corners at both ends,
    /// and on something this slow the corners are the part you notice.
    func crtFade(at seconds: Double) -> Double {
        func ease(_ t: Double) -> Double {
            let x = max(0, min(1, t))
            return x * x * (3 - 2 * x)
        }

        var showing = 1.0
        if crtFadeIn > 0 || crtFadeInAt > 0 {
            showing = seconds <= crtFadeInAt ? 0
                : (crtFadeIn > 0 ? ease((seconds - crtFadeInAt) / crtFadeIn) : 1)
        }
        if crtFadeOut > 0 || crtFadeOutAt > 0 {
            let leaving = seconds <= crtFadeOutAt ? 1
                : (crtFadeOut > 0 ? 1 - ease((seconds - crtFadeOutAt) / crtFadeOut) : 0)
            // The lesser of the two, so an overlap reads as the effect never
            // quite arriving rather than as one envelope ignoring the other.
            showing = min(showing, leaving)
        }
        return showing
    }

    /// The masks, in the order the settings window offers them.
    static let crtMasks = ["none", "aperture", "slot", "dot"]

    // MARK: Effect inputs
    /// Alternating stripe colours for the "stripes" effect.
    var stripeColors: [MatrixColor] = []
    /// Image for the "image" effect. In the original this is a URL; here it
    /// is a local file path, since the screensaver runs offline.
    var backgroundImagePath: String?
    /// Webcam input. Always false here — a screensaver cannot ask for camera
    /// permission. Kept so pasted configs don't fail to parse.
    var useCamera = false

    // MARK: Resolved from the font table (not user-settable)
    var glyphMSDF = "matrixcode_msdf"
    var glintMSDF: String?
    var glyphSequenceLength: Int = 57
    var glyphTextureGridColumns: Int = 8
    var glyphTextureGridRows: Int = 8
    var baseTextureName: String?
    var glintTextureName: String?
    var hasBaseTexture: Bool { baseTextureName != nil }
    var hasGlintTexture: Bool { glintTextureName != nil }

    // MARK: Unused
    // Present in the original's parameter surface but with no effect. Kept so
    // that pasting a full URL never silently drops something a user typed.
    /// Parsed but never read by any shader in the original.
    var glyphIntensity: Double = 1
    /// Looping-video export mode; not meaningful in a screensaver.
    var loops = false
    /// Looking Glass holographic display; out of scope (needs the hardware).
    var useHoloplay = false
    var testFix: String?
}
