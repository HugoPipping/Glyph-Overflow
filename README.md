# Glyph Overflow

A macOS screensaver and ambient display: digital rain, with depth of field,
picture backgrounds and colour matching.

A fork of a faithful native Metal port of
[Rezmason's Matrix](https://github.com/Rezmason/matrix) (MIT, © 2018 Rezmason).
The port itself is frozen at tag `v0.9.2`; this branch adds features of its own.


[PLAN.md](PLAN.md) covers the original port's scope and milestones.

## Requirements

- macOS 14+ (developed on macOS 26 Tahoe)
- Xcode with the Metal Toolchain component:
  ```bash
  xcodebuild -downloadComponent MetalToolchain
  ```

There is no `.xcodeproj` — the `Makefile` drives `swiftc` and the Metal compiler
directly. That keeps the build to one readable file.

## Building a release

```bash
make release
```

Produces `build/GlyphOverflow-<version>.zip` containing both bundles,
`INSTALL.md` and `LICENSE`. Both are arm64 only — Apple silicon — and ad-hoc
signed, so recipients must right-click → Open once to get past Gatekeeper.

To sign properly instead, you need an Apple Developer account ($99/yr) and
then, in place of the `codesign --force --sign -` lines in the Makefile:

```bash
codesign --force --options runtime --sign "Developer ID Application: YOUR NAME (TEAMID)" <bundle>
xcrun notarytool submit <zip> --apple-id <you> --team-id <TEAMID> --wait
xcrun stapler staple <bundle>
```

Note the packaging uses `ditto`, not `zip` — plain `zip` drops the code
signature and recipients get a broken bundle.

## Everyday commands

Fast iteration — runs the same view in a normal window:

```bash
make preview
```

Render one frame headlessly to a PNG (no Screen Recording permission needed —
this is how we compare frames against the web original):

```bash
make preview-capture OUT=/tmp/frame.png TIME=2.0 SIZE=1280x800
```

Build and run the standalone app:

```bash
make run-app
```

Install into `~/Library/Screen Savers` as **Glyph Overflow.saver** and reload:

```bash
make install
```

Then open **System Settings → Screen Saver** and pick **Glyph Overflow**.

Other targets: `make` (build only), `make clean`, `make uninstall`.

Every `make release` is archived to `releases/`, which `make clean` never touches, so
previous versions stay available to compare against.

```bash
make test          # config parity, panel, atlas audit, glyph sets, words and clock, render
make test-install  # loads the installed .saver the way macOS does
```

## Layout

```
Sources/          Swift: the ScreenSaverView, renderer, settings, resource lookup
Sources/GlyphSet/ Builds distance-field atlases from any installed font
Sources/GridText/ Writes words and a clock into the rain's grid of cells
App/              Standalone app entry point and menus
Shaders/          Metal shaders, compiled ahead of time by the Makefile
Resources/        Info.plist and bundled assets
Preview/          Standalone dev harness (window mode + headless capture)
reference/        Rezmason's original, cloned for reference — not shipped
build/            Build output (gitignored)
```

## Development notes

The screensaver sandbox on macOS 26 is a poor debugging environment: `print()`
goes nowhere useful, the settings pane spawns two instances, and every change
needs a reinstall. So day-to-day work happens in `make preview`, and we only
`make install` to verify.

Three macOS 26 quirks are handled in `GlyphOverflowView.updateDrawableSize()`:
the view's initial `bounds` is `0×0`; `bounds` can arrive in backing pixels
rather than points; and the layer needs an explicit `contentsScale` or Retina
output is blurry.

A `WKWebView` wrapper around the original web version is **not** viable —
since macOS 26.4, WebView content inside a screensaver goes blank after about
three seconds. Hence the native port.

## Credits

Based on [Rezmason/matrix](https://github.com/Rezmason/matrix) (MIT, © 2018 Rezmason).

Glyph sets derive from third-party fonts — Symbola (George Douros), Silubur
(Robert Pfeffer) and Huberfish (Teague Chrystie). See the Colophon in the
original project's README.

## Debug tools

Render a glyph atlas straight to a PNG, to check the asset pipeline against the
source image in `reference/assets`:

```bash
./build/preview --capture /tmp/atlas.png --atlas --size 512x512
```

Render any configuration by pasting a Rezmason URL or query string:

```bash
./build/preview --capture /tmp/frame.png --config "version=nightmare&fallSpeed=0.2" --time 6 --warmup 360
```

`--warmup N` steps the simulation N frames before capturing. The rain builds up
over time, so a capture without warmup shows an almost empty screen.

The same variable works on the live view and the installed screensaver:

```bash
GLYPH_CONFIG="version=resurrections" make preview
```

## Running it full screen

Besides the screensaver, the effect can run full screen on its own — for
checking a configuration at real size, or just as an ambient display:

```bash
make fullscreen
```

`make fullscreen ALL=1` covers every display. Any key or click exits. There is
also a **Preview Full Screen** button in the settings panel.

## Resource use

Measured on an M1 Pro, windowed at 1280x800 on a Retina display, as CPU time
over an 8-second window after startup:

| Configuration | CPU |
|---|---|
| classic, 60 fps | 8.3% |
| classic, `fps=30` | 4.8% |
| classic, `fps=15` | 2.2% |
| volumetric, 400 columns, density 3 | 7.5% |

Two things worth knowing from that. **`fps` is the lever that matters** — CPU
tracks frame rate almost exactly, so `fps=30` roughly halves it. And a heavy
volumetric configuration costs no more CPU than the classic one, because the
extra work is 480,000 quads on the GPU, not more work for the processor.

Resident memory is about 75 MB either way.

The view also skips drawing entirely when its window is covered or minimised,
rather than rendering frames nobody can see.

## Effects

The `effect` parameter chooses the final colouring pass, matching the original:

| `effect` | What it does |
|---|---|
| `palette`, `plain` | Default. Maps brightness through the version's colour ramp. |
| `stripes`, `trans`, `transPride`, `customStripes` | Vertical colour bands. Trans flag colours unless `stripeColors` is given. |
| `pride` | Rainbow bands. |
| `image` | Modulates a picture by the rain. Needs `url=` (see below). |
| `mirror` | Mixes the rain with a picture. Needs `url=`. |
| `none` | Debug view: the raw raindrop state, uncoloured. |

Two adaptations for running offline as a screensaver:

- **`url=` takes a local file path, not a web address.** The original fetches an
  image over the network; this build cannot. Without a path, a blank white
  source is used, which leaves the rain visible rather than showing black.
- **Pictures fill the screen without being distorted.** Whichever axis has to
  give is cropped, centred — "Fill Screen", not "Stretch to Fill". The
  original's `image` pass samples with the screen's own coordinates and so
  stretches the picture to the shape of the display; its `mirror` pass already
  crops, and now everything does.
- **`mirror` does not use the webcam.** A screensaver should not be asking for
  camera permission, so `mirror` is fed the same still image as `image`. The
  `camera=true` parameter parses but has no effect.

## The background picture

**Following the desktop wallpaper is offered in the app only.** The installed
screensaver cannot read a file outside its sandbox container, and a wallpaper
in Pictures or on iCloud Drive is outside it — so it worked in the app and
showed black in the saver. Warning about that was the first attempt; not
offering something that cannot be honoured is the better one. A preset or
pasted link asking for it in the saver resolves to nothing rather than to a
path that will fail.

**A chosen picture is copied**, not remembered by path. The installed
screensaver runs inside a sandbox container and cannot open a file anywhere
else, so a path into Pictures or iCloud Drive is one it will never be allowed
to read — the rain would fall over black with nothing to say why. Choosing the
file is the single moment access exists, so that is when the copy is taken,
into the same directory the settings already live in. 

`background=desktop` follows the current wallpaper — which, unlike a
screenshot, needs no permission to read. `background=file` with `url=` takes any
picture. `backgroundDim` and `backgroundBlur` set how far it recedes behind the
rain, and `paletteFromBackground` takes the rain's colour from it.

### Blurred once, in linear light

Two things about the blur are worth knowing, because both were wrong to begin
with.

**It happens once.** The picture never moves, so blurring it every frame was
paying the same bill sixty times a second. It is now prepared when it loads:
halved repeatedly until the blur is a few texels wide, then two passes of a
separable Gaussian. Stepping down first is most of why the result is smooth —
it removes the detail that a sparse ring of taps used to alias against — and it
turns a several-hundred-tap kernel into a couple of dozen.

**Every average is in linear light.** sRGB values are roughly the square root of
light, so averaging them as though they *were* light darkens the result: the
average of two square roots is less than the square root of the average. That
is what muddies blurred edges. The picture is loaded in an sRGB pixel format, so
the hardware converts on every read including the ones inside bilinear
filtering, the working copies are half float, and it is encoded back only at the
end.

The test blurs black-and-white stripes until they are flat grey: averaged as
light that is **188**, averaged as sRGB it is 128.

Dimming is deliberately *not* linear — it stays a plain multiply on the encoded
value, so the slider behaves the way it looks. Blending is what has a right
answer; a dim control is a matter of taste.

## The screen itself

Everything else decides what appears; this decides what it appears *on* — a
cathode ray tube. **Screen…** in the settings panel, or `crt=true` in a link.
Off by default, and off means the pass is never encoded, so it costs nothing
until it is asked for.

One extra full-screen pass, between the colour pass and the drawable, plus one
smaller one for the glow. It has: a curved face (with the choice of leaving the
corners black or zooming in until the image covers the screen again), a
vignette and a surround, a raster of scanlines, three phosphor masks, phosphor
persistence, mains flicker, and the soft bright band a camera sees when its
shutter and the tube's refresh disagree. Four named looks set all of it at once.

### What it deliberately is not

Almost every CRT shader in the world exists to put a 240-line game on a modern
panel, and their machinery — integer scaling, sharp-versus-soft pixel filters,
one scanline per source line — is about lining the output up with a **source
resolution**. The rain has no source resolution: it is drawn at whatever the
display is, continuously. Borrowing that machinery would have produced a panel
of controls that meant nothing. So the scanline spacing here is a setting in
physical pixels, and there is nothing to align to.

Three things from that world do carry over, and all three are load-bearing.

**Physical pixels.** The raster and the mask tile against real pixels, never
points. On a Retina display a stripe drawn one point wide covers two pixels and
beats against the panel's own grid into moiré. This is the likeliest way for the
whole effect to look bad.

**Linear light.** All of it happens in linear light, decoded on the way in and
encoded on the way out — the same argument as the picture blur above.
Multiplying by a mask in sRGB space is what makes CRT filters look muddy rather
than dim.

**Paying the light back.** A mask darkens two channels in three at every pixel,
so the image sinks unless the loss is returned. The gain here is the reciprocal
of the mask's own mean, which makes it exact rather than a taste adjustment, and
leaves the brightness control free to be one.

### The beam widens as it brightens

A dim line sits thin inside its scanline and the gap above it stays black; a
bright one blooms across the gap until the raster all but disappears. That one
behaviour is most of what separates a tube from a picture of stripes laid over
the image, and it is what the **beam bloom** control sets.

### Phosphor persistence

Real phosphor goes on emitting after the beam has moved on, so each frame keeps
the brighter of the decayed previous frame and the new one. It suits this
screensaver unusually well: the rain's trails are already decay, and the glow
reads as the same physics one level further down.

It runs *before* the geometry, because that is where it happens — the phosphor
is on the face of the tube and the curve is only how the face is shaped. The
decay is set in seconds and converted per frame, so the glow lasts as long as it
says whatever the frame rate is. It follows the palette's colours unless given
one of its own; old phosphor keeps its hue whatever the signal is, but following
the palette needs no maintenance when the palette changes.

### Faults in the signal

Four more, all off unless asked for, and kept apart from the rest because they
are not what a working tube does — they are what a tired one, or a poor cable,
does to the picture on the way in. **Static** grains the whole face.
**Sync jitter** makes whole scanlines start late; most barely move and the
occasional one tears well clear, because an even wobble on every line reads as
blur rather than as tearing. **Colour fringing** lands the three guns in
slightly different places. **Room light** falls on the glass, which is what
stops black from being black — the least dramatic of the four and probably the
one that does most for believing the picture is behind glass rather than in it.

One caveat worth knowing before turning colour fringing up: the default palette
is monochrome green, and splitting the channels of a green picture makes
coloured fringes rather than the misconvergence it is imitating. It reads as
intended on a palette that already has more than one colour in it.

### Switching groups off, and fading the whole thing

Each of the four headings carries its own switch, which silences that group
without touching a single setting inside it — so a combination can be tried and
taken back rather than dialled out and dialled in again from memory.

The tube can also arrive and leave. **Arrives after** and **Leaves after** are
timed from when the screensaver started, each with its own duration: the rain
runs sharp and the tube gathers around it, or it starts as a tube and clears
into the Matrix, or it does the first and then the second. The ramps are eased
rather than linear, because on something this slow the corners of a straight
ramp are the part you notice.

That was cheap to build because the overall **strength** was already folded into
every value the shader receives, so fading is a matter of scaling one number
rather than animating twenty. While it is faded out the pass is not drawn at
all — which is both cheaper and more exactly nothing, since a copy through it
is not quite an identity.

### Saved looks

Four are built in — green terminal, film monitor, consumer TV, bad reception —
and **Save as…** adds your own. These are not the whole-configuration presets in
the main panel: a saved look holds *only* the settings in this window, so it can
be dropped onto any rain without bringing everything else with it. Applying one
clears anything it does not mention, so two looks applied in turn give the
second one rather than a mixture of the pair.

### Loud enough to see

Two of these shipped too faint to notice and had to be found by eye, which is
the sort of thing a test should catch first. Flicker reached six percent at full
and was invisible: brightness is not read absolutely, and a few percent between
one frame and the next is below noticing, especially over rain that is already
changing everywhere. The rolling bar's dark leading edge sat so close to its
bright band that the band swallowed it.

So the tests for those two do not ask whether the effect happens. They ask
whether, at the top of its control, it is big enough to be worth having a
control for.

## Knowing when nobody is looking

macOS never calls `stopAnimation` on a third-party screensaver. It calls
`startAnimation`, the session ends, and the view goes on rendering until
something kills the process. Apple's own developer forums carry the same report
from other savers, and their DTS puts it down to the compatibility shim that
runs every `.saver` inside `legacyScreenSaver`. Instances pile up — three of
ours in one host, on the machine this was found on — and between them they can
eat most of a GPU drawing something nobody can see. The ExtensionKit
screensaver API that Apple's own savers use, and which does not have this
problem, is private and unavailable to third parties.

So the saver has to work it out for itself. Measured from inside the real host,
neither of the obvious signals can:

- **Occlusion** never once reported `.visible` for a full-screen saver window —
  not for leftovers, and not while the rain was genuinely on screen either. It
  works only for the small preview inside the settings panel.
- **Window level** is 0 for a leftover and 0 for the screensaver that is
  actually being displayed. The only other value seen was the desktop level,
  which is the wallpaper role.

What does separate them is that **a screensaver session is always ended by
input**. That is what a screensaver is. So if input has happened since we were
started, the session we were started for is over — whatever the window claims.
No threshold to tune, and it holds for the real screensaver, the full-screen
Preview button and a leftover alike.

Three exceptions, each for input that plainly does not mean *stop*:

- **The password prompt.** The keystroke that wakes the machine puts it up with
  the saver still running behind it, and the password is more input — more
  still if it was mistyped. Without this the rain goes black behind the prompt,
  and half a minute of a stubborn password would quit the process with the lock
  screen up.
- **The settings panel**, and **System Settings** in front. That input is
  somebody turning the knobs.
- Anything **outside the screensaver host** — the app and the full-screen view.

A leftover cannot use the first two as a way back in: one that has already
decided nobody is looking stays decided, so locking the screen wakes only the
instance that was genuinely being drawn when it happened.

Then it escalates rather than jumping: skip the frame, hand back the renderer's
memory after five seconds, and after thirty go properly quiet — no renderer, and
checking once a second instead of sixty times.

**Quitting was tried first and was worse.** `exit(0)` is what other savers do
and what a user does by hand in Activity Monitor, but macOS relaunches the host
immediately, so one process rendering forever became a fresh one every half
minute — each paying its whole start-up cost, about twenty percent of a core and
a burst of GPU to build a renderer it would never use. Measured: a host lived
ninety-five seconds, quit, and was replaced two seconds later. Force-quitting
had the same effect, which is why doing it by hand never helped for long either.
Sleeping instead settles at **0.08% of one core** on the same machine — measured
as CPU time consumed across ninety seconds rather than sampled instantaneously,
which flatters it — and the process stays put.

Most of what a sleeping saver used to cost was asking. Each of the three
questions is a round trip to another process, and it asked all three every
frame; the answers are now kept for a second and shared by every instance in the
host, so three leftover views cost one set of queries a second between them
instead of a hundred and eighty.

**What deliberately did not change is when it draws.** Two attempts to be
cleverer about that both blanked the screensaver. The instructive one: refusing
to draw in desktop-level windows, on the grounds that this is the wallpaper role
nobody asked for — and the screensaver went black, which is how we learned that
on macOS 14+ the screensaver *is* the wallpaper layer. That is why the process is
called `legacyScreenSaver (Wallpaper)`. The window of a saver genuinely on
screen and the window of a leftover are the same window, and no property of it
tells them apart. Only the input rule does.

**One binary, two behaviours**, decided at runtime. The app and the saver are
the same view class; `SaverLifetime.inSaverHost` tells them apart from the
process it finds itself in. Two builds would be two things to keep in step and
a chance to ship the wrong one.

## Faux 3D

Flat sheets of rain behind and in front of the main one — **Faux 3D…** in the
settings panel, or `layers=1|2` and `frontLayer=true` in a link. A different
kind of depth from the volumetric mode: sheets at distances rather than a
corridor of glyphs coming at you. Asking for sheets switches volumetric off,
since running both is neither.

Each sheet is a whole simulation of its own, with six controls: **size**
(smaller glyphs read as further away), **brightness**, **fall speed** (slower
reads as further away — the strongest cue of the lot), **drop spacing**
(sparser keeps a distant sheet from becoming a second wall of noise), **glyph
cycling**, and **blur**.

Sizes are multiples of the main column count, not absolute numbers — set 80
columns, tune the sheets, then raise it to 200 and the stack stays in
proportion instead of quietly coming apart. Each row shows what the multiple
works out to.

It is cheaper than it sounds. The rain draws with additive blending and no
depth buffer, so a sheet is one more pass over the same pixels rather than a
second scene; its state textures are one texel per cell. Words and the clock
are written into the main sheet only, since a message repeated at three scales
is not a message.

## Words and a clock

The rain can be made to say things. **Words & Clock…** in the settings panel,
or `clock=true` and `words=…` in a link.

Both come from one mechanism. The rain is a grid of cells — everything the
simulation does is per cell, one texel per cell in its state textures — so text
in the rain is a matter of deciding, for each cell, whether it belongs to a
letter. That grid is rasterised on the CPU with CoreText and uploaded as a
small texture, which the symbol pass reads alongside everything else. It is
tiny, and it is only rebuilt when what it says changes: once a second for a
clock, not once a frame.

### Two styles

**Shape** draws the text large and picks its letterforms out of the falling
code — the time emerges as a silhouette made of rain. It works with any glyph
set, including the film's, because it only ever says which cells are
emphasised, never what they draw.

**Letters** writes one character per cell, at the rain's own scale. That needs
Latin glyphs, so it draws from a second atlas built the same way as a custom
glyph set. The rain keeps the film's glyphs while the message is in a typeface
anyone can read.

### How a word arrives

In letters style, `wordReveal=cursor` — the default — writes a word one
character at a time behind a falling cursor and erases it the same way, with
the leading character in the cursor's colour. That is how the film does it, and
it means the timings become guidelines: a long phrase is given longer to write
itself rather than being typed at a sprint. `wordReveal=fade` brings the whole
word up at once, which is easier to read.

Spaces inside a phrase hold their cells blank rather than leaving them to the
rain, so code does not fall through the gaps between words.

### Legibility

One slider, and the most interesting control here. It moves between two
behaviours that are both in the shader at once:

- at **0**, text is only brighter where rain is already falling through it — a
  message that surfaces and disappears as the rain sweeps over it
- at **1**, its cells are lit whether or not any rain is there, and the text
  holds steady

The held part has to be a floor rather than something added: by that point an
empty cell sits at `baseBrightness`, around -0.5, and adding to that just gives
a less negative number that still clamps away to nothing.

### Sizing

Shape style needs cells to make a letter out of — around **40 columns** before
a digit is readable, and more if you add seconds or the date. The panel says so
when the grid is too coarse for what has been asked for. Text wider than the
grid is shrunk to fit rather than clipped, and the date is a second, smaller
line so that adding it does not shrink the time.

## Clicking

Off by default. `clickRipples=true` makes a click send a ripple through the
rain. With `clickRipplesAtPointer=false` each click starts somewhere new at
random instead — always the same spot stops being interesting on the second
click. `clickRippleSpeed` multiplies how fast the ring travels; a slow ring is
given proportionally longer to live, so it still reaches the edge of the screen
before it fades. The ring takes its shape from the version's own ripples, or a
circle if that version has none.

The screensaver never sees a click — one dismisses it — so this is for the app
and the full screen view. There, a **double click** goes full screen and back.
Any key still leaves full screen, whatever the click settings are, so there is
no way to get stuck in it.

## Glyphs from any font

Besides the ten bundled atlases, the rain can be made of any typeface installed
on the Mac:

```bash
./build/preview --config "font=custom&fontFamily=Menlo&glyphs=ABCDEF0123456789"
```

or **Glyph set → custom** in the settings panel, which then offers a font
picker and a box for the characters. `fontFamily` also accepts the path to a
font file. Up to 256 different characters; repeats and anything the typeface
cannot draw are dropped.

### How it works

The bundled atlases are multi-channel signed distance fields, which is what
lets a glyph stay sharp at any size. Generating one needs curves, and CoreText
hands those over directly — so there is no font parser here, and TrueType,
OpenType, variable and system faces all work the same way.

Outlines are coloured by [msdfgen](https://github.com/Chlumsky/msdfgen)'s rule
(the colour changes at every corner), flattened to line segments, and sampled
into a **128-pixel cell** per glyph with a 4-texel distance range. The range is
shared with the shipped artwork because `msdfPxRange` is one uniform; the cell
size is not — the shader is told each atlas's own — so generated sets are drawn
at twice the resolution of the bundled ones.

Every glyph is placed at **one shared scale on one shared baseline**. Scaling
each to fill its cell would pack in more ink, but it makes a lowercase "l" as
tall as an "M", and text made of those letters unreadable. This is what makes
words and a clock possible later.

### How big a letter is

That shared scale is pinned to **cap height**, so capitals reach 67.7% of their
cell — measured off `matrixcode`, which is what one of the film's own glyphs
covers. Hitting that number is what makes written text sit *in* the rain rather
than beside it.

It used to be pinned to the font's declared ascent-to-descent band, and that is
why letters arrived too small. No font draws anything as tall as that band: it
has to hold accents and it leaves air besides. Measured over fifteen typefaces,
capitals came out at 42–62% of the cell (median 51%) and lowercase at 30–45%.
They now run 52–66% (median 65%). `messageLetterSize` and `clockLetterSize`
multiply it, because Latin letters carry more detail per glyph than the code
does and matching it exactly can read as shouting.

Pinning the *ink band* instead — always filling the cell — sounds better and is
not: how tall that band is depends on how far a typeface throws its ascenders
and descenders, so the letters themselves come out a different size in every
font. Cap height is what the eye compares.

Atlases are cached beside the settings file, so a set is built once and reused
— including by the sandboxed screensaver, which cannot reach the app's own
storage.

### How good it is

`make test-glyphs` reconstructs each glyph from its field the way the shader
does and compares against CoreText's own rasterisation of the same outline:

| Measurement | Single channel | Multi-channel |
|---|---|---|
| Whole glyph, 4× | 0.01% | 0.01% |
| Near corners, 16× | 0.490% | 0.474% |

The whole-glyph figure cannot tell the two apart, and should not be expected
to: at 4× a rounded corner is a couple of samples. Corners get their own
measurement because they are the entire reason multi-channel fields exist.

**At 64-pixel cells those corner figures were 1.860% and 1.796%.** Doubling the
cell improved both about fourfold — and closed the gap between them. Plain
single-channel is now within three percent of multi-channel, which puts the
format itself in question: every artifact this resolution was raised to fix
comes from the median of three channels disagreeing with itself, and a
single-channel field cannot have them at all. That is an open question, not a
decision.

### The spikes

The fault that actually mattered, and the one every measurement here missed
until it was looked at.

Nearly every letter shot a thin spike off itself along the line of one of its
own edges — horizontally from the bar of an "f" or "t", diagonally from the leg
of a "k". Letters made only of curves, "O" and "o", never did, which is what
gave it away: a smooth contour has no corners, so it gets a plain single-channel
field and none of the corner machinery.

That machinery is the **pseudo-distance**. To keep a corner sharp, a channel
past the end of its colour run stops measuring to the edge and starts measuring
to that edge's *infinite line*, so two channels' zero crossings meet at the
corner. But an infinite line is infinite: far out along the continuation of some
stroke, it still runs close by while the glyph is nowhere near, so the channel
reports a small distance where the truth is a large one. Where two channels do
it, the median climbs towards the threshold, and a ridge appears.

It never crossed the threshold — it reached **0.498** against a threshold of
0.5. So every check asking "is this sample inside or outside" saw a perfect
field. It did not need to cross: the shader's coverage function amplifies hard
around the threshold, so a ridge that merely approaches it is ink you can see.

The cure is that the extension is only ever needed near a corner, and a corner
is close to the outline by definition. Past the field's own range the value
saturates and carries no information, so refusing to extend there costs nothing
and leaves nowhere for a ridge to form.

`make test-glyphs` now asks how high the field climbs where it should be flat,
rather than which side of the threshold it is on.

### Artifacts, measured

Each glyph can be reconstructed from its finished field exactly as the GPU does
— bilinear sample, median of three, threshold at a half — and compared against
the true distance from the outline. Over fifteen typefaces the worst characters
were consistently the same ones, whatever the font: punctuation (`-` `.` `,`
`:`), acute angles (`x` `v` `w` `k` `z`) and thin stems (`1` `I` `l` `t` `f`).

At 64-pixel cells the worst of them reached 28 bad texels per thousand — Impact's
colon. At 128 the worst across every font tested is 11, and most sit at 3–6.
Thin strokes were only ever part of it: only Courier New and Avenir Next fell
below the two-texel floor that a distance field needs, at 1.30 and 1.46 texels.
Both now clear it comfortably, Courier at 4.11.

### Blank glyphs

Two of the fonts — `matrixcode` and `megacity` — contain a blank cell inside
their used range (index 4, a space in the source artwork). The original picks
it like any other glyph, so its rain shows an occasional hole.

This build skips those cells by default, which is a **deliberate difference
from the original**. `skipBlankGlyphs=false`, or the checkbox in the settings
panel, restores the original's behaviour.

`make test-atlas` re-derives each font's blank cells from the artwork and fails
if they stop matching what the renderer is told to skip.

The `holoplay` version is also out of scope — it needs a Looking Glass display.

Everything else in the original's parameter list works, including the intro
sequence (`skipIntro=false`), ripples (`operator`, `paradise`), thunder
(`nightmare`), the polar layout, slant, and glyph rotation.
