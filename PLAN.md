# Glyph Overflow — macOS Screensaver

A standalone, offline macOS screensaver: a **full, faithful native port** of
[Rezmason's Matrix](https://github.com/Rezmason/matrix) (MIT, © 2018 Rezmason).

**Target:** macOS 11+ (compiles that far back; only ever run on 27), Apple Silicon (a universal build is published too). Swift + Metal. No network access at runtime.

---

## 1. Decisions locked in

| Question | Answer |
|---|---|
| Scope | **All 13 versions**, not just one. Default = `classic`. |
| Fidelity | **Full faithful port from the start** — real multi-pass pipeline, MSDF glyphs, bloom. |
| Volumetric 3D | **Required.** Hugo's reference config is a volumetric one (see §2). |
| "Link fu" | The 40 URL parameters must all be reachable — **re-implemented, not via URLs** (see §5, M7). |
| Audience | Share with a few friends. |
| Xcode | Hugo is installing it. Not strictly required, but wanted. |

### Hugo's reference configuration

```
https://rezmason.github.io/matrix/?version=updated&width=400&fallSpeed=0.1&cycleSpeed=0.01
  &forwardSpeed=0.003&raindropLength=2&volumetric=true&density=3&skipIntro=true&bloomStrength=1
```

This is a **volumetric** config with slow fall, slow glyph cycling, very slow forward
motion, long raindrops, triple density and full bloom. It is the acceptance test for
milestone **M6** — when this looks right natively, the hard part is done.

**Both uncertain parameters turned out to be real aliases** (resolved during M3, by
reading the bottom of `config.js`):

- `version=updated` → `versions.updated = versions.resurrections`, so this is the
  **Resurrections** version with volumetric mode switched on.
- `width=400` → `paramMapping.width = paramMapping.numColumns`, so this is
  **numColumns = 400** — a very fine grid, five times the default of 80.

Nothing in the URL is ignored. The Swift port reproduces this config exactly; it is a
case in the parity test.

---

## 2. What we are actually porting

Measured from the cloned reference in `reference/`:

| Component | Count | Notes |
|---|---|---|
| GLSL shaders | **14** | Plus 8 WGSL versions — useful as a second reading of the same logic |
| Render-pass JS modules | 9 | `rainPass`, `bloomPass`, `palettePass`, `stripePass`, `imagePass`, `mirrorPass`, `quiltPass`, `lkgHelper`, `utils` |
| Versions | **13** | classic, megacity, neomatrixology, operator, nightmare, paradise, resurrections, trinity, morpheus, bugs, palimpsest, twilight, holoplay |
| Fonts / glyph sets | **10** | MSDF atlases: matrixcode, resurrections, gothic, coptic, megacity, huberfishA/D, gtarg ×2, neomatrixology |
| Tunable parameters | **40** | The "link fu" surface |
| Assets | 13 MB | MSDF PNGs, 2 TTFs, plus `mesh`/`metal`/`sand`/`pixel_grid` textures |

### Deliberately out of scope

Three features cannot work in an offline screensaver, and dropping them is a
correctness decision, not laziness:

- **`camera=true` (webcam mirror effect)** — a screensaver cannot prompt for camera
  permission, and shouldn't. The `mirror` effect will ship, fed by a static image instead.
- **`effect=image&url=…`** — no network at runtime. Re-pointed at a **local image file** chosen in settings.
- **`holoplay` version / `quiltPass`** — requires Looking Glass display hardware.

Everything else in the parameter table is in scope.

---

## 3. Key technical findings (already verified on this machine)

These were tested, not assumed:

1. **Runtime Metal shader compilation works without Xcode.** Verified by compiling a
   real vertex+fragment shader on the M1 Pro. This means shaders ship as `.metal`
   source in the bundle and compile at launch — Xcode is a convenience, not a dependency.
2. **`ScreenSaver.framework` and `Metal.framework` are in the Command Line Tools SDK.**
3. **A WebView wrapper is not viable.** As of macOS 26.4, `WKWebView` content inside a
   screensaver view hierarchy **goes blank after ~3 seconds**, with no known workaround.
   This machine runs 26.5.2. This is why we are writing a native port.
4. **macOS 26 has known screensaver bugs we must design around:**
   - `isPreview` is unreliable on Tahoe with no known workaround
   - the settings pane launches **two instances** (one wrongly full-screen)
   - the view's initial `bounds` is `0×0`, and may later arrive in **backing pixels rather than points**

---

## 4. Architecture

```
GlyphOverflow.saver/
└── Contents/
    ├── Info.plist              CFBundlePackageType=BNDL, NSPrincipalClass=GlyphOverflowView
    ├── MacOS/GlyphOverflow        universal binary (arm64 + x86_64, via lipo)
    └── Resources/
        ├── shaders/*.metal     ported from shaders/glsl/
        ├── fonts/*.png         MSDF atlases
        └── versions.json       the 13 version presets
```

**Swift layer**
- `GlyphOverflowView: ScreenSaverView` — hosts a `CAMetalLayer`, drives frames from `animateOneFrame()`
- `Config` — the 40 parameters, 13 version presets, HSL/RGB parsing
- `Renderer` — pass graph, texture allocation, resize handling
- `GlyphAtlas` — MSDF texture + metrics loading

**Pass graph** (mirrors the original):
```
rainPass → [bloom: highPass → blur ×N → combine] → effect pass (palette|stripe|image|mirror|none) → drawable
```

---

## 5. Milestones

Each milestone ends with something you can *see*. Effort is rough, assuming we work together.

### M0 — Foundations · ½ day
Reference repo cloned ✅. Xcode installed. Project skeleton + `Makefile` that builds,
signs, installs and reloads the screensaver in one command.

### M1 — First light · ½ day
A `.saver` that installs, appears in System Settings → Screen Saver, and fills the
screen with solid green. **The most important milestone** — once the plumbing works,
everything after it is "change what gets drawn."

### M2 — Asset pipeline · 1 day
MSDF atlases and metrics into the bundle. Swift loader. Proof: one glyph on screen, crisp.

### M3 — Config engine · 1–2 days
Port `config.js` → Swift: 40 parameters, 13 versions, 10 fonts, HSL/RGB and palette
parsing. **Pure logic, no graphics** — the best milestone to learn Swift on, and easy
to check against the original.

### M4 — rainPass, 2D · 3–5 days · ⚠️ hardest
The core. `rainPass.vert/frag/symbol/raindrop` → Metal. GPU-resident raindrop state,
glyph cycling, the classic grid. Ends with recognisable green rain.

### M5 — Bloom + palette · 2 days
`bloomPass` (highPass → blur → combine) and `palettePass`. **This is the "oh, that's
the Matrix" moment** — bloom is what sells it.

### M6 — Volumetric 3D · 2–3 days
Perspective mode, camera, `density` / `forwardSpeed`. **Acceptance test: Hugo's
reference config in §1 matches the web version side by side.**

### M7 — Remaining effects + link fu · 2–3 days
`stripePass`, `imagePass` (local file), `mirrorPass` (static source), `plain`, `pride`,
`none` (debug view). Intro sequence, ripples, thunder.

*Link fu, re-implemented:* a text field that accepts **a pasted Rezmason URL or query
string** and applies it. Same vocabulary Hugo already knows, no browser involved.

### M8 — All 13 versions · 2 days
Each version verified against the web original. Screenshot comparisons.

### M9 — Screensaver hardening · 2 days
Retina scaling, multi-monitor, the Tahoe `isPreview` / double-instance / `0×0` bounds
bugs, energy use on battery, clean teardown.

### M10 — Settings panel · 1–2 days
`configureSheet` exposing the parameter surface + version picker + the link-fu paste box.

### M11 — Ship · 1 day
Signing, install script, README with full attribution to Rezmason.

**Realistic total: 3–5 weeks of steady evenings.** M4 is the milestone most likely to
overrun; it's also the one worth taking slowly.

---

## 6. Hugo's to-do list

### Right now — blocking
- [ ] **Fix the stalled Xcode download.** `/Applications/Xcode.appdownload` is a 248 KB
      stub that hasn't moved since 05:27. Remove it and restart from the App Store:
      ```bash
      sudo rm -rf /Applications/Xcode.appdownload
      ```
      Then App Store → search Xcode → Get. It's ~16 GB; leave it running.
- [ ] **After it installs**, open Xcode once (accepts the licence and installs
      components), then point the toolchain at it:
      ```bash
      sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
      ```
- [ ] Confirm it worked — this should print a version, not an error:
      ```bash
      xcodebuild -version && xcrun -sdk macosx metal --version
      ```

### Before M1 — not blocking
- [ ] Open your reference config in a browser and **screen-record ~10 seconds** of it.
      We'll compare against this at M6, and memory is a poor judge of motion.
- [ ] Do the same for `?version=classic`, our default target.
- [ ] Skim the **Customization** section of `reference/README.md` (line 100).
      You don't need to memorise it — just get a feel for the vocabulary.

### Decide before M11 — not blocking
- [ ] **How do friends install this?** Two options:
      - *Free:* ad-hoc signing. They right-click → Open and click through a Gatekeeper
        warning once. Fine for a handful of people who trust you.
      - *$99/yr:* Apple Developer ID + notarization. Installs with no warnings.

      No need to decide now — it only changes M11.

---

## 7. Open questions

1. ~~`version=updated` and `width=400`~~ — **resolved**, both are aliases. See §1.
2. **Font redistribution.** The glyph atlases derive from third-party fonts (Symbola,
   Silubur, Huberfish — see the README Colophon). Rezmason distributes them under MIT
   and we'll do the same with attribution. Low risk for sharing among friends; worth a
   second look only if this ever goes public.
3. **Signing for friends** — ad-hoc (free, Gatekeeper warning once) vs Developer ID
   ($99/yr, clean install). Only affects M11.

---

## 8. Progress

| Milestone | Status |
|---|---|
| M0 Toolchain & Makefile | ✅ done |
| M1 First light | ✅ done — verified running in the real screensaver |
| M2 Glyph atlas | ✅ done — atlas orientation verified against source PNGs |
| M3 Config engine | ✅ done — 47/48 parity vs the original, 1 declared deviation |
| M4 rainPass 2D | ✅ done |
| M5 Bloom + palette | ✅ done — 5-level pyramid, high-pass → blur → combine |
| M6 Volumetric 3D | ✅ done — **awaiting Hugo's review** |
| M7 Remaining effects + link fu | next |
| M8–M11 | pending |

**Performance** (offscreen, 3456×2234, Apple M1 Pro): classic ≈ 2 ms/frame,
Hugo's reference config ≈ 4.7 ms/frame despite building 480,000 quads. Ample
headroom for 60 fps; M9 will confirm under vsync and on battery.

**Projection note:** gl-matrix maps depth to OpenGL's [-1, 1], Metal uses
[0, 1]. `Matrices.swift` rebuilds the perspective and orthographic projections
for Metal rather than transliterating them — a verbatim port would have
clipped away everything nearer than the midpoint.

**Counts corrected during M3:** there are **14** canonical versions, not 13 — `3d` is
declared with a computed key (`["3d"]`) and was missed by the first grep. Plus 5
aliases (`throwback`, `updated`, `1999`, `2003`, `2021`), and **59** accepted
parameter names once aliases are counted.
