# Glyph Overflow — engineering notes

Why everything here is the way it is: what was tried, what it did, and what
changed as a result. Written as the work happened, so it is a record rather
than a reference — the reference is Link Fu, which lives inside the app and
describes every setting there is.

Start at the [README](../README.md) if you are looking for what this is or how
to install it. [PLAN.md](../PLAN.md) covers the original port's scope and
milestones.

## Requirements

- macOS 11+ in principle, macOS 27 in practice (see the note on the floor below)
- Xcode with the Metal Toolchain component:
  ```bash
  xcodebuild -downloadComponent MetalToolchain
  ```

There is no `.xcodeproj` — the `Makefile` drives `swiftc` and the Metal compiler
directly. That keeps the build to one readable file.

### Where the floor actually is

`DEPLOY := 14.0` sat in the Makefile from the first week of the port and was
never examined; 14 was simply the version of the day. When Xcode 26.6 arrived
it warned that a `Set<CGRect>` in the settings-panel tests needed macOS 15,
which raised the obvious question — is 14 even the right number?

The compiler can answer it. Typecheck every source file at descending
targets and the first thing to break is `GlyphSetWindow`'s open panel at
10.15: `allowedContentTypes` and `UTType.image` are both macOS 11. At 11, 12,
13 and 14 the whole tree, app target included, compiles with no errors at
all. So the floor the code really has is **11.0**, three versions below what
was being claimed.

One thing nearly hid it. The shaders were compiled `-std=metal3.0`, and a
Metal 3 library needs macOS 13 to load — so an `LSMinimumSystemVersion` of 11
would have shipped a bundle whose metallib could not open on the very systems
it invited. `Rain.metal` turns out to use nothing newer than 2.3 and compiles
clean there, so the standard came down to `macos-metal2.3` to match. The
frame it renders is byte-for-byte identical to the 3.0 one — same MD5 on a
capture at the same timestamp — so nothing about the picture changed.

Worth being clear about what this is: a compile-time claim. Nothing older
than the build machine has ever been run, and there are no `#available`
guards anywhere in the codebase, so the compiler's availability checking is
the only thing standing between old systems and a crash. It says 11 works.
Only macOS 27 is actually known to.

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

Two assets in `Resources/` are generated rather than drawn, and both are
committed so a normal build never runs the generator. `make clock-glyphs` cuts
the clock's alphabet out of the matrix code's, and `make blue-noise` grows the
tile the tube's static is made of. Neither is needed unless the derivation
itself changes.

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
Tools/            Generators for the two derived assets in Resources/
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

MIT asks one thing: that the copyright and permission notice travel with every
copy. So `LICENSE` carries both notices — Rezmason's and this project's — and
it is copied **inside both bundles** at `Contents/Resources/LICENSE` rather than
only sitting beside them in the release zip. Copy the `.saver` out of the
archive and hand it to somebody and the licence is still in it. The same notice
is in each bundle's `NSHumanReadableCopyright`, in the app's About box, and at
the foot of Link Fu.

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

## The rain as the desktop picture

**Between the wallpaper and the icons.** `View → Use as Desktop Wallpaper`
puts a borderless window on every display at one level above
`.desktopWindow`. That number is not a guess: the desktop icons are a window
of Finder's at `.desktopIconWindow`, twenty levels higher, so there is room to
sit above the picture macOS is showing and below everything drawn on top of
it. Measured on a running system, with the app in wallpaper mode:

```
     -2147483603  Finder            the icons
     -2147483622  Glyph Overflow    the rain
     -2147483624  Dock              Wallpaper-
     -2147483625  Wallpaper         Screen Saver Window
     -2147483626  Window Server     Display 1 Backstop
```

Which also answers a question that would otherwise need arguing about: it
draws *above* macOS 14's own screen-saver-as-wallpaper, so the two do not
fight — ours simply covers it.

**It ignores the mouse, and that is a trade.** `ignoresMouseEvents = true`
means clicking an icon, dragging a selection and the right-click menu all
still reach Finder. The cost is click-ripples: a click cannot land on a
window that does not take clicks. Taking them instead would have bought
ripples at the price of a desktop that no longer selects anything, which is
not a trade worth making for a picture you leave up all day.
`autoRippleEvery` still fires.

**It stops when nobody can see it.** Each window watches
`didChangeOcclusionStateNotification` and starts or stops its own view. A
full-screen window over the top, or a Space with no desktop showing, means
every frame is thrown away — and this is a laptop, and a wallpaper is meant to
be left on. The same reflex the screensaver already has, for the same reason.

**`.canJoinAllSpaces` and `.stationary`.** Without the first, switching Spaces
leaves the other desktops with the old picture; without the second, the window
slides during the switch animation, which a wallpaper must not do.
`hidesOnDeactivate` is off for the same kind of reason: the app is not
frontmost for most of a wallpaper's life.

**Displays come and go.** A lid closes, a monitor is unplugged, a resolution
changes — each leaves a window sized for a screen that no longer exists, so
`didChangeScreenParametersNotification` rebuilds the set, and only when the
frames have actually changed.

**Remembered, not installed.** Quitting takes the windows down but keeps the
preference, so the next launch comes straight up as the wallpaper with no
window. It does not add a login item: starting the app is still the user's
business, and a thing that installs itself to run at login should be asked
for rather than assumed. `applicationShouldTerminateAfterLastWindowClosed`
returns false while it runs, or closing the window that is not on screen would
take the wallpaper with it.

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

**Blurring the near columns is the one feature with a real price**, and it is
paid on the GPU where the table above cannot see it. Timed instead as
milliseconds a frame, over 800 frames at 1280x800:

| Configuration | Blur off | Blur on |
|---|---|---|
| volumetric, 80 columns | 4.2 ms | 6.2 ms |
| volumetric, 400 columns, density 3 | 10.5 ms | 15.3 ms |

About half again either way, because the grid is drawn once per band of depth
rather than once. The bottom row is the thing to know: 15.3 ms against a 16.7 ms
budget at 60 fps leaves very little room, so a four-hundred-column volumetric
rain with the blur on wants `fps=30`. Everything else has room to spare.

Resident memory is about 75 MB either way.

The view also skips drawing entirely when its window is covered or minimised,
rather than rendering frames nobody can see.

## The settings panel

Two conventions, both arrived at the hard way and both held to by
`make test-settings`.

**A setting that is doing nothing is dimmed, and still works.** Disabling a
control greys it *and* takes it away, and only the first half is wanted. Taking
it away makes every look a two-step job — switch it on, watch something you have
not configured yet, then fix it — while leaving it bright says a setting is live
when it is not. So a row that is not reaching the picture goes to 40% opacity
and stays fully adjustable: the value is stored and waiting. This also keeps the
panel honest under test, which drives every slider in the app by its real
target/action and used to skip the disabled ones — 28 of 62 went untested, and
which of them depended on whatever settings happened to be saved on the machine
running it.

**The extra-parameters box is a way in, not a display.** It starts empty and
stays empty; what you type is merged into the settings and the box clears again.
It used to show every setting with no control of its own and *replace* that whole
set on Return, so typing one parameter quietly removed the others. Then it went
on showing them — a screenful of names in a one-line field — and pressing Return
handed the lot back to the parser, including names this build had since retired,
which is how a focal-plane setting dropped long ago kept being reported as not a
setting. It shows nothing now. A name it does not recognise is said out loud
rather than stored in silence.

