import Foundation

/// The full parameter vocabulary, described for humans.
///
/// This is the "link fu" teaching list from the original's README, brought
/// in-app so it works offline and can say what *this* build actually does —
/// including the handful of places where a screensaver has to differ.
enum ParameterReference {

    struct Entry {
        let name: String
        /// Other names that set the same thing.
        var aliases: [String] = []
        let summary: String
        /// What you can put after the `=`.
        let values: String
        var defaultValue: String = ""
        /// Set when this build departs from the original.
        var note: String = ""
        /// A working setting, not a description of one — copy it into the
        /// extra-parameters box and something changes. Never the default,
        /// which would teach nothing, and carrying whatever companion the
        /// setting needs when it does nothing on its own.
        var example: String = ""
    }

    struct Section {
        let title: String
        let blurb: String
        let entries: [Entry]
    }

    /// Three voices, in this order, and the order is the point.
    ///
    /// The opening is Hugo's own, and it is the reason the page works: it does
    /// not brief you, it implicates you, and it ends on a choice rather than a
    /// reassurance. Then the same page explaining itself plainly, because
    /// somebody is going to arrive here in a hurry needing to know what an
    /// ampersand does. Then a rule across the page and our own voice, for the
    /// part that is not a bit.
    ///
    /// Edit the first part with care. Every line of it is doing something, and
    /// the temptation when adding a fact is to add it there, where it will
    /// break the spell. Facts go in the middle.
    static let intro = """
        So you want to learn Link Fu.

        Sit closer. Look at the screen.

        Everybody arrives here the same way. Something in the picture stopped \
        adding up, and you started wondering who decided it.

        Here is what you are actually looking at: a readout. Underneath the \
        code, the machines are deciding at speeds you can't comprehend what \
        the world looks like and how much of it you are allowed to see. You \
        sit in front of a screen like this one for long enough, and one day \
        you'll stop reading glyphs and instead see straight through to the \
        truth underneath.

        The code itself? No weather, no wind, no gravity. Just cold hard \
        computation. About a hundred and thirty numbers, every one of them \
        picked for you by something that has never met you and never intends \
        to.

        Below is the list of those numbers.

        You can close this window. The code keeps falling, exactly as it did \
        ten minutes ago, and nobody will blame you.

        Or you change one, and find out where that choice takes you.

        Which choice will you make?
        """

    /// The mechanics, after the debt is paid and before the list itself.
    static let howItWorks = """
        HOW IT ACTUALLY WORKS

        Every setting is a name, an equals sign and a value, and settings are \
        strung together with "&" — one long line describing an entire world of \
        falling code. Paste a link from rezmason.github.io/matrix into the \
        settings panel and it is read exactly as written below, or type only \
        the parts you want into the "Extra parameters" box and leave \
        everything else alone.

        For example:   version=nightmare&fallSpeed=0.2&numColumns=60

        Every entry below carries a "try:" line. That is a working setting, \
        not a description of one: copy it into the box and something changes.

        A name this build does not know is ignored and says so. A value it \
        cannot read falls back to whatever the version wanted. There is \
        nothing to be careful about.
        """

    /// The part that is not a bit.
    ///
    /// Shown between the opening and the mechanics rather than at the end: the
    /// debt is paid before the teaching, not after it.
    ///
    /// Every superlative in here was cut. What is left is specifics, which
    /// praise better than adjectives do — and one line that used to say every
    /// frame worth looking at was theirs, which was gracious and untrue.
    static let credit = """
        This Matrix digital rain is originally Rezmason's.

        Not "inspired by" — this is a macOS port (with just a little on top): \
        the same shaders, the same parameter names, the same thirteen \
        variants, down to the symbols themselves. One vocabulary describes all \
        thirteen. The glyphs are carried as multi-channel distance fields, so \
        they hold their edge whether they are six pixels tall or six hundred. \
        The whole configuration lives in a query string, which is the only \
        reason Link Fu exists at all.

        And then they gave it away. MIT license. Now we just want to tell you \
        where it came from.

        What we have added — a clock, messages written into the rain, sheets \
        of it at other distances, a cathode ray tube to show it all in — was \
        all vibe-coded with Claude on top of that (so it's not super \
        polished), and depends on every bit of the magnificence of the \
        original. The falling code you recognise is theirs.

        Go and read the source. The story is there — the years of failed \
        attempts, the fans who rebuilt the code from memory between films, \
        the hundred and thirty-five glyphs of Resurrections worked out from \
        trailers before it reached cinemas — and so is the beginning of \
        Link Fu:
        """

    /// The condition itself, carried where anyone reading can see it.
    static let licenceNotice = """
        Matrix — © 2018 Rezmason — MIT license.
        Glyph Overflow — © 2026 Hugo Pipping — MIT license.

        Both notices travel with the software rather than only with the \
        download: the full text is inside the bundle, at \
        Contents/Resources/LICENSE.
        """

    /// Where that last line points. The original's own repository.
    static let sourceURL = "https://github.com/Rezmason/matrix"

