# Glyph Overflow — 0.10.0

A native macOS port of [Rezmason's Matrix](https://github.com/Rezmason/matrix).
Two things are in this folder, and you can use either or both.

Requires **macOS 14 or later**. Works on Apple Silicon and Intel.

---

## First: get past Gatekeeper

This build is **ad-hoc signed**, which means Apple hasn't notarised it, so
macOS will refuse to open it on the first try. That's expected for software
that didn't come from the App Store or a paid developer account.

For each of the two items, the first time only:

**Right-click** (or Control-click) it → **Open** → **Open** in the dialog.

Double-clicking normally will *not* work the first time and gives an unhelpful
message. After you've done the right-click dance once, it behaves normally.

---

## Glyph Overflow.app — the standalone app

Drag it to your **Applications** folder, then right-click → Open.

- Opens in a window. **⌘F** for full screen, or the View menu.
- **⇧⌘F** (View → Fill Every Display) covers all your monitors at once.
- **⌘,** opens the settings.
- **⌘Q** quits.

## GlyphOverflow.saver — the screensaver

Double-click it (right-click → Open the first time). macOS will ask whether to
install it for you or for all users; either is fine.

Then open **System Settings → Screen Saver** and pick **Glyph Overflow**.
The **Options…** button there opens the same settings panel.

If it doesn't appear in the list, log out and back in.

---

## Settings

Both share one set of settings, so changing something in the app also changes
the screensaver.

There are 13 versions in the Version menu — `classic` is the one everyone
knows, `resurrections` and `3d` are worth a look, and `paradise` and
`nightmare` are unusual.

Sliders show whatever the chosen version uses until you move them; a marked
row with a **⟲** button means you've overridden it. The number beside each
slider is a text box — type an exact value, including values past the ends of
the slider.

**Presets** save a whole configuration under a name.

**Paste a matrix link** takes any URL from
[rezmason.github.io/matrix](https://rezmason.github.io/matrix) and applies
every setting in it. That's the quickest way to try something: fiddle on the
website, copy the address bar, paste it here.

---

## Known limitations in 0.9.1

- **The Options button in System Settings may do nothing.** Use the
  **Glyph Overflow** app instead: it has every setting, and the *Copy as link*
  and paste boxes carry a whole configuration between the two. Quitting System
  Settings and reopening it sometimes revives the button for one use.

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
  The screensaver runs in a sandbox and cannot read your wallpaper wherever it
  happens to live, so the option is offered in the **Glyph Overflow** app only.
  Pick the picture with *Choose Picture…* and a copy is kept somewhere the
  screensaver can always read.
- **The screensaver stops itself when nobody is looking.** macOS never tells a
  third-party screensaver its session has ended, so it goes on drawing — often
  several copies at once — until something kills the process. This one works it
  out instead: input after it started means the session is over, so it stops
  drawing, gives back its memory, and goes quiet. It does not quit — macOS
  relaunches the host at once, so quitting only trades a process that never
  stops for a new one every half minute. Typing a password does not count,
  since the saver is still on screen behind the prompt; nor does adjusting the
  settings. The app is never affected.
- **The screensaver may render on the desktop instead of full screen.** macOS
  14+ can use a screen saver as the desktop wallpaper. If that happens, open
  **System Settings → Wallpaper** and pick a normal wallpaper, then set the
  screen saver separately under **System Settings → Screen Saver**.
- **Multi-monitor is untested.** It's written to handle it and there's a
  "Fill Every Display" option, but nobody has run it on two screens yet.
- The **mirror** effect doesn't use the webcam — a screensaver shouldn't be
  asking for camera permission. It uses a still image instead.
- The **image** and **mirror** effects need a local file path, not a web
  address, since this runs offline.
- The **holoplay** version is missing; it needs a Looking Glass display.

## Credits

Original by [Rezmason](https://github.com/Rezmason/matrix) (MIT, © 2018).
Glyph artwork derives from fonts by George Douros, Robert Pfeffer and Teague
Chrystie. See LICENSE for the full attribution.