**Retired names are swept out as the settings are read.** `dofStrength`,
`focalDepth` and `focalRange` described a focal plane that `nearBlur` replaced;
`intro` is the old spelling of `skipIntro` with the value the other way round,
so it is turned round rather than dropped. Saved presets are upgraded as they
are read too — they are the longest-lived thing here, and they are what a reset
button measures against. A link from someone else still reports these names:
there the name came from outside, and saying nothing would be a lie.

**The Link-Fu Dojo shows the whole configuration, to read and to edit.** One
setting per line, with what it cannot parse named as you type rather than after
you apply. Link Fu says what each name means; this is where the practice
happens.

**Copy has two modes, and asks rather than announces.** *Web* is a
rezmason.github.io link, which cannot carry anything this build added — when
something has to be left out, the sheet says what and offers to copy everything
instead. *Everything* is the whole query string, which is the only thing that
survives the trip between the app and the screensaver: they keep separate
settings on the same Mac. A raw copy that names a picture says so, since each
side keeps its own copy of a chosen file and neither can read the other's.

**⌘Z, a hundred steps deep, across every window.** The whole configuration is
one query string, so the history is a stack of them and undo is "put the last
one back" — nothing recorded per control, and no way for the history to
disagree with the settings. One step per act rather than per change: a drag
writes its slider on every mouse-moved event, so changes to the same setting
while the mouse is down fold into the step holding the value from before the
drag. While text is being edited ⌘Z undoes the typing, as it does everywhere
else. Undo is also what made every window watch `Settings.didChange`: the panel
used to redraw only when it was the one doing the changing.

**A reset goes back to where you started.** Every row that has been changed is
marked and gains a `⟲`, and what that button restores is the preset the settings
came from — or the version's own value when no preset is loaded, or the built-in
default when the version says nothing either. Only the middle one used to exist,
so loading a preset, moving one slider and pressing reset threw the preset's
value away along with the change. It needs the panel to remember which preset
you started from, which nothing did: comparing the whole query string, as
`matchingPresetName` does, loses the match the instant one slider moves. So
`basePreset` is stored beside the settings rather than in them — it says where
they came from, not what the rain should look like, and never reaches a link.
The preset popup goes on showing that name once you edit, marked `(edited)`,
because otherwise nothing on screen says what a reset would reset to.

**Decimal places follow the range**, at about three significant figures of it:
whole numbers in the hundreds, one place in the tens, two around one, three
below. Sync jitter keeps four and Approach speed three, because their useful
values live in the first hundredth of the range; the four fade timers keep one
over a range of minutes. The box beside every slider takes any number typed into
it, so nothing is out of reach whatever is displayed.

**Five windows and a page.** The main page is the rain itself: version, the
sliders, the colours, and the two boxes for pasting a link or typing a parameter
by hand. Everything with a subject of its own has a window — **Messages**,
**Clock**, **3D**, **Faux 3D**, **Screen**, and **Glyph set**, which holds what
the rain is made of, the effect that colours it, and how a glyph is turned or
mirrored. The last of those exists because four popups and a text field sat at
the top of the main page and only two of them meant anything unless a glyph set
built from your own typeface was chosen.

One thing measured there, because it was visible and the cause was not. The
scale every glyph in a generated set shares is pinned to cap height, measured
from the outlines rather than read from the font. But "Å" is an uppercase letter
whose ink reaches well above cap height, so the tallest *capital* was the ring
and not the letter, and the whole alphabet shrank to make room for it: with ÅÄÖ
in the set an H covered 53.2% of its cell against 66.5% without them. It showed
as the rain being a fifth smaller than a message written into it in the same
face at the same size — the message had no accented capital in it. Cap height is
now measured only from capitals that survive being decomposed as a single
scalar, which is every plain letter in every alphabet and no accented one. Æ
stays, rightly: it is a ligature of two letters, not a letter with something on
top, and it is exactly cap height.

That window can also build a set from any installed family, in its real bold
face, at a chosen size — and it offers two ways to find characters worth using.
The system's Emoji & Symbols palette is one, and it has a catch: it offers all
of Unicode and knows nothing about the font in hand, so a character picked there
may be one the font cannot draw, and the atlas builder drops those without a
word. The other is a grid of what this font *actually has*, from
`CTFontCopyCharacterSet`. Either way the window says underneath how many
characters went in and how many were left out.

## What a link may say

Settings travel as a query string — the original's "link fu", and the same
names. A link can arrive from anywhere: a friend, the address bar, a typo, a
preset saved by an older build. So the rule is that **nothing in one may leave
the config in a state the renderer cannot survive**. A bad value falls back to
the default or is clamped into range, and the rain keeps falling.

That rule did not hold, and one case was not cosmetic. `numColumns=0` asked
Metal for a texture of height zero, and `numColumns=-1` for one of height
18,446,744,073,709,551,615. Metal does not throw when a texture descriptor is
impossible — it asserts, and the process is gone. One number in a pasted link
took the whole screensaver down with it.

Three things now stand in the way:

- **Every number has a ceiling.** Most settings named their own range; the rest
  had none at all, so `fallSpeed=1e309` stored *infinity* and every frame
  afterwards multiplied by it. Anything without a stated range is now clamped to
  a million either way — far outside anything meaningful here, and no honest
  value is anywhere near it.
- **The grid has a range of its own**, 1 to 4096 cells, because it is the one
  that sizes textures rather than describing a look.
- **And the grid is clamped again where it is used.** A config assembled in
  code — a preset, a default, anything built by hand — never passes through the
  parameter table at all, so the guard has to be at the point of use as well as
  at the door.

Checked by throwing 33 hostile values at all 180 parameters — empty strings,
`NaN`, `inf`, `1e309`, `-0`, `0x10`, Arabic-Indic digits, four hundred nines, a
four-thousand-character word — and asserting that every number in the resulting
config is finite and inside its bounds. Driven by reflection over the whole
config rather than by a list of fields, so a setting added next year is covered
the day it is added.

Then the same values are put through the renderer, because a sane config and a
sane *texture* are different claims. A failure there is not a red line in the
test output: it is the whole test binary aborting, which is its own
unmistakable signal, and is exactly what happens if the second clamp is removed.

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

**The copy always has the same name.** It lands at `background.<kind>` beside
the settings, because there is only ever one and leaving the old one behind
would hoard a copy of every picture ever chosen inside a container nobody
thinks to look in. That has one consequence worth writing down: choosing a
second picture of the same kind leaves the *path* exactly as it was. Decoded
pictures were cached by path, so the second choice was handed the first
picture's texture — the panel accepted the new picture, stored it, and went on
showing the old one, apparently stuck on the first picture ever chosen. The
cache is now keyed by what the file holds as well as where it is, its size and
modification date, and the entry for the picture that is no longer there is
dropped, so this cannot hoard a texture per picture either.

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
does to the picture on the way in. **Static** puts snow on the whole face, and
has a section of its own below.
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

### Static, and the tile it is made of

The first version of this added a hash of the pixel position to every pixel,
and at any setting it read as a faint grey fizz rather than as snow. Four
things were wrong with it, and all four had to be put right together.