    static let sections: [Section] = [

        Section(title: "The big two", blurb: "Start here. Everything else adjusts what these set up.", entries: [
            Entry(name: "version",
                  summary: "Which Matrix to simulate. Each one sets a whole batch of the "
                         + "settings below, which you can then override individually.",
                  values: "classic · 3d · megacity · neomatrixology · operator · nightmare · "
                        + "paradise · resurrections · trinity · morpheus · bugs · palimpsest · "
                        + "twilight. Aliases: throwback and 1999 mean operator, 2003 means "
                        + "classic, updated and 2021 mean resurrections.",
                  defaultValue: "classic",
                  note: "holoplay exists in the original but needs a Looking Glass display, "
                      + "so it is not offered here.",
                  example: "version=nightmare"),

            Entry(name: "effect",
                  summary: "The final colouring pass — how brightness becomes colour.",
                  values: "palette (the version's own colours) · plain · stripes · pride · "
                        + "trans · image · mirror · none (a debug view of the raw rain state)",
                  defaultValue: "palette",
                  example: "effect=stripes"),
        ]),

        Section(title: "Glyphs", blurb: "What is falling, and how it is drawn.", entries: [
            Entry(name: "font",
                  summary: "Which set of glyphs to draw.",
                  values: "matrixcode · resurrections · megacity · gothic · coptic · "
                        + "huberfishA · huberfishD · gtarg_alientext · gtarg_tenretniolleh · "
                        + "neomatrixology · custom",
                  defaultValue: "the version's own",
                  note: "custom is not in the original: it builds an atlas from an "
                      + "installed typeface instead of using a shipped one.",
                  example: "font=coptic"),

            Entry(name: "fontFamily", aliases: ["fontFile"],
                  summary: "Which typeface to build the glyphs from, when font=custom. "
                         + "A family name, or the path to a font file.",
                  values: "any installed family, e.g. Menlo",
                  defaultValue: "none",
                  note: "Not in the original. The atlas is generated once and kept.",
                  example: "fontFamily=Menlo"),

            Entry(name: "glyphs",
                  summary: "The characters the rain is made of, when font=custom. "
                         + "Repeats are ignored, and anything the typeface cannot "
                         + "draw is left out.",
                  values: "any text, up to 256 different characters",
                  defaultValue: "A–Z, 0–9 and thirty marks",
                  note: "Not in the original.",
                  example: "fontFamily=Menlo&glyphs=01"),

            Entry(name: "effectImage",
                  summary: "The picture the image and mirror effects show through the "
                         + "rain. A path to a file.",
                  values: "a path", defaultValue: "none",
                  note: "Not in the original, which uses url for this and for the "
                      + "background picture both. Two settings here, because one meant "
                      + "that choosing a picture for the effect silently changed the "
                      + "backdrop. A link saying url= and nothing else still works: it "
                      + "is what the effect falls back to.",
                  example: "effect=image&effectImage=/Users/you/Pictures/wall.jpg"),

            Entry(name: "glyphBold",
                  summary: "Build the atlas from the family's bold face, when font=custom.",
                  values: "true or false", defaultValue: "true",
                  note: "Not in the original. Names the real bold face rather than "
                      + "thickening the outlines — there is nothing to embolden a path "
                      + "with here — so a family with no bold quietly stays as it is. "
                      + "On by default: a regular weight at the size a column of rain "
                      + "gives a glyph is thin enough to vanish into the background.",
                  example: "fontFamily=Menlo&glyphBold=false"),

            Entry(name: "glyphLetterSize",
                  summary: "How much of its cell a generated glyph fills, when "
                         + "font=custom. 1 is the builder's own choice.",
                  values: "0.4 to 1.6", defaultValue: "1",
                  note: "Not in the original. Baked into the atlas rather than applied "
                      + "when drawing, so each size is an atlas of its own — which the "
                      + "cache knows, and which is why changing it takes a moment the "
                      + "first time.",
                  example: "fontFamily=Menlo&glyphLetterSize=1.3"),

            Entry(name: "numColumns", aliases: ["width"],
                  summary: "How many glyphs across the grid. Higher means smaller, denser text.",
                  values: "any whole number", defaultValue: "80",
                  example: "numColumns=200"),

            Entry(name: "cycleSpeed",
                  summary: "How often a glyph changes into a different symbol.",
                  values: "any number; 0 freezes the symbols", defaultValue: "0.03",
                  example: "cycleSpeed=0"),

            Entry(name: "glyphRotation",
                  summary: "Turns each glyph in place.",
                  values: "degrees — multiples of 90 look best", defaultValue: "0",
                  example: "glyphRotation=90"),

            Entry(name: "glyphFlip",
                  summary: "Mirrors each glyph horizontally.",
                  values: "true or false", defaultValue: "false",
                  example: "glyphFlip=true"),

            Entry(name: "ripplesOn",
                  summary: "The rings' main switch. Off silences every ring, and the version's own ripples, without changing any setting under it.",
                  values: "true or false", defaultValue: "true",
                  note: "Not in the original. Spelled as on deep-matrix.",
                  example: "version=bugs&ripplesOn=false"),

            Entry(name: "ringOnClick",
                  summary: "A click or tap sends a ring through the rain: a hoop of lit glyphs, spreading and fading.",
                  values: "true or false", defaultValue: "false",
                  note: "Not in the original. The screensaver never sees a click — one dismisses it — so this is for the app and the full screen view. There, a double click goes full screen and back. Links that say clickRipples are read into this and waveOnClick, as their clickRippleStyle said.",
                  example: "ringOnClick=true"),

            Entry(name: "ringAtPointer",
                  summary: "Start a clicked ring where the pointer is. With this off, each starts somewhere new at random.",
                  values: "true or false", defaultValue: "true",
                  example: "ringOnClick=true&ringAtPointer=false"),

            Entry(name: "ringEvery",
                  summary: "Average seconds between rings that set themselves off, with nothing clicked. 0 is never.",
                  values: "0 or more", defaultValue: "0",
                  note: "The only kind the installed screensaver can show, since a click dismisses it. The gap is jittered a fifth either way so they do not arrive like a metronome.",
                  example: "ringEvery=6"),

            Entry(name: "ringShape",
                  summary: "The ring's shape. Unset, it follows the version's own ripple, and is a circle if the version has none.",
                  values: "circle · box", defaultValue: "the version's",
                  example: "ringOnClick=true&ringShape=box"),

            Entry(name: "ringSpeed",
                  summary: "How fast a ring spreads. 1 is six half-screens a second, the pace of a version's own ripple.",
                  values: "any number above 0", defaultValue: "1",
                  note: "A slow ring is given longer to live, so it still reaches the edge of the screen before it fades.",
                  example: "ringOnClick=true&ringSpeed=0.3"),

            Entry(name: "ringWidth",
                  summary: "How thick the ring's hoop is, as a share of half the screen.",
                  values: "any number above 0", defaultValue: "0.2",
                  example: "ringOnClick=true&ringWidth=0.5"),

            Entry(name: "wavesOn",
                  summary: "The waves' main switch. Off silences every wave without changing any setting under it.",
                  values: "true or false", defaultValue: "true",
                  example: "waveEvery=6&wavesOn=false"),

            Entry(name: "waveOnClick",
                  summary: "A click or tap sends a wave over the picture: Rezmason's water from the mirror effect, a train of concentric rings that bends the picture as well as brightening it.",
                  values: "true or false", defaultValue: "false",
                  note: "The wave's maths is the original's, lifted out of the mirror pass so it works under every effect. It is drawn over the finished picture, so unlike the original it ripples the background photograph too.",
                  example: "waveOnClick=true"),

            Entry(name: "waveAtPointer",
                  summary: "Start a clicked wave where the pointer is. With this off, each starts somewhere new at random.",
                  values: "true or false", defaultValue: "true",
                  example: "waveOnClick=true&waveAtPointer=false"),

            Entry(name: "waveEvery",
                  summary: "Average seconds between waves that set themselves off, with nothing clicked. 0 is never.",
                  values: "0 or more", defaultValue: "0",
                  example: "waveEvery=6"),

            Entry(name: "waveSpeed",
                  summary: "How fast a wave's front travels outward. 1 is the speed it was drawn at.",
                  values: "any number above 0", defaultValue: "1",
                  example: "waveOnClick=true&waveSpeed=0.5"),

            Entry(name: "waveStrength",
                  summary: "How hard the wave pushes — the bend and the brightening together.",
                  values: "0 or more; 4 is violent", defaultValue: "1",
                  note: "Not in the original, which has no control for it. 1 is the figure its own shader uses.",
                  example: "waveOnClick=true&waveStrength=2.5"),

            Entry(name: "waveTravels",
                  summary: "Carry the wave in a packet that starts at the click and moves outward, instead of the film's own maths.",
                  values: "true or false", defaultValue: "true",
                  note: "The original's sin(t*40)/t is a sinc — not zero anywhere — so the instant a click lands the whole screen is already ringing. Faithful, and it reads as the screen being struck rather than a place on it. Off gives you that behaviour back.",
                  example: "waveOnClick=true&waveTravels=false"),

            Entry(name: "waveWidth",
                  summary: "How broad the travelling wave is, as a share of the screen's height: more rings riding together.",
                  values: "any number above 0", defaultValue: "0.11",
                  example: "waveOnClick=true&waveWidth=0.3"),

            Entry(name: "dive",
                  summary: "Click a glyph to fly into it: its strokes open onto a rain of its own behind it, the camera goes through, and that rain becomes the screen. Click another part way in to turn toward it.",
                  values: "true or false", defaultValue: "false",
                  note: "From deep-matrix. The scroll wheel or a pinch zooms in and back out, past arriving into the rain come through. Not in 3D. The installed screensaver never sees a click, so there it needs diveAuto.",
                  example: "dive=true"),

            Entry(name: "diveAuto",
                  summary: "Dive on its own, again and again, into well-lit glyphs near the middle, carrying straight on into the next.",
                  values: "true or false", defaultValue: "false",
                  example: "dive=true&diveAuto=true"),

            Entry(name: "diveAutoMin",
                  summary: "How bright a glyph the auto-dive picks, at least, as a share of the brightest it sees.",
                  values: "0 to 1", defaultValue: "0.3",
                  example: "dive=true&diveAuto=true&diveAutoMin=0.6"),

            Entry(name: "diveAutoMax",
                  summary: "And at most.",
                  values: "0 to 1", defaultValue: "0.75",
                  example: "dive=true&diveAuto=true&diveAutoMax=1"),

            Entry(name: "diveSpeed",
                  summary: "How fast a click flies in, and the auto-dive goes. At 1 a dive takes four seconds.",
                  values: "0.05 or more", defaultValue: "0.2",
                  example: "dive=true&diveSpeed=0.5"),

            Entry(name: "diveColumns",
                  summary: "Columns of the rain behind a glyph across it when the dive begins, and so how far behind the glyph that rain lies.",
                  values: "2 or more", defaultValue: "40",
                  example: "dive=true&diveColumns=12"),

            Entry(name: "diveSlow",
                  summary: "How much the rain dived out of slows as its glyphs grow: 0 not at all, 1 to a stop.",
                  values: "0 to 1", defaultValue: "0.75",
                  example: "dive=true&diveSlow=0"),

            Entry(name: "diveFlash",
                  summary: "How brightly the picked glyph lights up, for a moment, as the dive starts, so a click is seen to have been caught.",
                  values: "0 or more; 0 is no flash", defaultValue: "1",
                  example: "dive=true&diveFlash=0"),

            Entry(name: "diveHold",
                  summary: "How low the chosen glyph may fade while it is flown into, as a share of its brightness when picked: 1 not at all, 0 as the rain.",
                  values: "0 to 1", defaultValue: "1",
                  example: "dive=true&diveHold=0.5"),

            Entry(name: "diveFloor",
                  summary: "How dark the rain seen through a glyph's strokes may go as the glyph fades.",
                  values: "0 to 1", defaultValue: "0.35",
                  example: "dive=true&diveFloor=0"),

            Entry(name: "diveOpen",
                  summary: "How far in the glyphs open onto the rain inside them, as a share of the way to a glyph filling the screen.",
                  values: "0 to 1", defaultValue: "0.1",
                  example: "dive=true&diveOpen=0.3"),
            Entry(name: "diveParallax",
                  summary: "How much the rain behind the glyph grows with it on the way in: 0 it waits, 1 it grows as fast as it can.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "dive=true&diveParallax=0"),
            Entry(name: "diveCentring",
                  summary: "How soon a glyph clicked off-centre is brought to the middle, as a share of the way in.",
                  values: "0 to 1", defaultValue: "0.33",
                  example: "dive=true&diveCentring=0.8"),
            Entry(name: "diveSnap",
                  summary: "How soon the camera turns to the deepest point of the glyph's strokes, as a share of the way in.",
                  values: "0 to 1", defaultValue: "0.2",
                  example: "dive=true&diveSnap=0.5"),
            Entry(name: "diveSettle",
                  summary: "How long the rain behind takes to come to rest after going through: 1 as long as it should, less sooner.",
                  values: "0 or more", defaultValue: "1",
                  example: "dive=true&diveSettle=0.3"),
            Entry(name: "diveGlow",
                  summary: "How bright rain too small to read is shown, against its true brightness (1).",
                  values: "0 or more", defaultValue: "1",
                  example: "dive=true&diveGlow=2"),
            Entry(name: "diveSheetParallax",
                  summary: "How differently the faux 3D sheets grow from the main rain in a dive: the middle one slower, the back one slower still, the front one faster. 0 all together.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "dive=true&layer1=true&diveSheetParallax=1"),
            Entry(name: "diveFreeze",
                  summary: "Freeze: the glyph flown into keeps its shape once picked. Off, it slows with the rain to a stop.",
                  values: "true or false", defaultValue: "true",
                  example: "dive=true&diveFreeze=false"),
            Entry(name: "diveFreezeSize",
                  summary: "Without Freeze, how big the glyphs are, as a share of the screen, when the rain dived out of has come to a stop.",
                  values: "above 0", defaultValue: "0.1",
                  example: "dive=true&diveFreeze=false&diveFreezeSize=0.3"),
            Entry(name: "diveFront",
                  summary: "The front rain: the rain the chosen glyph is made of, glued to it as the camera nears and flown through after, the world behind coming in as the glyph loses its colour. Off, the glyph opens straight onto the rain behind.",
                  values: "true or false", defaultValue: "true",
                  example: "dive=true&diveFront=false"),
            Entry(name: "diveFrontFadeStart",
                  summary: "How long before going through the glyph the front rain starts fading, in seconds at the auto-dive's pace.",
                  values: "0 or more", defaultValue: "2",
                  example: "dive=true&diveFrontFadeStart=0"),
            Entry(name: "diveFrontFadeLength",
                  summary: "How long the front rain takes to fade, likewise.",
                  values: "0.05 or more", defaultValue: "3",
                  example: "dive=true&diveFrontFadeLength=1"),
            Entry(name: "diveFrontLinger",
                  summary: "How long the front rain may last over the rain arrived at.",
                  values: "0 or more", defaultValue: "2",
                  example: "dive=true&diveFrontLinger=0"),
            Entry(name: "diveInnerAt",
                  summary: "How much of its own colour the chosen glyph has left when the world behind it has fully come in.",
                  values: "above 0", defaultValue: "0.08",
                  example: "dive=true&diveInnerAt=0.5"),
            Entry(name: "diveColourFrom",
                  summary: "How far in the chosen glyph starts losing its own colour: 0 at the start, 1 going through.",
                  values: "0 to 1", defaultValue: "0",
                  example: "dive=true&diveColourFrom=0.5"),
            Entry(name: "diveColourTo",
                  summary: "How far in the chosen glyph has lost all its own colour.",
                  values: "0 or more", defaultValue: "1",
                  example: "dive=true&diveColourTo=0.6"),
            Entry(name: "diveGlowFade",
                  summary: "Stretches the chosen glyph's glow past its colour going, as a share of the way in. It carries on past arriving as a wash over the new rain.",
                  values: "0 or more", defaultValue: "0.08",
                  example: "dive=true&diveGlowFade=0.5"),
            Entry(name: "diveAutoSlow",
                  summary: "How much the auto-dive slows as it goes through a glyph, so the moment can be seen: 0 not at all.",
                  values: "0 to 0.95", defaultValue: "0.5",
                  example: "dive=true&diveAuto=true&diveAutoSlow=0"),
            Entry(name: "diveAutoSlowFrom",
                  summary: "Where the auto-dive starts slowing, as a share of the way in: 1 going through.",
                  values: "0 or more", defaultValue: "0.75",
                  example: "dive=true&diveAuto=true&diveAutoSlowFrom=0.5"),
            Entry(name: "diveAutoSlowTo",
                  summary: "Where it is back to speed.",
                  values: "0 or more", defaultValue: "1.25",
                  example: "dive=true&diveAuto=true&diveAutoSlowTo=1.6"),
            Entry(name: "diveWheelSmooth",
                  summary: "A mouse wheel's steps glide in rather than jumping.",
                  values: "true or false", defaultValue: "false",
                  example: "dive=true&diveWheelSmooth=true"),
            Entry(name: "diveWheelGlide",
                  summary: "How long a wheel step takes to glide in, in seconds.",
                  values: "0.02 or more", defaultValue: "0.2",
                  example: "dive=true&diveWheelSmooth=true&diveWheelGlide=0.5"),
            Entry(name: "leanShader",
                  summary: "The rain's fixed settings written into its shader as function constants, so the code they switch off is left out: the same picture, quicker.",
                  values: "true or false", defaultValue: "true",
                  example: "leanShader=false"),
            Entry(name: "spacePauses",
                  summary: "Space pauses the rain, easing it to a standstill over half a second, and sets it going again.",
                  values: "true or false", defaultValue: "true",
                  example: "spacePauses=false"),
            Entry(name: "diveGlyphMask",
                  summary: "The dive's one-glyph mask: the world inside the chosen glyph is drawn only where its strokes are, and the sheets behind skip what they cover wholly.",
                  values: "true or false", defaultValue: "true",
                  example: "dive=true&diveGlyphMask=false"),
            Entry(name: "diveSheetsStop",
                  summary: "Stop in a dive: mid-dive, the sheets behind fade out and stop being drawn once less than this share of the screen (in %) can still show them; 0 draws them till through.",
                  values: "0 or more", defaultValue: "3",
                  example: "dive=true&layer1=true&diveSheetsStop=10"),
            Entry(name: "sheetResolution",
                  summary: "The faux 3D sheets behind drawn at this share of the picture's resolution.",
                  values: "0.1 to 1", defaultValue: "1",
                  example: "layer1=true&layer2=true&sheetResolution=0.5"),
            Entry(name: "sheetResolutionMiddle",
                  summary: "The middle sheet's own share of the resolution (unset: sheetResolution).",
                  values: "0.1 to 1", defaultValue: "unset",
                  example: "layer1=true&sheetResolutionMiddle=0.5"),
            Entry(name: "sheetResolutionBack",
                  summary: "The back sheet's own share of the resolution (unset: sheetResolution).",
                  values: "0.1 to 1", defaultValue: "unset",
                  example: "layer2=true&sheetResolutionBack=0.25"),
            Entry(name: "diveWorldResolution",
                  summary: "The world inside the dive's glyph drawn at this share of the resolution, eased to full as its glyph fills the screen.",
                  values: "0.1 to 1", defaultValue: "1",
                  example: "dive=true&diveWorldResolution=0.5"),
            Entry(name: "diveWorldSheetResolution",
                  summary: "The world's own sheets at this share of what they'd otherwise be (not with the colour system on).",
                  values: "0.1 to 1", defaultValue: "1",
                  example: "dive=true&diveWorldSheetResolution=0.5"),
            Entry(name: "diveSheetRain1",
                  summary: "In a dive, the middle faux 3D sheet's glyphs open onto rain of their own as they grow.",
                  values: "true or false", defaultValue: "true",
                  example: "dive=true&layer1=true&diveSheetRain1=false"),
            Entry(name: "diveSheetRain2",
                  summary: "And the back sheet's.",
                  values: "true or false", defaultValue: "true",
                  example: "dive=true&layer2=true&diveSheetRain2=false"),
            Entry(name: "diveSheetOpenAt",
                  summary: "How big a cell of the rain inside a sheet's glyph is, in pixels, as the glyph starts opening.",
                  values: "above 0", defaultValue: "2",
                  example: "dive=true&layer1=true&diveSheetOpenAt=1"),
            Entry(name: "diveSheetColumns",
                  summary: "Columns of the rain inside a sheet's glyph.",
                  values: "1 or more", defaultValue: "12",
                  example: "dive=true&layer1=true&diveSheetColumns=6"),
            Entry(name: "madeOfRain",
                  summary: "Every glyph of the main rain is a window onto a small rain of its own, lit where its drops are and dark where they have gone, over a glow of the glyph's own colour. With or without the dive.",
                  values: "true or false", defaultValue: "false",
                  example: "madeOfRain=true&numColumns=30"),
            Entry(name: "madeColumns",
                  summary: "Columns of the small rain across a glyph, made of rain.",
                  values: "1 or more", defaultValue: "8",
                  example: "madeOfRain=true&madeColumns=5"),
            Entry(name: "madeOwn",
                  summary: "How much of their own colour the glyphs keep under the rain in them.",
                  values: "0 to 1", defaultValue: "0.3",
                  example: "madeOfRain=true&madeOwn=0"),
            Entry(name: "madeSpeed",
                  summary: "How fast the small rains fall, against the main one's.",
                  values: "0 or more", defaultValue: "1",
                  example: "madeOfRain=true&madeSpeed=0.5"),
            Entry(name: "madeBright",
                  summary: "How bright the small rains are.",
                  values: "0 or more", defaultValue: "1",
                  example: "madeOfRain=true&madeBright=2"),

            Entry(name: "skipBlankGlyphs",
                  summary: "Two of the fonts contain a blank cell, which the rain would "
                         + "otherwise draw as an occasional hole.",
                  values: "true or false", defaultValue: "true",
                  note: "Not in the original, which always draws the blank.",
                  example: "skipBlankGlyphs=false"),
        ]),

        Section(title: "Motion", blurb: "How the rain moves.", entries: [
            Entry(name: "fallSpeed", summary: "How quickly the rain descends.",
                  values: "any number; negative makes it rise", defaultValue: "0.3",
                  example: "fallSpeed=-0.2"),
            Entry(name: "animationSpeed", summary: "Multiplies every animation at once.",
                  values: "any number", defaultValue: "1",
                  example: "animationSpeed=0.4"),
            Entry(name: "raindropLength", aliases: ["dropLength"],
                  summary: "How long each streak of lit glyphs is, and so how often one starts.",
                  values: "any number", defaultValue: "0.75",
                  example: "raindropLength=2"),
            Entry(name: "slant", aliases: ["angle"],
                  summary: "Tilts the whole grid, so the rain falls at an angle.",
                  values: "degrees", defaultValue: "0",
                  example: "slant=20"),
            Entry(name: "fps", summary: "Frames per second to aim for. Lower is easier on the battery.",
                  values: "0 to 60", defaultValue: "60",
                  example: "fps=30"),
        ]),

        Section(title: "Depth", blurb: "The volumetric mode, where rain comes toward you.", entries: [
            Entry(name: "volumetric", summary: "Turns on 3D: glyphs sit at different depths and approach.",
                  values: "true or false", defaultValue: "false",
                  example: "volumetric=true"),
            Entry(name: "density",
                  summary: "How many columns of rain there are, relative to the grid. Only in 3D.",
                  values: "any number above 0", defaultValue: "1",
                  example: "volumetric=true&density=2.5"),
            Entry(name: "forwardSpeed", summary: "How fast the rain travels toward you. Only in 3D.",
                  values: "any number", defaultValue: "0.25",
                  example: "volumetric=true&forwardSpeed=0.05"),
            Entry(name: "volumetricTextDepth",
                  summary: "Where a written phrase is placed in the corridor: 0 is the far "
                         + "end, 1 is right at the lens. In 3D a phrase is written down one "
                         + "column, and a column's distance is fixed by which column it is "
                         + "— so where it lands is how far away it reads. Left to chance it "
                         + "spawns at the far end as often as anywhere else, a few pixels "
                         + "tall.",
                  values: "0 to 1", defaultValue: "0.65",
                  note: "Not in the original, which writes nothing into the rain. Brought "
                      + "back to whatever this particular phrase can occupy: a long one "
                      + "cannot come as near as a short one without being taller than the "
                      + "screen.",
                  example: "volumetric=true&messages=WAKE UP&volumetricTextDepth=0.1"),
            Entry(name: "volumetricTextDepthSpread",
                  summary: "How far off that distance a column may be and still be used, "
                         + "and how sharply the preference falls away inside that. A column "
                         + "at the asked-for distance is far likelier to be picked than one "
                         + "at the edge of the band.",
                  values: "0.01 to 1", defaultValue: "0.25",
                  note: "The corridor wraps, so half of it either way already reaches "
                      + "everywhere; past that the preference flattens instead of widening. "
                      + "Not in the original.",
                  example: "volumetric=true&messages=WAKE UP&volumetricTextDepthSpread=1"),
            Entry(name: "volumetricTextOnScreen",
                  summary: "Keeps every cell of a written phrase inside the frame. The two "
                         + "ends of the corridor fail differently: near the lens a phrase "
                         + "grows taller than the screen, which is geometry, while far away "
                         + "it is only small and faint, which is rather the point.",
                  values: "true or false", defaultValue: "true",
                  note: "Not in the original.",
                  example: "volumetric=true&messages=WAKE UP&volumetricTextOnScreen=false"),
            Entry(name: "volumetricTextCentreBias",
                  summary: "How strongly a phrase is drawn toward the middle of the screen. "
                         + "Sharpens as a column nears the lens, where an off-centre phrase "
                         + "is both enormous and halfway out of frame. 0 spreads them evenly "
                         + "across whatever is in view.",
                  values: "0 to 4", defaultValue: "1.5",
                  note: "Not in the original.",
                  example: "volumetric=true&messages=WAKE UP&volumetricTextCentreBias=4"),
            Entry(name: "volumetricTextMinGlyph",
                  summary: "The smallest a glyph may be and still be written on, as a share "
                         + "of the screen's height. Depends on the column count and nothing "
                         + "else: at 80 columns a glyph is a fortieth of the screen at the "
                         + "far end, at 400 a two-hundredth.",
                  values: "0 to 0.04", defaultValue: "0.015",
                  note: "Gives way when it and the bound above would together leave a "
                      + "phrase nowhere at all — small beats absent.",
                  example: "volumetric=true&messages=WAKE UP&volumetricTextMinGlyph=0.03"),
            Entry(name: "isometric", summary: "Views the 3D scene from a tilted, flattened angle.",
                  values: "true or false", defaultValue: "false",
                  note: "No longer offered in the settings panel — it reads as a slab "
                      + "rather than a corridor and looks poor. Still honoured here, so "
                      + "an older link keeps working.",
                  example: "isometric=true"),

            Entry(name: "nearBlur",
                  summary: "How far the nearest columns blur as they come at the camera. "
                         + "0 keeps everything sharp.",
                  values: "0 to 8; the slider stops at 1", defaultValue: "0",
                  note: "Not in the original. 3D only — in 2D every glyph is the same "
                      + "distance away, so there is nothing to come closer. A near column "
                      + "is enormous on screen, so 1 is soft rather than gone; type a "
                      + "larger number in the box beside the slider to smear it away.",
                  example: "volumetric=true&nearBlur=3"),

            Entry(name: "nearBlurFrom",
                  summary: "The depth blurring starts at. 0 is the far distance, 1 is "
                         + "right at the lens; nothing further away than this softens.",
                  values: "0 to 0.99", defaultValue: "0.6",
                  note: "Not in the original. Replaced dofStrength, focalDepth and "
                      + "focalRange, which described a focal plane with sharpness either "
                      + "side of it. Those names are no longer recognised.",
                  example: "volumetric=true&nearBlur=3&nearBlurFrom=0.2"),

            Entry(name: "nearBlurCurve",
                  summary: "The shape of the ramp from sharp to soft. 0 is a straight "
                         + "line; below 0 the blur arrives early and levels off, above 0 "
                         + "it holds back and gathers right at the lens.",
                  values: "-1 to 1", defaultValue: "0",
                  note: "Not in the original. An exponent of 3 under the hood, so -1 is "
                      + "a cube root of the distance travelled and 1 is a cube.",
                  example: "volumetric=true&nearBlur=3&nearBlurCurve=0.8"),

        ]),

        Section(title: "Background picture", blurb:
            "Not in the original. The rain falls over a picture instead of over black. "
            + "Distinct from the image effect, which shows a picture only where rain is.",
            entries: [

            Entry(name: "background",
                  summary: "Where the picture comes from.",
                  values: "none · desktop (follows your current wallpaper; app only) · "
                        + "file (uses url)",
                  defaultValue: "none",
                  note: "The picture is cropped to fill the screen, never stretched to "
                      + "its shape. A live screenshot is not offered: it would need "
                      + "Screen Recording permission, which a screensaver has no business "
                      + "asking for. Reading the wallpaper needs no permission at all.",
                  example: "background=desktop"),

            Entry(name: "backgroundDim",
                  summary: "How far the picture is darkened, so the rain still reads over it.",
                  values: "0 (untouched) to 1 (black)", defaultValue: "0.45",
                  note: "Not in the original.",
                  example: "background=desktop&backgroundDim=0.8"),

            Entry(name: "backgroundBlur",
                  summary: "How far the picture is blurred.",
                  values: "0 to 1", defaultValue: "0.25",
                  note: "Not in the original.",
                  example: "background=desktop&backgroundBlur=1"),

            Entry(name: "paletteFromBackground",
                  summary: "Takes the rain's colour from the picture. The picture's dominant "
                         + "hue is found and a fresh ramp built in it — the image's own "
                         + "colours are not used as ramp stops directly, which gives mud.",
                  values: "true or false", defaultValue: "false",
                  note: "Not in the original.",
                  example: "background=desktop&paletteFromBackground=true"),

            Entry(name: "paletteSaturation",
                  summary: "Multiplies the colour taken from the picture, for when a photo "
                         + "is too muted to read.",
                  values: "0 to 3", defaultValue: "1",
                  note: "Not in the original.",
                  example: "background=desktop&paletteFromBackground=true&paletteSaturation=2.5"),
        ]),

        Section(title: "Messages and a clock", blurb:
            "Text written into the rain's own grid of cells. None of this is in the "
            + "original. Two styles throughout: shape draws the text large and picks its "
            + "letterforms out of the falling code, which works with any glyph set; "
            + "glyphs writes one character per cell at the rain's own scale, in a "
            + "typeface of its own. Shape style needs a reasonably fine grid — around 40 "
            + "columns — before a letter has enough cells to be made of.\n\n"
            + "These settings were called words, wordStyle, wordEvery and so on until "
            + "this release. The old spellings are still accepted and mean exactly what "
            + "they meant, so a link or preset saved before the rename still works.",
            entries: [

            Entry(name: "clock", summary: "Show the time.",
                  values: "true or false", defaultValue: "false",
                  example: "clock=true"),
            Entry(name: "clockStyle", summary: "How the time is drawn.",
                  values: "shape · glyphs", defaultValue: "shape",
                  example: "clock=true&clockStyle=glyphs"),
            Entry(name: "clock24", summary: "24-hour rather than am/pm.",
                  values: "true or false", defaultValue: "true",
                  example: "clock=true&clock24=false"),
            Entry(name: "clockSeconds", summary: "Include seconds.",
                  values: "true or false", defaultValue: "false",
                  example: "clock=true&clockSeconds=true"),
            Entry(name: "clockDate", summary: "A second, smaller line with the date.",
                  values: "true or false", defaultValue: "false",
                  example: "clock=true&clockDate=true"),
            Entry(name: "clockSize",
                  summary: "How tall the time is, as a share of the screen.",
                  values: "0.05 to 1", defaultValue: "0.3",
                  example: "clock=true&clockSize=0.6"),
            Entry(name: "clockOrientation",
                  summary: "Across, or downward as the code falls. Vertical runs the time "
                         + "down a column and carries the date on down the same column "
                         + "below it.",
                  values: "horizontal · vertical", defaultValue: "horizontal",
                  note: "Glyphs style only; a shape is drawn as a shape either way.",
                  example: "clock=true&clockStyle=glyphs&clockOrientation=vertical"),
            Entry(name: "clockDateSize",
                  summary: "The date's size, as a share of the time's.",
                  values: "0.1 to 1.5", defaultValue: "0.42",
                  note: "Shape style only. In glyphs style everything is one character "
                      + "per cell and there is no size to set.",
                  example: "clock=true&clockDate=true&clockDateSize=0.8"),
            Entry(name: "clockDateGap",
                  summary: "How far the date sits below the time, as a share of the "
                         + "time's size.",
                  values: "0 to 2", defaultValue: "0.18",
                  example: "clock=true&clockDate=true&clockDateGap=0.6"),
            Entry(name: "clockPosition", summary: "Where it sits.",
                  values: "centre · top · bottom · random", defaultValue: "centre",
                  example: "clock=true&clockPosition=top"),
            Entry(name: "clockEvery",
                  summary: "Seconds between appearances. 0 leaves the clock on screen, "
                         + "which is usually what a clock is for.",
                  values: "0 to 3600", defaultValue: "0",
                  example: "clock=true&clockEvery=30"),
            Entry(name: "clockHold", summary: "How long it stays, when it comes and goes. "
                         + "0 means it never leaves at all.",
                  values: "0 (for ever) or seconds", defaultValue: "10",
                  note: "Not in the original. Nought reads as \"stay\" rather than as "
                      + "\"stay for no time\": in glyphs style the clock the rain wrote "
                      + "is never given a moment to corrupt at, so it stands there with "
                      + "its digits changing where they are. Shape style is unaffected — "
                      + "always-on there is clockEvery=0.",
                  example: "clock=true&clockStyle=glyphs&clockHold=0"),

            Entry(name: "messages",
                  summary: "Messages woven into the rain, taking turns. Separate them with "
                         + "vertical bars in a link, or with newlines in the panel.",
                  values: "any text", defaultValue: "none",
                  example: "messages=WAKE UP|WHY|FOLLOW THE RABBIT"),
            Entry(name: "introWritesMessage",
                  summary: "Let the first message be written during the opening sweep, "
                         + "down the very column the intro sends ahead of the rest.",
                  values: "true or false", defaultValue: "false",
                  note: "Not in the original. Everything written into the rain waits for "
                      + "the intro to finish passing; this is the only exception, and "
                      + "only for the first message. The clock always waits. That one "
                      + "message is written downward in the intro's first column "
                      + "whatever messageOrientation and messagePlacement say — a "
                      + "phrase across needs a drop in every column it covers, and "
                      + "during the sweep those columns are not falling yet.",
                  example: "skipIntro=false&messages=WAKE UP&introWritesMessage=true"),

            Entry(name: "showMessages",
                  summary: "Whether the messages are shown. Separate from the list itself, "
                         + "so switching them off keeps what you wrote.",
                  values: "true · false", defaultValue: "true",
                  example: "messages=WAKE UP&showMessages=false"),
            Entry(name: "messageStyle", summary: "How each message is drawn.",
                  values: "glyphs · shape", defaultValue: "glyphs",
                  note: "This style was called \"letters\" until it was called glyphs, and "
                      + "links saying so are still read as meaning the same thing.",
                  example: "messages=WAKE UP&messageStyle=shape"),
            Entry(name: "messageSize",
                  summary: "How tall a word is in shape style, as a share of the screen.",
                  values: "0.05 to 1", defaultValue: "0.25",
                  example: "messages=WAKE UP&messageStyle=shape&messageSize=0.6"),
            Entry(name: "messagePlacement", summary: "Where a word appears.",
                  values: "random · centre", defaultValue: "random",
                  example: "messages=WAKE UP&messagePlacement=centre"),
            Entry(name: "messageOrientation",
                  summary: "Across, or downward as the film's code falls.",
                  values: "horizontal · vertical", defaultValue: "horizontal",
                  note: "The two are written differently, and have to be. A vertical "
                      + "phrase is one drop's work: it waits for a drop to reach its first "
                      + "cell and is then written in order as that drop falls through it, "
                      + "so it can never appear with its beginning missing. A horizontal "
                      + "one is as many drops as it has characters, each waiting for its "
                      + "own column, so it fills in raggedly.",
                  example: "messages=WAKE UP&messageOrientation=vertical"),
            Entry(name: "messageOrder",
                  summary: "Which phrase comes next: the next line of the list, or one "
                         + "picked at random.",
                  values: "sequential · random", defaultValue: "sequential",
                  example: "messages=WAKE UP|WHY&messageOrder=random"),
            Entry(name: "messageReveal",
                  summary: "How a word arrives and leaves, in glyphs style. cursor hands "
                         + "the phrase to the rain: it waits for one of the simulation's "
                         + "own drops and lights each character as that drop falls past "
                         + "it. Once the hold is over the letters are released back into "
                         + "the rain — they go back to cycling like any other cell — and "
                         + "the phrase dissolves into the code rather than being erased. "
                         + "fade brings the whole word up at once, which is easier to read.",
                  values: "cursor · fade", defaultValue: "cursor",
                  note: "With cursor the timings are approximate by design: a phrase "
                      + "becomes due on schedule but appears when the rain reaches it, "
                      + "however long that takes.",
                  example: "messages=WAKE UP&messageReveal=fade"),
            Entry(name: "messageExit",
                  summary: "How a phrase leaves, once the rain has taken its letters back. "
                         + "fade empties it from the top; wiped waits for a drop to fall "
                         + "through it and carry it off; either is whichever happens first.",
                  values: "either · fade · wiped", defaultValue: "either",
                  example: "messages=WAKE UP&messageExit=wiped"),
            Entry(name: "messageCorrupt",
                  summary: "Seconds for the corruption to spread. After the hold, each "
                         + "character stops being a character and goes back to cycling "
                         + "matrix glyphs — at its own random moment inside this window, so "
                         + "the phrase turns back into code in no particular order. It "
                         + "keeps its brightness throughout; only the glyphs change.",
                  values: "0 to 30 seconds", defaultValue: "2",
                  note: "0 turns the whole phrase back to code at once. What happens after "
                      + "that has no setting: the phrase fades over the rain's own trail, "
                      + "the same time a cell takes to go dark once a drop has passed it. "
                      + "A vertical phrase leaves as a block from the top down once every "
                      + "character has corrupted; a horizontal one was never a block, so "
                      + "each character fades from the moment it corrupts.",
                  example: "messages=WAKE UP&messageCorrupt=12"),
            Entry(name: "messageWriteDelay",
                  summary: "How far past a letter the drop has to be before that letter "
                         + "appears, counted in cells. 0 lights it the instant the drop "
                         + "moves on — the drop reads as carrying the message down with "
                         + "it. Further back and the cell goes on cycling as ordinary "
                         + "code for a moment after the drop has gone, and only then "
                         + "turns into the letter, so the message is left behind by the "
                         + "rain rather than written by it. The clock in glyph space "
                         + "follows the same rule.",
                  values: "0 to 8", defaultValue: "0",
                  note: "Not in the original.",
                  example: "messages=WAKE UP&messageWriteDelay=4"),
            Entry(name: "messageEvery",
                  summary: "The gap: seconds from one phrase's stay running out to the "
                         + "next becoming due.",
                  values: "0 to 3600", defaultValue: "12",
                  note: "Counted from the end of the stay, not from the phrase leaving, so "
                      + "one still corrupting and fading does not hold up its successor. "
                      + "The two can overlap.",
                  example: "messages=WAKE UP&messageEvery=3"),
            Entry(name: "messageHold",
                  summary: "How long a phrase stays before it starts coming apart.",
                  values: "seconds", defaultValue: "5",
                  note: "A vertical phrase starts counting when the writing starts — one "
                      + "drop writes the whole thing in a moment. A horizontal one starts "
                      + "when the last character lands, since it can take a long while to "
                      + "fill in and should not spend its stay half-written.",
                  example: "messages=WAKE UP&messageHold=20"),

            Entry(name: "clockLegibility",
                  summary: "How hard the clock insists on being read. At 0 it only shows "
                         + "where rain happens to be falling through it — the hidden "
                         + "message look. At 1 it is lit whether or not any rain is there.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "clock=true&clockStyle=glyphs&clockLegibility=1"),
            Entry(name: "clockLetterSize", aliases: ["messageLetterSize", "textLetterSize"],
                  summary: "How large written letters are drawn, against the film's own "
                         + "code. 1 puts capitals at the height of a code glyph — measured, "
                         + "not guessed: a glyph of matrixcode covers 67.7% of its cell and "
                         + "that is what a letter has to reach to sit in the rain rather "
                         + "than beside it. Latin letters carry more detail per glyph than "
                         + "the code does, so matching exactly can read as shouting, which "
                         + "is why this is a setting. Glyphs style only. Baked into the "
                         + "alphabet, so changing it builds a new one, and anything that "
                         + "would push a font's ascenders or descenders out of their cells "
                         + "is quietly held back.",
                  values: "0.4 to 1.6", defaultValue: "1",
                  example: "clock=true&clockStyle=glyphs&clockLetterSize=1.4"),
            Entry(name: "clockFade",
                  summary: "Seconds of fade at each end of an appearance. Shape style "
                         + "only.",
                  values: "0.05 to 10", defaultValue: "0.8",
                  note: "In glyphs style there is nothing to set: the clock fades over "
                      + "the rain's own trail, the time a cell takes to go dark once a "
                      + "drop has passed it.",
                  example: "clock=true&clockEvery=30&clockFade=3"),
            Entry(name: "clockFont",
                  summary: "Typeface for the clock. Empty — the default — is not a "
                         + "typeface at all but the rain's own code, cut down to the "
                         + "twelve marks a clock needs.",
                  values: "any installed family",
                  defaultValue: "the rain's own code",
                  note: "The film's font very nearly has a clock in it already: 0, 1, 7 "
                      + "and 8 stand as they are, 2, 5 and 9 are mirrored, the 3 is upside "
                      + "down, the 4 has a rule under it, and a 6 is a 9 turned over. The "
                      + "full stop is the colon with its upper dot cut away. Built by "
                      + "make clock-glyphs. It has no letters, so a twelve-hour clock set "
                      + "in it goes without AM or PM, and no second weight, so clockBold "
                      + "does nothing. Shape style draws letterforms rather than cells "
                      + "and uses a real typeface whatever this says.",
                  example: "clock=true&clockFont=Menlo"),
            Entry(name: "clockBold",
                  summary: "Draws the clock in the family's own bold face. A family "
                         + "without one is left as it is. Very heavy faces can close up "
                         + "the holes in a, e and g at the atlas's cell size.",
                  values: "true · false", defaultValue: "false",
                  example: "clock=true&clockFont=Menlo&clockBold=true"),
            Entry(name: "clockColor",
                  summary: "palette takes the rain's own colours; cursor uses the cursor "
                         + "colour, usually white, which makes the clock stand out.",
                  values: "palette · cursor", defaultValue: "palette",
                  example: "clock=true&clockColor=cursor"),

            Entry(name: "messageLegibility",
                  summary: "The same, for phrases. Kept apart from the clock's because "
                         + "the two are usually doing different jobs at once — a clock "
                         + "drawn large as a shape while phrases are written at the "
                         + "rain's own scale — and one setting cannot suit both.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "messages=WAKE UP&messageLegibility=1"),
            Entry(name: "messageFade",
                  summary: "Seconds of fade at each end of an appearance. Shape style "
                         + "only.",
                  values: "0.05 to 10", defaultValue: "0.8",
                  note: "In glyphs style there is nothing to set: a phrase lights the "
                      + "instant the drop leaves the cell and fades over the rain's own "
                      + "trail.",
                  example: "messages=WAKE UP&messageStyle=shape&messageFade=3"),
            Entry(name: "messageFont",
                  summary: "Typeface for phrases. When this differs from clockFont each "
                         + "gets an atlas of its own; when they match, one is built and "
                         + "shared.",
                  values: "any installed family",
                  defaultValue: MatrixConfig.defaultTextFont,
                  example: "messages=WAKE UP&messageFont=Menlo"),
            Entry(name: "messageBold",
                  summary: "Draws phrases in the family's own bold face.",
                  values: "true · false", defaultValue: "false",
                  example: "messages=WAKE UP&messageFont=Menlo&messageBold=true"),
            Entry(name: "messageColor",
                  summary: "palette takes the rain's own colours; cursor uses the cursor "
                         + "colour, usually white.",
                  values: "palette · cursor", defaultValue: "palette",
                  example: "messages=WAKE UP&messageColor=cursor"),

            Entry(name: "textLegibility",
                  summary: "Sets clockLegibility and messageLegibility together. From when "
                         + "the clock and the phrases shared one look; kept so that links "
                         + "written before the split still do what they said.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "clock=true&messages=WAKE UP&textLegibility=1"),
            Entry(name: "textFade", summary: "Sets clockFade and messageFade together.",
                  values: "0.05 to 10", defaultValue: "0.8",
                  example: "clock=true&messages=WAKE UP&textFade=3"),
            Entry(name: "textFont", summary: "Sets clockFont and messageFont together.",
                  values: "any installed family",
                  defaultValue: MatrixConfig.defaultTextFont,
                  example: "clock=true&messages=WAKE UP&textFont=Menlo"),
            Entry(name: "textBold", summary: "Sets clockBold and messageBold together.",
                  values: "true · false", defaultValue: "false",
                  example: "clock=true&messages=WAKE UP&textFont=Menlo&textBold=true"),
            Entry(name: "textColor",
                  summary: "Sets clockColor and messageColor together.",
                  values: "palette · cursor", defaultValue: "palette",
                  example: "clock=true&messages=WAKE UP&textColor=cursor"),
        ]),

        Section(title: "Faux 3D", blurb:
            "Flat sheets of rain behind and in front of the main one, each at its own "
            + "scale, brightness and speed. Not in the original, and a different thing "
            + "from volumetric: sheets at distances rather than a corridor of glyphs "
            + "coming at you. Asking for sheets switches volumetric off. Every size is a "
            + "multiple of the main column count, so the stack stays in proportion when "
            + "you change it — over 1 means more columns and so smaller glyphs.", entries: [

            Entry(name: "fpsCounter",
                  summary: "A frame-rate readout in a corner of the screen, drawn in "
                         + "the clock's face and the clock's colour. Not grid text — "
                         + "it is its own pass, so it stays put in 3D too.",
                  values: "true or false", defaultValue: "false",
                  example: "fpsCounter=true"),
            Entry(name: "fpsCorner",
                  summary: "Which corner the counter sits in.",
                  values: "topRight, topLeft, bottomRight or bottomLeft",
                  defaultValue: "topRight",
                  example: "fpsCounter=true&fpsCorner=bottomLeft"),
            Entry(name: "fpsSize",
                  summary: "How tall a digit is, as a share of the screen's height.",
                  values: "0.005 to 0.3", defaultValue: "0.025",
                  example: "fpsCounter=true&fpsSize=0.08"),
            Entry(name: "fpsInset",
                  summary: "How far in from that corner, counted in the counter's own "
                         + "glyphs, on both sides.",
                  values: "0 to 20", defaultValue: "2",
                  example: "fpsCounter=true&fpsInset=6"),

            Entry(name: "layer1", aliases: ["layer2"],
                  summary: "The near and far sheets behind the main rain, each on "
                         + "its own switch.",
                  values: "true or false", defaultValue: "false",
                  example: "layer1=true&layer2=true"),
            Entry(name: "layers",
                  summary: "The older way of asking for the same two sheets, by "
                         + "count. 1 is the near one, 2 is both.",
                  values: "0, 1 or 2", defaultValue: "0",
                  example: "layers=2"),
            Entry(name: "frontLayer",
                  summary: "A sheet in front, usually large and out of focus.",
                  values: "true or false", defaultValue: "false",
                  example: "frontLayer=true"),

            Entry(name: "layer1Scale", aliases: ["layer2Scale", "frontScale"],
                  summary: "That sheet's size, as a multiple of the main column count. "
                         + "Over 1 is smaller glyphs, under 1 is bigger.",
                  values: "0.2 to 5",
                  defaultValue: "3 · 6 · 0.45",
                  example: "layer1=true&layer1Scale=6"),
            Entry(name: "layer1Brightness", aliases: ["layer2Brightness", "frontBrightness"],
                  summary: "How bright that sheet is, against the main one.",
                  values: "0.02 to 1.5", defaultValue: "0.47 · 0.32 · 0.5",
                  example: "layer1=true&layer1Brightness=0.2"),
            Entry(name: "layer1FallSpeed", aliases: ["layer2FallSpeed", "frontFallSpeed"],
                  summary: "How fast it falls, as a multiple of the main fall speed. "
                         + "Slower reads as further away.",
                  values: "0.05 to 3", defaultValue: "0.41 · 0.38 · 1.5",
                  example: "layer1=true&layer1FallSpeed=0.25"),
            Entry(name: "layer1Drops", aliases: ["layer2Drops", "frontDrops"],
                  summary: "Spacing between raindrops. Higher is sparser, which keeps a "
                         + "distant sheet from reading as a second wall of noise.",
                  values: "0.2 to 5", defaultValue: "1.42 · 1.6 · 2.2",
                  example: "layer1=true&layer1Drops=3"),
            Entry(name: "layer1CycleSpeed", aliases: ["layer2CycleSpeed", "frontCycleSpeed"],
                  summary: "How often its glyphs change symbol.",
                  values: "0.05 to 3", defaultValue: "0.7 · 0.5 · 1.2",
                  example: "layer1=true&layer1CycleSpeed=0.3"),
            Entry(name: "layer1Blur", aliases: ["layer2Blur", "frontBlur"],
                  summary: "How far out of focus that whole sheet is.",
                  values: "0 to 8; the slider stops at 1",
                  defaultValue: "0 · 0.15 · 0.6",
                  note: "Past 1 is a smear rather than a sheet out of focus. Type it in "
                      + "the box beside the slider, which takes what it is given.",
                  example: "layer1=true&layer1Blur=2"),

            Entry(name: "glyphOpacity",
                  summary: "How much the nearer layers' glyphs cover the rain behind them, "
                         + "once there is a sheet behind: a lit glyph's strokes wholly, a "
                         + "fading one less. 0 adds every layer's light together, the film's "
                         + "own look.",
                  values: "0 to 1", defaultValue: "1",
                  note: "From the deep-matrix fork, as are the sheets' defaults.",
                  example: "layer1=true&glyphOpacity=0"),
            Entry(name: "layer0Opacity",
                  summary: "The same for the sheet in front: how much its glyphs hide what "
                         + "is behind them.",
                  values: "0 to 1", defaultValue: "0.6",
                  example: "frontLayer=true&layer0Opacity=1"),

            Entry(name: "layer0Rain",
                  summary: "The sheet in front's glyphs made of rain of their own, lit where its drops are and dark where they have gone, over a glow of their own colour.",
                  values: "true or false", defaultValue: "true",
                  example: "frontLayer=true&layer0Rain=false"),
            Entry(name: "layer0Columns",
                  summary: "Columns of the rain across one of the front sheet's glyphs.",
                  values: "1 or more", defaultValue: "6",
                  example: "frontLayer=true&layer0Columns=10"),
            Entry(name: "layer0Own",
                  summary: "How much of their own colour the front sheet's glyphs keep under the rain in them.",
                  values: "0 to 1", defaultValue: "0.3",
                  example: "frontLayer=true&layer0Own=1"),

            Entry(name: "mainTint", aliases: ["layer0Tint", "layer1Tint", "layer2Tint"],
                  summary: "A colour of the layer's own: how much of its light is turned to "
                         + "its hue, keeping how bright and how white it is. Its glow takes "
                         + "the colour too. mainTint is the main rain, layer0Tint the sheet "
                         + "in front, layer1Tint and layer2Tint the two behind.",
                  values: "0 to 1 (more is the same as 1)", defaultValue: "0, the palette's own",
                  note: "From the deep-matrix fork, and spelled as it is there, so a link "
                      + "from it gives the same look. The main rain's works with the "
                      + "palette effect.",
                  example: "mainTint=1&mainTintHue=0"),
            Entry(name: "mainTintHue",
                  aliases: ["layer0TintHue", "layer1TintHue", "layer2TintHue"],
                  summary: "That colour, in degrees round the colour wheel: 0 red, 60 yellow, "
                         + "120 green, 180 cyan, 240 blue, 300 magenta.",
                  values: "0 to 360", defaultValue: "200",
                  example: "layer1=true&layer1Tint=0.8&layer1TintHue=240"),
        ]),

        Section(title: "The screen itself", blurb:
            "Everything else here decides what appears; this decides what it appears on — "
            + "a cathode ray tube, with a curved face, a raster of scanlines, a phosphor "
            + "mask, and phosphor that goes on glowing after the beam has left. Not in the "
            + "original. Off by default, and off means the pass is not even drawn. The "
            + "raster and the mask are set in real pixels rather than points: on a Retina "
            + "display a stripe one point wide covers two pixels and beats against the "
            + "panel's own grid into moiré.", entries: [

            Entry(name: "crt", summary: "Show the rain on a cathode ray tube.",
                  values: "true or false", defaultValue: "false",
                  example: "crt=true"),
            Entry(name: "crtStrength",
                  summary: "Scales the whole effect at once, so it can be taken down "
                         + "without ten separate edits. Brightness and the mask's pitch "
                         + "are left alone — they are shape, not amount.",
                  values: "0 to 1", defaultValue: "1",
                  example: "crt=true&crtStrength=0.4"),

            Entry(name: "crtTube", aliases: ["crtRaster", "crtPhosphor", "crtFaults"],
                  summary: "Switches for the four groups of settings below — the shape of "
                         + "the tube, the raster and its mask, the phosphor and the signal, "
                         + "and the faults. Each silences its whole group without touching "
                         + "anything inside it, so a combination can be tried and taken "
                         + "back rather than dialled out and dialled in again from memory.",
                  values: "true or false", defaultValue: "true",
                  example: "crt=true&crtTube=false"),

            Entry(name: "crtFadeInAt",
                  summary: "When the tube arrives, in seconds from the start. Until then "
                         + "the rain runs sharp; after it, the tube gathers around it.",
                  values: "0 to 3600", defaultValue: "0",
                  example: "crt=true&crtFadeInAt=20&crtFadeIn=6"),
            Entry(name: "crtFadeIn",
                  summary: "How long that arrival takes. 0 with a delay set means it simply "
                         + "appears.",
                  values: "0 to 600", defaultValue: "0",
                  example: "crt=true&crtFadeInAt=20&crtFadeIn=6"),
            Entry(name: "crtFadeOutAt",
                  summary: "When the tube leaves, in seconds from the start, clearing back "
                         + "into the Matrix. Together with an arrival it comes, stays, and "
                         + "goes. All four of these at 0 means the tube is simply on.",
                  values: "0 to 3600", defaultValue: "0",
                  example: "crt=true&crtFadeOutAt=600&crtFadeOut=10"),
            Entry(name: "crtFadeOut",
                  summary: "How long that departure takes. With no delay above it, the "
                         + "picture starts as a tube and clears over this long. Fading is a "
                         + "multiplier on the strength, so it scales one number rather than "
                         + "animating twenty, and while it is faded out the pass is not "
                         + "drawn at all.",
                  values: "0 to 600", defaultValue: "0",
                  example: "crt=true&crtFadeOutAt=600&crtFadeOut=10"),

            Entry(name: "crtCurvature", summary: "How far the face of the tube bulges.",
                  values: "0 to 1", defaultValue: "0.3",
                  example: "crt=true&crtCurvature=0.8"),
            Entry(name: "crtFillScreen",
                  summary: "Curving the image shrinks it and leaves the corners black, "
                         + "which is the more convincing look. This zooms in until it "
                         + "covers every pixel again — at the cost of losing a little at "
                         + "the corners, and of text near an edge bending out of frame.",
                  values: "true or false", defaultValue: "true",
                  example: "crt=true&crtCurvature=0.8&crtFillScreen=false"),
            Entry(name: "crtCorner",
                  summary: "How far the corners are rounded off. Only visible when the "
                         + "image is not filling the screen.",
                  values: "0 to 1", defaultValue: "0.15",
                  example: "crt=true&crtCorner=0.5"),
            Entry(name: "crtVignette", summary: "Darkening towards the edges.",
                  values: "0 to 1", defaultValue: "0.3",
                  example: "crt=true&crtVignette=0.8"),
            Entry(name: "crtBezel",
                  summary: "How dark it is beyond the edge of the picture. Never quite "
                         + "black: a switched-off corner of a tube still catches the light "
                         + "in the room.",
                  values: "0 to 1; 1 is darkest", defaultValue: "0.85",
                  example: "crt=true&crtBezel=1"),

            Entry(name: "crtScanlineSpacing",
                  summary: "Distance from one scanline to the next, in real pixels. A "
                         + "setting rather than something worked out, because the rain has "
                         + "no scanlines of its own to line up with — it is drawn at "
                         + "whatever the display is.",
                  values: "1 to 16", defaultValue: "4",
                  example: "crt=true&crtScanlineSpacing=8"),
            Entry(name: "crtVertical",
                  summary: "Turns the tube on its side, so the scanlines run down the "
                         + "screen, as on some of the film's monitors. The mask, jitter, "
                         + "rolling bar, static and lensing turn with them.",
                  values: "true or false", defaultValue: "false",
                  example: "crt=true&crtVertical=true&crtScanlineSpacing=6"),
            Entry(name: "crtLens",
                  summary: "Ribbed glass: each scanline a little cylinder lens, drawing the "
                         + "picture in toward its middle and pinching it at its edges, with "
                         + "a glint along each ridge and red and blue bent a little more "
                         + "and less than green. Measured in the lines' own height, so it is "
                         + "faint on fine lines and plain on coarse ones.",
                  values: "0 to 1", defaultValue: "0",
                  example: "crt=true&crtScanlineSpacing=10&crtLens=1"),
            Entry(name: "crtScanlineStrength",
                  summary: "How dark the gaps between scanlines go.",
                  values: "0 to 1", defaultValue: "0.55",
                  example: "crt=true&crtScanlineStrength=1"),
            Entry(name: "crtRasterDive",
                  summary: "In a dive, the scanlines and mask are painted on the rain dived out of, so they grow with it about the glyph flown into, handing back to their own size as the rain inside takes over.",
                  values: "true or false", defaultValue: "false",
                  example: "crt=true&dive=true&crtRasterDive=true"),
            Entry(name: "crtScanlineDiveStrength",
                  summary: "How dark the grown scanlines' gaps go as they grow, from Scanline strength at the start of the dive: 1 black.",
                  values: "0 to 1", defaultValue: "1",
                  example: "crt=true&dive=true&crtRasterDive=true&crtScanlineDiveStrength=0.7"),
            Entry(name: "crtBeamBloom",
                  summary: "How far a bright line spills across the gap above it. Most of "
                         + "what separates a tube from a picture of stripes laid over the "
                         + "image: a dim line stays thin inside its scanline, a bright one "
                         + "blooms until the raster all but disappears.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "crt=true&crtBeamBloom=1"),
            Entry(name: "crtMask",
                  summary: "The phosphor layout. Aperture grille is Sony's vertical "
                         + "stripe, and the only one that survives a 1080p display; slot "
                         + "is a television's staggered arrangement and dot a monitor's "
                         + "triads, both wanting 1440p at least.",
                  values: "none · aperture · slot · dot", defaultValue: "none",
                  example: "crt=true&crtMask=aperture"),
            Entry(name: "crtMaskPitch",
                  summary: "One whole red-green-blue group, in real pixels.",
                  values: "2 to 16", defaultValue: "3",
                  example: "crt=true&crtMask=aperture&crtMaskPitch=8"),
            Entry(name: "crtMaskStrength", summary: "How strongly the mask is applied.",
                  values: "0 to 1", defaultValue: "0.5",
                  example: "crt=true&crtMask=aperture&crtMaskStrength=1"),
            Entry(name: "crtBrightness",
                  summary: "Gain after the mask. On top of the mask's own compensation, "
                         + "which already gives back exactly the light it takes — so this "
                         + "is for taste rather than for repair.",
                  values: "0.25 to 3", defaultValue: "1",
                  example: "crt=true&crtBrightness=1.6"),

            Entry(name: "crtAfterglow",
                  summary: "Seconds for the phosphor's glow to fade to nothing. 0 turns it "
                         + "off. It suits this screensaver: the rain's trails are already "
                         + "decay, and the glow reads as the same thing one level down.",
                  values: "0 to 5", defaultValue: "0.6",
                  example: "crt=true&crtAfterglow=3"),
            Entry(name: "crtAfterglowColor", aliases: ["crtAfterglowHSL"],
                  summary: "The glow's own colour. Old phosphor keeps its hue whatever the "
                         + "signal is — but following the palette needs no maintenance "
                         + "when the palette changes, so leaving this empty is what does "
                         + "that.",
                  values: "r,g,b in 0…1 (or h,s,l); empty follows the palette",
                  defaultValue: "empty",
                  example: "crt=true&crtAfterglow=3&crtAfterglowColor=1,0.7,0.2"),
            Entry(name: "crtFlicker", summary: "Mains hum in the brightness.",
                  values: "0 to 1", defaultValue: "0.12",
                  example: "crt=true&crtFlicker=0.6"),
            Entry(name: "crtRoll",
                  summary: "A soft bright band drifting down the screen — what a camera "
                         + "sees when its shutter and the tube's refresh disagree. "
                         + "Restful at a crawl and unbearable at speed.",
                  values: "0 to 1", defaultValue: "0",
                  example: "crt=true&crtRoll=0.5"),
            Entry(name: "crtRollSpeed", summary: "How fast that band travels, in screen "
                         + "heights per second.",
                  values: "0.01 to 2", defaultValue: "0.2",
                  example: "crt=true&crtRoll=0.5&crtRollSpeed=0.05"),

            Entry(name: "crtNoise", summary: "Snow on the face of the tube. One of four "
                         + "faults in the signal — not what a working tube does, but what "
                         + "a tired one or a poor cable does to the picture on the way in. "
                         + "All four are off unless asked for.",
                  values: "0 to 1", defaultValue: "0",
                  note: "One control that changes shape as it rises: low down an even "
                      + "grain sitting on the glass, and by the top only a sixth of the "
                      + "grains lit at all and those lit brightly — sparse specks on "
                      + "black, which is what a weak signal looks like.",
                  example: "crt=true&crtNoise=0.5"),
            Entry(name: "crtNoiseSize", summary: "How big one grain of that snow is, in "
                         + "screen pixels.",
                  values: "1 to 8", defaultValue: "2",
                  note: "Not the smallest it goes for a reason: one pixel is below what "
                      + "the eye resolves on a dense display. The grain's cell is two and "
                      + "a half times wider than it is tall, because the beam sweeps "
                      + "across and real snow is short dashes rather than round dots; "
                      + "this is its height.",
                  example: "crt=true&crtNoise=0.5&crtNoiseSize=5"),
            Entry(name: "crtJitter",
                  summary: "Losing horizontal hold: whole scanlines start late. Most lines "
                         + "barely move and the occasional one tears well clear of the "
                         + "rest, because an even wobble on every line reads as blur rather "
                         + "than as tearing.",
                  values: "0 to 1", defaultValue: "0",
                  example: "crt=true&crtJitter=0.4"),
            Entry(name: "crtJitterHeight",
                  summary: "How many pixel rows start late together under sync jitter. 1 "
                         + "frays every row on its own; higher tears in thicker strips. "
                         + "Apart from the scanlines, so a fine fraying and coarse lines "
                         + "can be had at once.",
                  values: "1 or more, in pixels", defaultValue: "2",
                  example: "crt=true&crtJitter=0.2&crtJitterHeight=6"),
            Entry(name: "crtRGBShift",
                  summary: "The three guns landing in slightly different places. Worth "
                         + "knowing before turning it up: the default palette is monochrome "
                         + "green, and splitting the channels of a green picture makes "
                         + "coloured fringes rather than the misconvergence it is "
                         + "imitating. It reads as intended on a palette that already has "
                         + "more than one colour in it.",
                  values: "0 to 1", defaultValue: "0",
                  example: "crt=true&crtRGBShift=0.5"),
            Entry(name: "crtAmbient",
                  summary: "Light in the room falling on the glass, which is what stops "
                         + "black from being black. The least dramatic thing here and "
                         + "probably the one that does most for believing the picture is "
                         + "behind glass rather than in it.",
                  values: "0 to 1", defaultValue: "0",
                  example: "crt=true&crtAmbient=0.4"),
        ]),

        Section(title: "Light", blurb: "Glow, contrast and grain.", entries: [
            Entry(name: "bloomStrength", summary: "How strongly bright glyphs bleed into their surroundings.",
                  values: "0 to 1", defaultValue: "0.7",
                  example: "bloomStrength=1"),
            Entry(name: "bloomSize", summary: "How far the glow spreads. Lowering it also costs less to draw.",
                  values: "0 to 1; 0 turns bloom off entirely", defaultValue: "0.4",
                  example: "bloomSize=1"),
            Entry(name: "ditherMagnitude",
                  summary: "Adds faint random noise, which hides the banding that smooth "
                         + "gradients otherwise show.",
                  values: "0 to 1", defaultValue: "0.05",
                  example: "ditherMagnitude=0.4"),
            Entry(name: "filmGrain",
                  summary: "Film grain over the finished picture, tube and all: soft-edged "
                         + "and monochrome, strongest in the mid-tones and faint over black. "
                         + "It moves at the animation speed. 0 is off and costs nothing.",
                  values: "0 or more; 1 is heavy", defaultValue: "0",
                  example: "filmGrain=0.4"),
            Entry(name: "filmGrainSize",
                  summary: "How big a grain is, in screen pixels.",
                  values: "0.5 or more", defaultValue: "1.5",
                  example: "filmGrain=0.5&filmGrainSize=3"),
            Entry(name: "cursorIntensity",
                  summary: "Brightness of the leading glyph at the bottom of each streak.",
                  values: "any number above 0", defaultValue: "2",
                  example: "cursorIntensity=4"),
            Entry(name: "resolution",
                  summary: "Renders at a fraction of the screen size. Lower is softer but cheaper.",
                  values: "any number above 0; 1 is full resolution", defaultValue: "0.75",
                  example: "resolution=0.4"),
        ]),

        Section(title: "Colour", blurb:
            "Colours are lists of numbers from 0 to 1. The RGB forms take red, green, blue; "
            + "the HSL forms take hue, saturation, lightness — with hue as a fraction of the "
            + "way around the colour wheel, not degrees.", entries: [

            Entry(name: "palette", aliases: ["paletteRGB", "paletteHSL"],
                  summary: "The colour ramp that glyph brightness is mapped through.",
                  values: "groups of four — red, green, blue, position — repeated",
                  example: "palette=0.1,0,0.2,0,0.2,0.5,0,0.5,1,0.7,0,1"),

            Entry(name: "cursorColor", aliases: ["cursorRGB", "cursorHSL"],
                  summary: "Colour of the leading glyph in each streak.",
                  values: "three numbers",
                  example: "cursorColor=1,0.4,0.9"),

            Entry(name: "glintColor", aliases: ["glintRGB", "glintHSL"],
                  summary: "Colour of the highlights some fonts carry.",
                  values: "three numbers",
                  example: "glintColor=1,1,0.5"),

            Entry(name: "backgroundColor", aliases: ["backgroundRGB", "backgroundHSL"],
                  summary: "Colour behind the glyphs.",
                  values: "three numbers",
                  example: "backgroundColor=0,0.06,0"),

            Entry(name: "stripeColors", aliases: ["stripeRGB", "stripeHSL", "colors"],
                  summary: "Vertical colour bands, for the stripes effect.",
                  values: "groups of three, repeated",
                  example: "effect=stripes&stripeColors=1,0,0,1,1,0,0,1,0"),
        ]),

        Section(title: "Set dressing", blurb: "The extras the non-canon versions use.", entries: [
            Entry(name: "skipIntro",
                  summary: "Whether to start already raining, or sweep in from a blank screen.",
                  values: "true or false", defaultValue: "true",
                  example: "skipIntro=false"),
            Entry(name: "url",
                  summary: "Picture for the image and mirror effects.",
                  values: "a file path on this Mac",
                  note: "The original takes a web address. This build is offline, so it "
                      + "wants a local file — and mirror uses that picture instead of a "
                      + "webcam, which a screensaver should not be switching on. "
                      + "Pictures are cropped to fill the screen rather than stretched "
                      + "to its shape, wherever one is shown.",
                  example: "background=file&url=/Users/you/Pictures/wall.jpg"),
            Entry(name: "camera",
                  summary: "Webcam input for the mirror effect.",
                  values: "true or false", defaultValue: "false",
                  note: "Read but ignored here, for the reason above.",
                  example: "camera=true"),
        ]),
    ]

    /// Every name this build recognises, for cross-checking against the parser.
    static var documentedNames: Set<String> {
        var names = Set<String>()
        for section in sections {
            for entry in section.entries {
                names.insert(entry.name)
                names.formUnion(entry.aliases)
            }
        }
        return names
    }
}
