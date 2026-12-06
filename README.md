# Glyph Overflow

Digital rain for macOS — a screensaver and a standalone app, drawn in Metal,
entirely offline.

It began as a faithful native port of
[Rezmason's Matrix](https://github.com/Rezmason/matrix) and has since grown a
character of its own: a clock and messages written by the falling code itself,
a CRT to put it behind, depth of field, picture backgrounds the rain takes its
colour from, glyph sets built from any font on the Mac, and glyphs you can dive
into. The name changed
when it stopped being only a port — Rezmason's project is the Matrix digital
rain, and this is no longer only that. If that turns out to be the wrong call,
it can change again.

![The rain](docs/images/rain.jpg)

## Install

Requires **macOS 11 or later** — in theory. That is the oldest version the
code can be built against: every API in it exists on Big Sur, and the
compiler agrees. It has only ever been *run* on macOS 27, which is the one
Mac it was made on. Anything older is an honest claim rather than a tested
one, so if it fails on yours, that is worth an issue.

Two archives are published:

| Download | For |
|---|---|
| `GlyphOverflow-<version>.zip` | Apple Silicon |
| `GlyphOverflow-<version>-universal.zip` | Apple Silicon and Intel |

Both hold the same two things: **Glyph Overflow.app** and
**Glyph Overflow.saver**. Use either or both.

### Getting past Gatekeeper, once

These builds are ad-hoc signed rather than notarised — there is no paid
developer account behind them — so the first open is refused with an unhelpful
message. For each item, the first time only:

**Right-click** (or Control-click) → **Open** → **Open**.

After that it behaves normally. If you would rather do it in one command:

```bash
xattr -dr com.apple.quarantine ~/Downloads/GlyphOverflow-*/
```

Then drag the app to **Applications**, and double-click the saver to install
it. It appears in **System Settings → Screen Saver**.

[INSTALL.md](INSTALL.md) has the longer version, including what the screensaver
cannot do that the app can, and why.

## A quick tour

- **⌘,** in the app opens the settings; **Options…** in System Settings opens
  the same panel. The two sides keep separate settings.
- **⌘F** goes full screen, **⇧⌘F** covers every display.
- **Versions** — thirteen of them, from `classic` to `resurrections`,
  `paradise` and `nightmare`. Sliders show whatever the chosen version uses
  until you move one.
- **A clock and messages, written by the rain itself.** In glyph space, where
  the falling code spells them out as it passes, or as a shape the rain fills:

  ![The clock as a shape in the rain](docs/images/clock-shape.png)

- **Dive into a glyph.** Every glyph is a window onto a rain of its own:
  click one (Dive… in the settings, `dive=true`) and fly through its strokes
  into the rain behind, which becomes the screen. Scroll or pinch to zoom in
  and back out, or let it dive on its own. *Made of rain* keeps every glyph
  open all the time.
- **Faux 3D and colour.** Sheets of rain behind and in front, whose glyphs
  cover what is behind them, each with a colour of its own if you like.

- **Use it as the desktop wallpaper.** View → *Use as Desktop Wallpaper*
  (⇧⌘D) draws the rain behind your icons on every display, and remembers, so
  the next launch comes straight up that way. Clicks go through to the desktop
  as usual, and the drawing pauses whenever nothing can see it.

- **Presets** save a whole configuration under a name.
- **Links** — paste any URL from
  [rezmason.github.io/matrix](https://rezmason.github.io/matrix) and every
  setting in it is applied. Copy gives you one back, either as a web link or
  as the whole configuration, which is how a look travels between the app and
  the screensaver.
- **The Link-Fu Dojo** shows every setting at once, to read and to edit, and
  says what it cannot parse as you type. **Link Fu** next door explains what
  each name means.

  ![The Link-Fu Dojo](docs/images/dojo.png)
- **⌘Z** undoes the last thing you did to the settings, a hundred steps deep,
  from any window.

![The settings panel](docs/images/panel.png)

## Building

```bash
make          # the screensaver bundle
make install  # and install it to ~/Library/Screen Savers
make app      # the standalone app
make test     # the whole suite
```

Needs Xcode with the Metal Toolchain component
(`xcodebuild -downloadComponent MetalToolchain`). There is no `.xcodeproj` —
the `Makefile` drives `swiftc` and the Metal compiler directly, which keeps
the build to one readable file.

Everyday builds are arm64, because that is the Mac they are made on.
`make release` zips both bundles that way; `make release-universal` builds
each of them twice and joins the slices with `lipo`.

One test needs a checkout of the original beside this one — it runs
Rezmason's `config.js` in JavaScriptCore and compares its output against
ours, parameter by parameter:

```bash
git clone https://github.com/Rezmason/matrix reference
```

Without it, `make test-config` cannot run; the rest of the suite is
self-contained.

[docs/NOTES.md](docs/NOTES.md) is the long form: why each piece works the way
it does, what was tried, and what broke. It is the bulk of the writing here.

## Credits

**[Rezmason](https://github.com/Rezmason/matrix)** wrote the original, and the
debt is not small: the shaders, the parameter vocabulary and the thirteen
versions are theirs, and the whole thing is MIT licensed and given away. Read
their repository — the story behind the project is told there, and told well.

The glyph artwork derives from fonts by George Douros, Robert Pfeffer and
Teague Chrystie; the distance fields are encoded with Viktor Chlumsky's
msdfgen. Full attribution is in [LICENSE](LICENSE).

**Claude Opus 5** wrote nearly all of the code in here. This is a vibe-coded
project: months of conversation — try that, no, look at it running, that's
wrong for this reason — with Anthropic's model at the keyboard and me deciding
what it should be. [docs/NOTES.md](docs/NOTES.md) is the record of how that
went, including the parts that went badly.

## Licence

MIT, © 2026 Hugo Pipping, over Rezmason's MIT, © 2018. Both notices travel
with any copy — they are inside the bundles as well as in the archive. See
[LICENSE](LICENSE).

Published **as-is**, for free. There are bugs left in it and corners that
never got polished — it is a screensaver made for the pleasure of making one,
not a product with a support queue behind it. It runs, it has been used daily
on the Mac it was built on, and that is the whole of the promise.

An unofficial fan project. Not affiliated with, endorsed by, or connected to
Warner Bros. or the makers of the films.