**A tile, not a hash.** The values come from a 64×64 blue-noise tile grown by
`make blue-noise` and committed to `Resources/textures`, the same arrangement
the clock's alphabet uses. Blue noise holds the same values in the same
quantity as white noise — the same amount of error — arranged so that nearly
all of it sits at high frequencies, where the eye discards it. White noise
clumps at every scale, which is what made the old static read as mottling. And
thresholding blue noise leaves points that are *evenly spread* rather than
clustered, which turns out to be the whole trick at the sparse end.

The generator is Ulichney's void-and-cluster: scatter a tenth of the cells,
move the tightest cluster into the largest void until that stops changing
anything, then unpick the result and rebuild it, ranking every cell on the way.
Sixteen ranks go to a byte, so a correct tile is a permutation — all 256 values,
16 of each — which is the cheapest check that the algorithm is right, and the
render tests make it along with a check of the spectrum.

**A frame counter, not a clock.** The tile is walked forward by the golden
ratio each frame, which decorrelates it in time while leaving each single
frame's spectrum intact. The old hash added a float `time` to a value of
magnitude 43758; left running overnight that sum has fewer than a hundred
distinct fractional values, and the grain quietly coarsens. A `uint` count of
frames has no such horizon.

**A grain with a size.** One grain per screen pixel is below what the eye
resolves on a dense display, which is why the old static washed out however far
the slider went. `crtNoiseSize` sets it, in screen pixels, and the cell is 2.5
times wider than it is tall — the other half of what makes snow look like snow.
The beam sweeps horizontally and the signal has a bandwidth, so the picture
cannot change as fast along a line as it can down the screen, and real snow is
short dashes rather than round dots.

**A shape that moves with the amount.** One slider, and what it changes is not
only how much. Low down the static is signed and symmetric — an even grain on
the glass. As it rises a threshold rises with it until only the top sixth of
cells light at all, and those ramp to full: sparse bright specks on black,
which is what a picture arriving through a weak signal actually looks like.
Positive only up there, because snow is light landing on the picture rather
than holes dug out of it — and that is what stops it fogging the black, which
the old symmetric noise did to half of every dark frame.

It takes the phosphor's colour, since noise in the signal drives the beam and
the beam only knows one colour. The afterglow's own "the palette's" default
leaves it white, which is what a colour tube's snow is anyway; naming a green
or amber phosphor tints the snow to match.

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

### From the web fork, and back again

The web fork's tube was this one, ported to WebGL, and it grew a few things
there that have come home:

- **Lensing** (`crtLens`): each scanline is a little cylinder of glass. The
  picture is drawn in toward the band's middle and pinched at its edges, by a
  share of the band's own height, so it is faint on fine lines and plain on
  coarse ones, with a glint on each ridge's upper shoulder.
- **Vertical lines** (`crtVertical`): the tube on its side. Everything is
  worked out in the tube's own frame and `tubeFrame` swaps x and y on the way
  in and out, so the mask, the jitter, the rolling bar and the static turn with
  the lines while the curve, corners and vignette, symmetric in the swap, look
  as before.
- **Jitter in bands** (`crtJitterHeight`): rows that start late together,
  apart from the scanline spacing it used to be tied to.
- **Lines measured from a pixel's middle.** Fragment positions sit on half
  pixels, so at exactly two pixels apart every pixel fell halfway between a
  line's middle and its gap and came out the same grey: no lines at all.
- **Film grain** (`filmGrain`), the last pass of all and nothing to do with the
  tube, so it works with it off. Strongest in the mid-tones, faint over black.
  The main page's old "Film grain" was dithering all along and is called that
  now, as on the web.

The web's own defaults became **Adrian's CRT**, offered here as a built-in look
in the Screen window; this tube's defaults are unchanged.

### A raster that grows with the dive

With `crtRasterDive`, the scanlines and the mask are painted on the rain being
dived out of rather than on the glass: each line where it was when the dive
began, so they grow about the glyph flown into and run past the edges as it
fills the screen. They hand back to their own size as the rain inside the glyph
takes over (the share painted follows how much of the world behind has come
in). Grown lines are coarse lines, so their gaps darken toward
`crtScanlineDiveStrength` as they grow; at their own size a gap that dark would
be too much.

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

The panel itself is the one place they are presented differently. The
screensaver host gets a **sheet**, because that is what it asks for. The app
opens the same panel as **a window of its own**, movable, with its position
remembered. A sheet is bolted to the top of the window it belongs to, and macOS
lays a scrim over that window while one is up — so in the app a sheet both
pinned the panel over the rain and dimmed the very thing being adjusted. The
point of the panel is to move a slider and see the effect at real size, at
once, and a sheet is the one presentation that prevents it.

### A version's glint needs a glyph set that has one

`trinity`, `morpheus` and `bugs` all set `isolateGlint`, which asks for a second
atlas saying *which part of each glyph is the shiny part*. Exactly one glyph set
carries one: `resurrections`, whose `resurrections_glint_msdf` ships beside it.

Isolating the glint belongs to the **version** and the atlas belongs to the
**glyph set**, so any of those three against any other glyph set asks for
something that does not exist. The original has the same two tables and no guard
between them. Here the missing texture resolved to a 1×1 placeholder, which
reads as full coverage in every cell, and the screen filled with blown-out
streaks — a mean brightness of 0.60 where rain sits under 0.20.

So the glint is **switched off when there is no atlas for it**. Glinting off the
glyph atlas instead — the whole glyph glints — was tried and washed the picture
out at these versions' glint intensities of two and three. Without the atlas
there is no answer to which part of a glyph is shiny, and a version's palette
and rain are worth more than a guess at it.

### One blur, in two places

Both blurs in this build are the same method, and neither happens inside the
glyph. That is the whole story, and it took three attempts to arrive at.

**Why not inside the glyph.** The rain draws one glyph per grid cell, and a blur
tap that wanders out of the cell has to return nothing: the neighbouring cell of
the atlas holds an unrelated character, and sampling it would drag a piece of
some other glyph in. But the screen cell and the atlas cell are the same cell,
so light could never cross a boundary. Every blurred glyph was clipped to its
own square, and past about a third of a cell the squares tiled the screen. No
kernel fixes that — a blur has to spread light past the thing it is blurring.

**The method.** Whatever is to be blurred is drawn into a target of its own, at
half size, and given a separable Gaussian. Separable because a Gaussian is the
one blur that can be done as a horizontal pass and then a vertical one and come
out identical to the round kernel, turning a disc of r² taps into two lines of
r. Half size because the thing is about to be blurred, so the detail thrown away
is detail that would not have survived. Then it is added back: the blending is
additive, which is also why the order things arrive in does not matter, and that
is what allows the blurred parts to be pulled out of the main pass and put back
afterwards.

**A faux-3D sheet** is out of focus as a whole, so it is one such target.

**The volumetric mode** blurs by depth, and rests on a fact about this renderer:

```metal
float startDepth = randomFloat(float2(aPosition.x, 0.0));
quadDepth = fract(startDepth + u.time * u.animationSpeed * u.forwardSpeed);
```

