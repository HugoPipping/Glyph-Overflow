# Glyph Overflow

Digital rain for macOS. Two things are in this folder, and you can use either
or both.

Free, MIT licensed, and given away as-is — there are bugs left in it and
corners that never got polished. Nearly all of the code was written by Claude
Opus 5, directed conversationally.

Requires **macOS 11 or later**, with a caveat worth stating plainly: 11 is
the oldest version the code compiles against, not a version anybody has run
it on. It is built and used on macOS 27, and that is the only setup it is
known to work on. Older ones should work and have never been tried.

Whichever archive this came from says which Macs it runs on: the plain one is
Apple Silicon, the one marked `universal` runs on Apple Silicon and Intel
alike.

---

## First: get past Gatekeeper

This build is **ad-hoc signed**, which means Apple has not notarised it, so
macOS refuses to open it on the first try. That is expected of software that
came from neither the App Store nor a paid developer account.

For each of the two items, the first time only:

**Right-click** (or Control-click) it → **Open** → **Open** in the dialog.

Double-clicking normally will *not* work the first time, and the message it
gives says nothing useful. After the right-click once, both behave normally.

If you would rather do it in one command, point this at the folder you
unpacked:

```bash
xattr -dr com.apple.quarantine ~/Downloads/GlyphOverflow-*/
```

---

## Glyph Overflow.app — the standalone app

Drag it to **Applications**, then right-click → Open.

- Opens in a window. **⌘F** for full screen, or the View menu.
- **⇧⌘F** (View → Fill Every Display) covers all your monitors at once.
- **⌘,** opens the settings.
- **⇧⌘D** (View → Use as Desktop Wallpaper) draws the rain behind your icons,
  on every display, and puts the window away. The desktop goes on working
  normally — clicking icons, dragging, the right-click menu — because the rain
  ignores the mouse, which is also why a click cannot make a ripple there.
  Turn it off from the same menu item. Quitting with it on means the next
  launch starts as the wallpaper, with no window at all; the app is still
  running, so the menu bar and **⌘,** are the way back.
- **⌘Z** undoes the last change to the settings; **⇧⌘Z** puts it back.
- **⌘Q** quits.

## Glyph Overflow.saver — the screensaver

Double-click it (right-click → Open the first time). macOS asks whether to
install it for you or for all users; either is fine.

Then open **System Settings → Screen Saver** and pick **Glyph Overflow**. The
**Options…** button there opens the same settings panel.

If it does not appear in the list, log out and back in.

---

## Settings

**The app and the screensaver keep separate settings.** They are two
installations on one Mac, and the screensaver runs sandboxed with a home of
its own, so neither can read the other's. To move a look across, press
**Copy** with the toggle on **Everything** and paste it into the other side's
*Paste a matrix link* box.

The main panel holds the rain itself — columns, speed, glow, colours — and
six windows of its own for the rest:

| Window | What is in it |
|---|---|
| **Messages…** | Words written by the falling code, how they arrive and how they leave |
| **Clock…** | The time, written the same way, or drawn plainly |
| **3D…** | The volumetric corridor: density, approach speed, blur up close |
| **Faux 3D…** | Parallax sheets of rain behind and in front |
| **Screen…** | The CRT — curvature, scanlines, phosphor, noise, the lot |
| **Glyph set…** | Which glyphs fall, including sets built from any font on the Mac |
| **Ripples…** | What happens where you click |

**Versions.** Thirteen in the menu — `classic` is the one everyone knows,
`resurrections` and `3d` are worth a look, `paradise` and `nightmare` are
unusual. Sliders show whatever the chosen version uses until you move them; a
marked row with a **⟲** puts it back. The number beside each slider is a text
box: type an exact value, including values past the ends of the slider.

**Presets** save a whole configuration under a name, and a **⟲** afterwards
measures against the preset you started from.

**Paste a matrix link** takes any URL from
[rezmason.github.io/matrix](https://rezmason.github.io/matrix) and applies
every setting in it — the quickest way to try something is to fiddle on the
website and paste the address bar in here. It *replaces* the configuration
rather than adding to it.

**The Link-Fu Dojo** shows every setting you have at once, one per line, to
read and to edit; it names anything it cannot parse as you type. **Link Fu**
beside it explains every setting there is, in prose.

**⌘Z** undoes the last thing you did, a hundred steps deep, from any of the
windows. While you are typing in a box it undoes the typing, as it does
everywhere else on the Mac.

---

## Known limitations

- **The Options button in System Settings may do nothing.** Use the
  **Glyph Overflow** app instead: it has every setting, and Copy carries a
  whole configuration between the two. Quitting System Settings and reopening
  it sometimes revives the button for one use.

  This is macOS, not this screensaver. It was tested with a forty-line
  screensaver written for the purpose — a grey rectangle and a window with one
  label in it, no Metal, no settings, no resources — and its Options button
  does not open either. Apple's own screen savers are unaffected because they
  are not loaded through the same host. What happens underneath is that macOS
  runs third-party savers in a helper process, asks it for the settings panel,
  and attaches that panel to a window that is not in front of anyone: the
  panel really does open, on a parent nobody can see. Nothing a saver does can
  reach it.

- **The rain's background picture is chosen from a file, not your wallpaper.**
  The screensaver is sandboxed and cannot read your wallpaper wherever it
  happens to live, so that option is offered in the app only. Pick the picture
  with *Choose Picture…* and a copy is kept somewhere that side can always
  read.

- **The screensaver stops itself when nobody is looking.** macOS never tells a
  third-party screensaver its session has ended, so it goes on drawing — often
  several copies at once — until something kills the process. This one works it
  out instead: input after it started means the session is over, so it stops
  drawing, gives back its memory, and goes quiet. It does not quit, because
  macOS relaunches the host at once. Typing a password does not count, since
  the saver is still on screen behind the prompt; nor does adjusting the
  settings. The app is never affected.

- **The screensaver may render on the desktop instead of full screen.** macOS
  14+ can use a screen saver as the wallpaper. If that happens, open
  **System Settings → Wallpaper**, pick a normal wallpaper, and set the screen
  saver separately under **Screen Saver**. The app's own *Use as Desktop
  Wallpaper* is the deliberate version of the same idea, and it draws above
  whatever macOS is showing back there — including that.

- **Multi-monitor is untested.** It is written to handle it and there is a
  "Fill Every Display" option, but nobody has run it on two screens yet.

- **Intel is untested on real hardware.** The universal build is compiled for
  it and runs correctly under Rosetta on Apple Silicon, which is evidence
  rather than proof: a real Intel Mac has a different GPU driver underneath.

- The **mirror** effect does not use the webcam — a screensaver should not be
  asking for camera permission. It uses a still image instead.

- The **image** and **mirror** effects need a local file path, not a web
  address, since this runs offline.

- The **holoplay** version is missing; it needs a Looking Glass display.

## Credits

Original by [Rezmason](https://github.com/Rezmason/matrix) (MIT, © 2018).
Glyph artwork derives from fonts by George Douros, Robert Pfeffer and Teague
Chrystie. See LICENSE for the full attribution.

An unofficial fan project, not affiliated with Warner Bros. or the makers of
the films.