`aPosition.x` is the column index and nothing else feeds that hash, so **every
glyph in a column shares one depth** and the column slides forward as a body.
A band of depth is therefore a set of whole columns — something that can be
drawn on its own and blurred as a picture, exactly as a sheet is.

Depth 1 is at the lens and 0 is furthest: `pos.z = quadDepth`, then a
translation of −1, then a perspective matrix whose third column ends in `-1`, so
`w = -z`. Worth writing down, because it was reasoned backwards twice.

There is no focal plane any more. Nothing in the distance blurs. A column blurs
once it is nearer than `nearBlurFrom` and goes on blurring the nearer it gets,
up to `nearBlur` — one threshold and one ramp.

`nearBlurCurve` bends that ramp without moving either of its ends. It is an
exponent of 3 applied to how far a band has come along the near range: −1 is a
cube root, so the blur arrives early and levels off; +1 is a cube, so it holds
back and gathers right at the lens; 0 is the straight line. The range stops
there because a harder bend leaves the first bands carrying no blur at all,
which puts the whole change into the last one and undoes the hand-over.

Both blurs stop at 1 on their sliders and accept up to 8 typed into the box
beside it. 1 is as much as anyone wants by hand, and it is soft rather than
gone: a near column is enormous on screen, so smearing one away outright takes
several times that. Nothing in the kernel minds — its tap count is capped, but
its spacing is always the radius over that cap and its width the radius over
three, so the Gaussian is sampled exactly as finely at 8 as at 1, at exactly the
same cost.

### Four bands that hand over

The near range is cut into four bands, and the bands **overlap by half their
width**. A column is always shared between two of them, and its share of each
rises and falls linearly across the same stretch of depth, so the two shares sum
to one and its light slides from the narrower blur to the wider one as it comes
on. Four bands therefore read as a continuous ramp rather than as four steps.

The ramps have to be *centred on the band edges*, not laid outside them. Laid
outside, two neighbouring bands both draw a column at full strength where they
overlap and it brightens as it passes.

The last edge is the exception, and is left as it is on purpose: it sits at the
lens, where there is no band beyond to take over, so a column fades out over the
final stretch and arrives at about three quarters of its brightness. The rain
already fades *in* from the far distance — brightness runs with depth — so a
fade out at the near end is of a piece with it. Closing it costs three lines and
made no visible difference.

The radius is in **screen pixels**, a share of the height, not in cells. This is
the unit that made an earlier attempt fail: a column at the lens is many cells
tall, so a blur measured in cells is a rounding error on its own size, and the
glyphs came out sharp with a faint halo. The perspective has already made a near
column large, so a screen measure needs no correction.

### What was tried and dropped

**Scatter as gather** — a proper circle of confusion per pixel, the textbook
depth of field. It was built, it worked, and it looked worse. Two structural
reasons: where a sharp glyph and a blurred one land on the same pixel the wider
disc wins and the sharp one is smeared; and sampling a large disc affordably
needs a shrunken buffer, which blocks at small radii. Bands have neither problem
— each is blurred in isolation and then added, so a near blurred column crossing
a far sharp one leaves it alone.

### Measuring it

Four checks, each with the injection that matches its claim:

- **It blurs.** Curvature over the lit parts, 0.65 of the sharp frame's. Drawing
  the bands without blurring them reads 0.75, and bands that tile instead of
  handing over read 0.77 — so the bar sits at 0.70. A band that is drawn and not
  blurred is not fully sharp either, because it is still drawn at half size.
- **The hand-over loses nothing it should not.** 73% of the frame's light,
  which is the deliberate fade at the lens and nothing else; a ramp wrong
  anywhere else loses or doubles far more.
- **It does not step.** This one needed three attempts at the *measurement*. The
  obvious way — let the rain move, watch the change from frame to frame — cannot
  see it: one column's step is a pixel or two against the enormous smooth change
  of columns growing as they approach, and tiled bands measure the same as
  handed-over ones. What works is to hold the scene completely still and **move
  the bands instead**, nudging `nearBlurFrom` a hundredth at a time, so
  consecutive frames differ only by the blur. Handed over: the worst nudge moves
  1.2× the typical one. Tiled: 10.7×.
- **Off is off.** With the threshold at the lens the frame matches one with the
  blur switched off outright, so nothing pays for a feature it is not using.

## Faux 3D

Flat sheets of rain behind and in front of the main one — **Faux 3D…** in the
settings panel, or `layer1=true`, `layer2=true` and `frontLayer=true` in a
link. A different kind of depth from the volumetric mode: sheets at distances
rather than a corridor of glyphs coming at you. Asking for sheets switches
volumetric off, since running both is neither.

Three switches and a switch for the section, the way the Screen window is
arranged. It used to be a popup counting the sheets behind — none, one, two —
which meant the far sheet could not be had without the near one. `layers=1|2`
still works and still means what it meant, so nothing saved before this has
changed.

Each sheet is a whole simulation of its own, with six controls: **size**
(smaller glyphs read as further away), **brightness**, **fall speed** (slower
reads as further away — the strongest cue of the lot), **drop spacing**
(sparser keeps a distant sheet from becoming a second wall of noise), **glyph
cycling**, and **blur**.

The scale knob reaches twelve on a sheet behind and the box takes twenty-four:
scale is the one control that buys a genuinely denser backdrop at a modest main
grid, and at every sheet wide open with a thousand columns neither the card nor
the processor is troubled.

Sizes are multiples of the main column count, not absolute numbers — set 80
columns, tune the sheets, then raise it to 200 and the stack stays in
proportion instead of quietly coming apart. Each row shows what the multiple
works out to.

It is cheaper than it sounds. The rain draws with additive blending and no
depth buffer, so a sheet is one more pass over the same pixels rather than a
second scene; its state textures are one texel per cell. Words and the clock
are written into the main sheet only, since a message repeated at three scales
is not a message.

### Glyphs that cover

The film's rain adds its light: a glyph in front of another simply sums with it.
With sheets at distances that reads wrong — a far glyph shows straight through
a near one. So, as on the web fork, a sheet's glyphs **cover** what is behind
them: `glyphOpacity` for the main rain and the sheets behind (1, once there is
a sheet behind to cover), `layer0Opacity` for the sheet in front (0.6). The
cover travels in the light's alpha and is drawn with an "over" blend, which is
why the sheets are now drawn back to front; at 0 it is the additive blend as
before.

How much a glyph covers is measured after the contrast, not from its drop: a
fading glyph goes dark well before its drop's brightness reaches nothing, and a
dark glyph should not blot out the rain behind it. It covers
wholly while it can clearly be seen, however dim its sheet, and turns
see-through only in the last of its fading.

The sheets' defaults are the web's now too (the sheets behind at three and six
times the columns, the nearer of them dimmer and slower), and the bloom's high
pass eases in below its threshold instead of cutting off hard.

## Words and a clock

The rain can be made to say things. **Messages…** and **Clock…** in the settings
panel, or `clock=true` and `words=…` in a link.

Both come from one mechanism. The rain is a grid of cells — everything the
simulation does is per cell, one texel per cell in its state textures — so text
in the rain is a matter of deciding, for each cell, whether it belongs to a
letter. That grid is rasterised on the CPU with CoreText and uploaded as a
small texture, which the symbol pass reads alongside everything else. It is
tiny, and it is only rebuilt when what it says changes: once a second for a
clock, not once a frame.

### Two patiences, and what each is for

A phrase written by the rain waits on drops it does not control, so it needs a
deadline. There are two, and they answer different questions.

**Twenty seconds, and nothing has landed at all.** The phrase never found
anywhere to be written, so it is dropped. Nothing was ever on screen, so
nothing visibly disappears. This is housekeeping: an active phrase holds the
cells it means to occupy, so one that can never be written would reserve a
strip of the screen for ever and the list of them would grow without bound.

**Two minutes, and some of it has landed but not all.** What arrived is taken
to be the phrase: it holds, corrupts and fades like any other, and the
characters that never came stay dark. This is the case a horizontal phrase
falls into, because it needs a drop one row under *every* cell it covers and a
column whose drops keep missing that row can hold the whole thing open.

Neither has anything to do with a phrase being too long for the screen — that
is settled when it is placed, and a phrase is never given somewhere it cannot
fit.

The first of these used to apply to horizontal phrases whatever state they were
in, because `advanceHorizontal` never marked one as anchored: every horizontal
phrase was deleted twenty seconds after becoming due, usually in the middle of
arriving. Measured under per-column rain, seventeen characters took better than
sixteen seconds to be written, and the phrase was taken off screen — all seven
lit cells in a single frame — four seconds later.

### Waiting for the intro

Text waits for the opening sweep to finish passing. It did not, and that was a
bug worth naming: with the intro on, the clock and the first messages were
already sitting there while the wall of rain was still on its way down the
screen — which is the one moment the effect is meant to be about the rain
arriving. Measured with the gate taken out again: 774 message cells and 227
clock cells lit mid-sweep, and twenty phrases started before the sweep was
over.

The moment the sweep ends is worked out from `introFragment`'s own arithmetic
rather than guessed. It gives a column an intro time of
`(simTime + offset) * fallSpeed / numRows * 100` and switches a cell on once
that passes `1 - y / numRows`; the offsets are bounded — up to -4 from the
random term and -2.5 to -4.5 from the shaped one — so -8.5 is the latest any
column can start, and everything is on by
`numRows / (100 · fallSpeed) + 8.5` in simulation time. The renderer hands that
moment to the text director, which is why the director itself knows nothing
about shaders. A rain that never falls has an intro that never finishes, so a
`fallSpeed` of zero or less means no wait at all rather than text held back for
ever.

`introWritesMessage=true` is the one exception, and it is the reason the wait
is worth having rather than merely correct. The intro sends a few drops down
ahead of the rest — one dead centre, one three-quarters across — and with this
on, the first of them writes the first message onto an otherwise empty screen.
Only the first: the messages after it wait their turn, and the clock waits
regardless, because a time fading up through falling code is not a time anyone
reads.

It is locked to that column, and that lock is the whole feature. Left to pick
its own place the message was written by *a* drop rather than *the* drop — it
appeared off to one side while the first drop fell somewhere else, which is not
the shot. So the one message the intro writes is written **downward in the
intro's first column**, whatever `messageOrientation` and `messagePlacement`
say. Both overrides are the same point: a phrase across needs a drop in every
column it covers and during the sweep those columns are not falling yet, and a
placement is a choice about where a message goes when this one has no choice to
make. In shape style there is no drop doing any writing, so the message still
arrives early but arrives the way a shape does.

### Two styles

**Shape** draws the text large and picks its letterforms out of the falling
code — the time emerges as a silhouette made of rain. It works with any glyph
set, including the film's, because it only ever says which cells are
emphasised, never what they draw.

**Glyphs** — called `letters` until it was called `glyphs`, and links saying so
are still read as meaning the same thing — writes one character per cell, at the
rain's own scale. That needs
Latin glyphs, so it draws from a second atlas built the same way as a custom
glyph set. The rain keeps the film's glyphs while the message is in a typeface
anyone can read.

### How a word arrives

In glyphs style, `wordReveal=cursor` — the default — writes a word one
character at a time behind a falling cursor and erases it the same way, with
the leading character in the cursor's colour. That is how the film does it, and
it means the timings become guidelines: a long phrase is given longer to write
itself rather than being typed at a sprint. `wordReveal=fade` brings the whole
word up at once, which is easier to read.

Spaces inside a phrase hold their cells blank rather than leaving them to the
rain, so code does not fall through the gaps between words.

### Punctuation, written downward

A clock can be written down a single column, and both of its marks are drawn for
a line rather than a column.

A full stop sits on the baseline. Along a line that separates two numbers; down
a column it sits *under the digit above* rather than between two. That is not a
matter of taste — measured in the atlas, the full stop's ink centres on 54 of
64 while every digit centres on 31.5, so it is more than a third of a cell adrift
of where a separator belongs. A colon's two stacked dots have the opposite
problem: in a stack of digits they are simply two more things stacked, saying
nothing about division.

Unicode keeps a block for exactly this — **Vertical Forms, U+FE10–FE1F** — whose
vertical colon lays the two dots side by side, and fonts switch these in through
the OpenType `vert` feature. Japanese vertical setting does the same sort of
thing by moving 。 and 、 out of the baseline into the top-right of the em box.

So the clock's alphabet grew from twelve marks to fourteen, and both new ones
are still the film's own code rather than anything borrowed:

- **`·`** is cell 19 of the matrix code atlas — a single mark already centred on
  the very line the digits are centred on. Nothing had to be moved to make it
  fit; it was measured to check, and it lands within a tenth of a pixel.
- **`︓`** is the clock's colon turned a quarter. Rotating a multi-channel
  distance field is safe for the same reason flipping it is: a rotation is a
  rigid motion, so every channel's distances move together and stay consistent.

The substitution happens only in the vertical layout, and is one character for
one, so no count or offset anywhere downstream moves. Only the clock's own code
atlas is built with these, so drawing **falls back to the upright mark** when the
atlas cannot supply the vertical one — a typeface named in `clockFont` will have
the middle dot, since every Mac font does, and almost certainly not the turned
colon, and an empty cell would be a hole in the middle of the time.

`Tests/AtlasAudit` measures all of this against the shipped PNG rather than
against intent, since it is geometry: where each mark's ink centres, and whether
the upright colon is taller than wide while the turned one is wider than tall.

### How many clocks

`clockEvery` is a **rate**, the way `messageEvery` is: a clock becomes due every
so many seconds and goes up as soon as there is somewhere to put it, whatever
became of the one before. It used to be a wait — the timer did not start until
the previous clock had finished fading — so a long stay and a short gap gave you
one clock rather than the screenful they plainly ask for.

**Nought is not a rate and never was.** It means what it has always meant: one
clock, always on, replaced the moment the last has gone. That is what a clock is
usually for, and it is the default.

Three things keep the crowd honest. A clock whose position is settled in advance
— centred, top, bottom, or horizontal — has exactly one place to be, so a second
one is refused those cells and stays due until the first has left; asking for
another every three seconds cannot mean another on top of it. A clock that never
finds its rain gives up, on the same patience a phrase has, rather than holding
its cells for ever. And there is a hard ceiling of sixteen, which exists because
taking the nought rule out to see what the tests would say produced no answer at
all: a clock still waiting for rain holds no cells, so nothing refuses it, and a
gap of a hundredth of a second made one every frame until the run stopped
finishing.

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

### Where a phrase lands in 3D

In volumetric mode a phrase is written down one column, and a column's distance
is decided by the column alone — the shader draws it from `rand(vec2(x, 0.))`.
So **which column a phrase lands in is how far away it is**, and choosing that
column well is the whole of this.

With a ninety degree field of view the projection reduces to `f = 1`, and the
rest follows from two lines:

```
screenX = x_world / (aspect · (1 − depth))
screenY = y_world / (1 − depth)
```

Both edges of the frame therefore close in as a column approaches. Three bounds
come straight out of that, and together they are the whole safe area:

| bound | rule |
|---|---|
| on screen, across | `\|x\| ≤ 0.9 · aspect · (1 − depth)` |
| the phrase fits, down | `depth ≤ 1 − cells · spacing / (0.9 · rows)` |
| big enough to read | `depth ≥ 1 − 1 / (floor · rows)` |

The two ends fail for quite different reasons, which is why only one of them is
really a bound. Near the lens it is geometry: past the fit line the phrase is
taller than the screen and you are reading two letters of eleven. Far away it is
only dimness — the shader scales brightness by depth itself — so a distant
phrase is small and faint but perfectly legible, and rather the point of a
corridor. The size floor is a preference rather than a fact, so it is worth a
thousand to one against and no more: where nothing clears it, a small phrase
still beats no phrase.

On the panel that distance reads **backwards on purpose**: 1 is the lens and 0
is the far wall, but nearer belongs on the left, so the knob is mirrored and the
stored value is not. Links and presets are untouched, and the settings tests
drive the knob to both ends rather than to the middle — where a mirror is
indistinguishable from no mirror.

The requested distance is **brought back to what the phrase can occupy** rather
than refused. Asking for 0.9 with a twenty-cell phrase asks for something that
cannot be drawn, and the old code answered by never anchoring at all — which
from the front looks exactly like a slider that does nothing.

#### Score the drops, do not filter for them

The old way round fixed a row when the phrase became due and then waited for a
drop to arrive at *that* row in a column that also passed the distance test.
That is rejection sampling with a wretched acceptance rate, and it is why
phrases in the corridor were so rare — on most frames not one of the handful of
drops on screen was in the right row.

So it is turned around. The drops that exist this frame are the candidates, each
is scored, and one is drawn in proportion to its score by
[weighted reservoir sampling](https://doi.org/10.1016/j.ipl.2005.11.003) — one
pass, one candidate held, nothing allocated. Written as a race between
exponentials (`−ln u / w`, keep the smallest) rather than the more familiar
`u^(1/w)`, which underflows to exactly zero for small weights and then cannot
win even when it is the only candidate there is.

The score is where the column sits in the distance band, softly, multiplied by
how near the middle of the *screen* it is — sharpening as it approaches, because
a near column off to one side is both enormous and halfway out of frame. An
earlier version measured "centre" on column index, which in a corridor is a
random scatter across the picture: the middle of the grid is only the middle of
the view for something far away.

#### Holding out

One thing the weights alone could not fix. Near the lens there are genuinely few
places and far away there are always plenty, so a phrase that takes the best
thing going on the frame it becomes due takes a distant column nearly every
time — not because the weights say so, but because on most frames that is the
only thing there is. Measured: asking for 0.75 and landing at 0.65.

So a phrase holds out. For the first moments only a good place will do; the
longer nothing turns up the less it insists, until by half its patience it takes
whatever the band allows. Waiting costs nothing, since nothing is drawn wrong
meanwhile. With it, asking for 0.25 and 0.75 lands phrases at 0.23 and 0.67,
gathered about those distances rather than smeared across the band.

An availability correction — dividing the weight by how many places exist at
each distance — was tried first and removed: principled, and worth nothing once
phrases hold out, which the measurements said plainly enough.

### Sizing

Shape style needs cells to make a letter out of — around **40 columns** before
a digit is readable, and more if you add seconds or the date. The panel says so
when the grid is too coarse for what has been asked for. Text wider than the
grid is shrunk to fit rather than clipped, and the date is a second, smaller
line so that adding it does not shrink the time.

### The frame-rate counter

`fpsCounter=true` puts a frame-rate readout in a corner — `fpsCorner` picks
which (`topRight`, `topLeft`, `bottomRight`, `bottomLeft`), `fpsSize` is how
tall a digit is as a share of the screen, and `fpsInset` is how far in from the
corner it sits, counted in the counter's own glyphs. It is set in the clock's
face and the clock's colour, which is why it lives with the clock in the panel.

**Two counters, one setting.** In flat rain and behind faux-3D sheets it is
written into the grid the way the clock is — the rain's own glyphs, the clock's
atlas, a cell per digit, in the world rather than on the glass. `fpsInset`
counts cells there and `fpsSize` means nothing.

**In the corridor it cannot be grid text.** The first version wrote it into the
rain's grid like the clock, and that works only while the rain is flat. In the
corridor each *column* takes its depth from a hash of its own x, so a
horizontal string spans columns at three different depths: the counter was not
misplaced in 3D, it was torn into three digits scattered at three distances,
each drifting towards the lens and wrapping. The clock's answer there — write
it down one column — is no answer for an instrument that has to stay put.

So *there* it is its own render pass: four vertices, its own rectangle,
sampling the clock's atlas through the same `sampleGlyphCoverage` the rain
uses, sized by `fpsSize` because a grid cell has no size on screen once the
rain has depth. It is
encoded after the colouring pass and before the CRT, so scanlines, curvature
and phosphor all reach it and it reads as part of the picture. Additive, like
every other glyph in this app.

The reading is smoothed over about half a second and held for another half
before it changes — not for the renderer's sake, which now pays the same
whatever the number is, but because a figure flickering between 59 and 60 sixty
times a second cannot be read at all.

### The performance box

The web's performance overlay, in the app only: **P** shows and hides a box in
a corner of the window (View › Performance Box Corner picks which), in the
colour of the drops' tails worked out the web's way. It gives the frame rate
and the slowest 1 in 100, the time between frames and the app's own work on
each, the graphics card's time on each part of a frame, the drawable and the
size the rain is drawn at, the rain's columns, glyphs and sheets, and the dive:
in or through, its zoom, how many arrivals deep, and how big the world behind
the chosen glyph is drawn.

**Metal's own times, not a guess.** The web asks the browser for timer queries,
which a browser may not offer, and has a bottleneck test that changes one thing
at a time to infer what holds the frame back. Here, while the box is up or a
recording runs, the renderer cuts the frame into a command buffer a part —
state, dive world, rain, bloom, colour, tube, grain — and each buffer reports
when the graphics card started and finished it. That says outright what the
bottleneck test guessed at, so it is not ported. Hidden, nothing is cut and
nothing timed: the frame pays one clock read.

**R** records (up to two minutes), and Copy summary, Copy all and Save… hand
over the same report as the web's: the Mac, its chip and its thermal state, the
settings as a link, the frames' spread, each part's graphics and encoding time,
the frames by dive phase, the twelve worst, and what happened — dives,
arrivals, backing out, clicks, the wheel, pinches, keys, window changes, and
each setting changed by name and value. The screensaver gets none of it.

### What a dive costs, and the lean shader (8 Dec)

From the web's 8 Dec round, measured here at 4K on an M1 with the offscreen
capture (600 frames each, wall time):

- **The one-glyph mask** (`diveGlyphMask`). Before the world behind the chosen
  glyph is drawn, the chosen glyph alone is drawn into a small two-channel
  mask inside its own cell; the world then skips every pixel outside the
  strokes, where it is never seen; and the sheets behind skip what the strokes
  cover wholly. 10.7 s → 10.0 s mid-dive with Stop in a dive, about 3% from
  the mask alone; the picture the same. The mask is the main rain drawn once
  more with its own vertex shader: a first try with a screen pass worked its
  coordinates out slightly differently, and late in a dive (front rain off)
  whole strokes were masked out and the world went missing there.
- **Stop in a dive** (`diveSheetsStop`, 3%). Late in a dive the chosen glyph
  covers nearly the whole screen; once less than this share can still show
  the sheets behind, they fade out over half a second and are not drawn.
- **Each layer's resolution**. The sheets behind drawn small and stretched up
  (`sheetResolution`, or each its own): at a half, 7.2 s → 6.1 s with two
  sheets, softer as the web's are. The world inside the glyph
  (`diveWorldResolution`) drawn small into a corner of its texture, eased to
  full as the glyph fills the screen: within the noise here, since the mask
  and the scissor already keep the world to the glyph's few pixels; late in
  a dive, about 3%. The world's own sheets (`diveWorldSheetResolution`) are
  drawn first into a smaller picture of their own and laid in under the
  world's rain: about 3% at a half. Not with the colour system on.
- **The lean shader** (`leanShader`). The web writes each layer's fixed
  settings into its shader source; Metal's equivalent is function constants.
  The rain's two fragment functions take seven (dive, made of rain, the sheets'
  own rain, volumetric, polar, the debug view) set from the config when the
  pipelines are made, and the compiler drops the code they switch off. The
  renderer is rebuilt on every change of settings, so they never go stale.
  4.6 s → 4.1 s plain, 7.0 s → 6.2 s with two sheets; the picture identical.

## A repeat is a frequency

**The characters box weights the rain.** "0111" gives one cell of nought and
three of one, so the code comes down three parts one to one part nought — and
spaces count, several of them thinning the rain out. It used to dedupe, which
made frequency impossible to say and quietly turned "0111" into "01". The atlas
now takes the characters as typed, which costs a cell per repeat out of the 256
a set holds and needs no other machinery: the rain already picks a cell at
random, so repeating a cell *is* the weighting. Newlines are still dropped, on
the grounds that a return in a multi-line box is a way of arranging text rather
than a character anyone means to see falling.

## How far behind the drop a letter lands

**`messageWriteDelay`, in cells.** At 0, the default, a letter appears the
instant the drop leaves its cell — the rain's own timing. With a delay the cell
goes on cycling as ordinary code for a moment after the drop has gone, and only
then turns into the letter, so the rain leaves the message behind rather than
writing it. Counted in cells rather than seconds, so a faster fall makes the
same delay pass quicker.

The measurement that made this work: with the delay set and the phrase written
by a sweeping line of cursors, every character lagged by exactly the right
number of rows *except the first*, which arrived on time regardless. The anchor
was writing character one at the moment the drop reached the top cell — before
it had passed anything. The anchor binds the phrase to a drop; it has no
business writing a letter, unless the delay is nought and "the moment it moves
on" is now. The clock in glyph space anchors the same way and had the same
correction.

## The same bug survived its own fix

**A cursor is G *and* B.** G carries the cursor flag; B says the column has
been switched on. The intro sweeps columns into life one at a time, but the
raindrop pass computes a cursor for every cell whether or not its column is
showing anything — so during the sweep there are cursors in columns that are
still black, and a phrase anchored to one of them is written by a drop nobody
can see.

That was found and fixed once. It was fixed in `debugRaindropCursors`, which
only the tests call, and the live readback went on reading G alone — the rule
having been written down twice, in two places, with a comment explaining it
attached to the copy that was already right. The symptom came back exactly as
described the first time: sometimes the first message is written before any
rain has fallen.

There is one function now, `isCursor`, called by both readbacks, and the rule
is checked directly rather than through a rendered frame — because a frame
check would not have caught this. Both paths produced correct-looking frames
in most conditions; what was wrong was that only one of them knew the rule.

## Three ways a space went wrong

Spaces are cells like any other, and each of these was a place where they were
treated as a special case that did not need to obey the rules.

**A trailing space never arrived at all.** The fix below stopped an unwritten
space from showing — and a phrase finishes as soon as its *letters* have
landed, because a space draws nothing for a drop to reveal. Writing stops at
finishing, so the last space, which is always still under the drop at that
moment, stayed unwritten for ever and its cell was never cleared. The message
ended with code falling right up against its last letter. The spaces are
settled after the letters now, each one as soon as no drop is standing in it:
the message is the whole line, spaces included, and the gaps at its ends are
what separate it from the code around it.

**A space was shown before its drop arrived.** `rainWritten` gave an unwritten
space full brightness — the thinking being that a space has nothing to show, so
nothing is lost by showing it. But a space *is* a hole in the rain, and one
punched beside a drop that has not passed yet reads as the rain breaking. It
was worst at the end of a phrase, where a trailing space blanked its own cell
while the drop was still standing on it. An unwritten cell now shows nothing,
space or not.

**A space never corrupted.** The blank branch sat above the corrupted branch,
so a space stayed a hole for ever while every letter around it turned back into
code. Corruption is the phrase handing its cells back to the rain; a space has
cells to hand back like anything else. The two branches are the other way round
now.

**And a corrupted cell drew a blank first.** A cell showing a letter does not
cycle, so the symbol pass parks the *letter's* index in the channel where a
glyph index normally lives. The moment the letter corrupted, that stale index
was drawn as though it were a rain glyph — landing wherever it landed, blank
cells included, until the cycle next came round. With `skipBlankGlyphs` on this
was the one glyph in the picture that never came from the usable table. A cell
arriving back from text now picks a proper glyph immediately.

## Ripples

**Ripples…** in the settings panel. Two different things are drawn here.

The **ring** is this app's own: one expanding hoop of lit cells in the rain's
grid, one cell thick, fading as it goes. It takes its shape from the version's
own ripples, or a circle if that version has none.

The **wave** is Rezmason's, lifted out of the mirror effect — `sin(t·40)/t`,
where `t` is the distance from the centre minus how far the front has
travelled. That is a sinc, so it is not one ring but a *train* of them, loudest
at the front and falling away as 1/t on both sides; and it is used twice over,
to nudge where the picture is sampled and to lift its brightness. The two
together are what make it read as water rather than as a lit hoop.
`clickRippleStyle=ring|wave|both`, and `clickWaveStrength` scales both halves
together, so turning it down gives a gentle swell rather than a weak pulse.

**It travels, by default.** `sin(t·40)/t` is a sinc, and a sinc is not zero
anywhere: the instant a click lands, every pixel on screen is already ringing.
Faithful to the original, and it reads as the whole screen being struck rather
than one place on it. `clickWaveTravels=true` — the default — carries the same
ringing in a Gaussian window about a tenth of a unit wide that sits on the
wavefront, so the disturbance starts at the click, moves outward, weakens as it
spreads (the same energy around a growing circumference) and then fades out
over a lifetime and stops being drawn at all. Set it to `false` for the film's
own behaviour.

One deviation follows from taking it out of the mirror. The original ripples
the code alone, over a still webcam image; this is drawn over the finished
frame, so it ripples whatever the effect drew, background photograph included.
Water over the glass rather than water in the code — the better answer once
there is no camera to be the real layer behind it. It is its own render pass,
and it is not encoded at all while nothing is rippling, so it costs nothing to
leave switched on.

**What sets one off.** `clickRipples=true` answers a click, and
`clickRipplesAtPointer=false` starts each one somewhere new at random instead —
always the same spot stops being interesting on the second click.
`autoRippleEvery` is seconds between ripples that set themselves off with
nothing clicked, jittered a fifth either way so they do not arrive like a
metronome. That last one matters more than it looks: **the installed
screensaver never sees a click**, because one dismisses it, so an interval is
the only way it can ever show a ripple. Clicks are for the app and the full
screen view, where a **double click** goes full screen and back. Any key still
leaves full screen, whatever the ripple settings are, so there is no way to get
stuck in it.

`clickRippleSpeed` sets the pace of both kinds. A slow ring is given
proportionally longer to live, so it still reaches the edge of the screen
before it fades; the wave needs no such help, since its own 1/t falloff ends it.

## A colour of its own

Each sheet of rain can have a colour of its own — `mainTint` and `mainTintHue`
for the main rain, `layer0Tint`/`layer1Tint`/`layer2Tint` and their hues for
the sheets — and each **cell** can ask for one. Ported from the web fork, where
it was rebuilt so the dive could go into a golden glyph and Agent Hunter could
light its beacons.

The palette pass colours light by how bright it is, and that is the only colour
the picture has ever had: there was nowhere to say "this light is gold". So a
second picture is drawn beside the light, in the same draw (a second colour
attachment): every pixel holds hue × amount × the light it is for. Because it is
drawn, blended, blurred and scaled exactly as the light is, it goes wherever
the light goes — through a blurred sheet, into the bloom — and at the end the
palette pass turns each pixel's share of its light to its hue, keeping how
bright and how white it is. A glyph keeps its own colour, and so does its glow.

A cell asks through its effect state: B names an entry of a table of sixteen
colours (0: its sheet's own) and A says how much. Nothing writes those yet but
the dive, which reads the chosen glyph's entry so its front rain and lasting
glow keep that colour.

None of it costs anything unless something asks for a colour: with every amount
at 0 the renderer builds the plain pipelines and allocates no second picture,
and the frames are byte for byte what they were.

## The dive

From the web fork: **every glyph is a window onto a rain of its own.** Click one
and the camera flies into it, through its strokes, out into the rain behind,
which slows to rest at its usual size — a screen like the one it left. Click
again and go on; scroll or pinch to zoom in and back out; or let it dive on its
own (`diveAuto`), which is the only way the installed screensaver, which never
sees a click, can. **Dive…** in the settings panel.

### The flight

The rain on screen is a plane at distance 1 from the camera; the rains behind
the glyphs a plane at distance C (`diveColumns`: that many of their columns
fit across a glyph when the dive begins). The path is planned in the logarithm
of the zoom, so the glyph grows at a steady rate rather than lunging at the end;
the rain behind rises toward its rest in a smooth curve tuned so it never
outgrows the glyph before going through. A click part way in re-plans from
where the camera is, and the two paths are blended over a short span so its
speed and heading carry on instead of jerking.

The camera aims not at the glyph's middle but at the deepest point of its
strokes — worked out once for every glyph when the rain is made, by a distance
transform of the atlas sampled the way the shader samples it — so it always
goes through stroke, never through the gap between two. Letters of the messages
and the clock are glyphs too, with tables of their own.

### Two real rains, and the rest worked out

Only two rains are simulated: A, the one on screen, and B, the one behind the
glyph being dived into, each with its own seed. The rains in all the other
glyphs are worked out in the shader on the spot from a clock and a seed, as the
raindrop pass would work them out. Arriving, A and B swap their state and B is
dealt afresh, so the rain arrived at simply *is* the main rain again — and
backing out swaps them back, with A reseeded as it was and the glyph come
through put back as the glyph it was.

While the glyph is still to be gone through, B — with faux 3D sheets of its own —
is drawn first into a picture of its own, the world, and the main rain shows it
through the chosen glyph's strokes. It is drawn only inside that glyph's cell on
the screen, the one place it can show; that alone took 7 to 10 percent off a 4K
frame mid-dive. Drawing it at lower resolution as well, as the web can, saved
about one percent more, within the noise, and is not here.

### The front rain

What the chosen glyph shows first is not the world behind but **the rain it is
made of**: the rain every glyph shows once open, glued to this one as the camera
nears, its own glyphs opening onto rain in turn as they grow. The world behind
comes in as the glyph loses its own colour (`diveColourFrom`, `diveColourTo`,
`diveInnerAt`); the front rain is flown through and fades, lingering a moment
over the rain arrived at, while the glyph's glow washes over it
(`diveGlowFade`). In polar it runs straight in the glyph's own frame, turned by
how the curve turns at the glyph.

### Made of rain

`madeOfRain` keeps the glyphs open all the time, dive or not: every glyph lit
where its small rain's drops are and dark where they have gone, over a glow of
its own colour. The faux 3D sheet in front is made of rain by default
(`layer0Rain`), and in a dive the sheets behind open onto rain as they grow
(`diveSheetRain1`, `diveSheetRain2`).

### Coordinates

The web counts y up; here the rain's uv and its state textures count it down
(row 0 at the top), and the dive was ported in this app's own terms rather than
flipped at the edges: cells down, the screen's square ("vUV") down, polar's
warp written from this app's own `getUV`. The camera works on the flat picture
and the curve is put on after, so in polar the dive is the same flight with the
rain bent round it.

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

The default set is **A–Z, 0–9 and about thirty ASCII marks**. No lowercase:
the rain is one glyph per cell at one size, so lowercase letters sit at half
the height of the capitals beside them and read as gaps rather than as
characters. The marks are deliberately ASCII, because a rarer character is a
coin toss on whether a given family has a glyph for it, and one the font cannot
draw is quietly left out — a default that silently shrinks depending on the
typeface is not a default.

`glyphBold` is **on** by default. A regular weight at the size a column of rain
gives a glyph is thin enough to vanish into the background, and the film's own
code is heavy; bold is what makes a generated set sit in the rain rather than
beside it. It names the family's real bold face rather than thickening
outlines, so a family without one is left as it is.

**Saved sets.** A set worth assembling is worth keeping, and retyping thirty
marks is nobody's idea of a good time — so the Glyph set window has a **Saved
sets** popup with Save and Delete beside it. These ride on the same
prefixed-preset machinery the Screen window's looks use, and the prefix matches
exactly one setting, `glyphs`, because every other glyph setting is spelled
`glyph…` and not `glyphs…`. Loading one therefore replaces the characters and
nothing else: the typeface, the weight and the size it happened to be saved
beside stay as they are.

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
