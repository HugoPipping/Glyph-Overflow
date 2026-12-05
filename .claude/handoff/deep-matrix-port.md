# Handoff: porting deep-matrix's dive, colour system and look tweaks to Glyph Overflow

> Read this first. Confirm the next step in one line, then continue. Keep it current.
> Branch: `claude/project-thread-8f7576`. `main` stays as v1.0.0 until Hugo says otherwise.

## Goal (Hugo, 5 Dec 2026)
Bring the web fork's newer work (HugoPipping/Rezmason-Matrix, branch `deep-matrix`) into Glyph
Overflow, in this order:
1. **The colour system** ("tint"): every glyph's colour carried beside its light, so each faux 3D
   sheet can have its own colour, and any single cell can too. Hugo: "so that we can colour per
   Faux 3D layer, and finer control on a cell-by-cell basis if wanted". The dive needs it (the
   chosen glyph keeps its colour through the dive), and so will Agent Hunter later (gold beacons).
2. **The small look tweaks** (list below).
3. **The dive**: zoom into a glyph, through it, into a new rain, again and again; tap/click to dive
   in the app, auto-dive in the screensaver (a screensaver takes no clicks).

Not in scope: Agent Hunter / the lab, Christmas, Aqua Code, the One (poke), the web's perf tools.

## Hugo's rules
- Try first, test after: once a step works in a quick check, build the app on Hugo's Mac and open it
  for him (`make run-app`, or `make preview`), then run `make test`; if tests fail, fix and rebuild.
- Every new setting: a native control in the settings panel, a link key spelled as on the web (so a
  deep-matrix link gives the same look), and ConfigParity coverage. Number boxes take anything; the
  parser caps only what would break the engine. Slider ranges are separate from parsers.
- Pitch one solution, the most elegant or most compatible one, not a menu of options.
- Metric units.

## Where the web code is (deep-matrix)
- Colour system: commit e451d51 ("Tint: each glyph's colour drawn beside its light…").
  `js/regl/tint.js` (the second picture: hue × amount × light, same alpha, drawn in the same draw
  via draw buffers), `shaders/glsl/palettePass.frag.glsl` (turns each pixel's share of light into
  its hue, for the picture and the bloom), `shaders/glsl/bloomPass.tintHighPass.frag.glsl`.
  Per layer: `mainTint`/`mainTintHue`, `layer0..2Tint`/`TintHue` (amount 0–1, hue in degrees).
  Per cell: the effect pass's B (index into a 16-colour table) and A (amount).
  Metal version: render the rain pass into two colour attachments at once (MRT), the second the
  tint; carry it through the sheets' pictures, the bloom (tint high pass) and into the palette.
- Per-layer shaders, dark cells skip their glyph: commit c609f1a (a perf win worth taking).
- Dive: `js/dive.js` (camera path, picking, auto-dive, slow time, hold glow, freeze),
  `js/regl/rain/dive.js` and `js/regl/rain/sheetCache.js` (the world behind the glyph, inner
  rains, sheets at their own rate), `shaders/glsl/rainPass.dive.glsl`, `js/glyphDepth.js`,
  `js/camera.js`, messages per rain (`js/messages/director.js`). Settings: `dive*` in
  `js/config.js` (~40 keys). Hugo's tuning history and decisions: `.claude/handoff/deep-matrix.md`
  on that branch; read it before porting the dive, it says why things are as they are.
  On Metal, read-backs of the chosen glyph's brightness can be a small shared-memory buffer
  written by the GPU (no stalls), replacing the web's one-pixel FBO probes.

## Small look tweaks to port (web commits)
- Glyphs cover their whole cell when lit, and the faux 3D sheets' glyphs cover the rain behind
  them; soft glyph shadow on the layers behind (cf32276, dbb951d, ea6afb1, 03973f8, 68760f7,
  7a51e4e). Defaults: faux 3D opaque, sheets at 3 and 6 (3aaa1f8).
- Faux 3D sheets drawn at their own rate into pictures of their own (b7f0ff1); front sheet gets
  Cycling and size to 36 (2fb7ce0).
- Bloom: the high pass eases in below its threshold instead of a hard cut (deep-matrix handoff).
- Old screen: Lensing (a3d633f), Vertical lines (4996d18, 61c5bd2), sync jitter band (6d9150e),
  Adrian's CRT look (5381010), film grain (361270e). Check each against Glyph Overflow's own CRT
  first: some may already exist in another form.
- Ring and wave settings of their own (a790004), if Glyph Overflow's ripples lack them.

## State (5 Dec 2026)
- Hugo's Mac mini: clone at `~/Claude/Glyph Overflow/Glyph-Overflow`; the web fork beside it at
  `~/Claude/Glyph Overflow/deep-matrix-reference` (branch deep-matrix, reference only, never pushed).
  Rezmason's original for ConfigParity at `Glyph-Overflow/reference` (gitignored).
- **Phase 1, the colour system: done.** Built and tested on Hugo's Mac (Xcode via DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; xcode-select still points at the CLT). Tint off: captures byte-identical to before. Baseline `make test` was all green; GridText's "heights of their own" clock check is random and fails now and then on both.

### Phase 1: how the tint is built here
- `Rain.metal`: `rainFragment`'s body is `rainLight()`; `rainTintFragment` draws light and tint at
  once (MRT, `[[color(1)]]`), tint = `cellTint(effect)` × (R + G), alpha 0 (every layer is still
  additive here; once glyphs cover (phase 2) the tint must carry the light's alpha, as on the web).
  `cellTint`: effect B = index into a 16-colour table (0: the layer's own), A = amount.
  `TintUniforms` (fragment buffer 1): the layer's `float4` then the table's 16.
- Bloom: `bloomTintHighPassFragment` keeps of the tint what `highPassed()` keeps of the light (at
  each level against that level's light), then the same blur and combine pipelines into
  `bloomTintOutput`.
- Palette: `paletteTintFragment` and `backgroundPaletteTintFragment` call `applyTint()` (port of
  palettePass.frag.glsl's TINT block; cursor white 0.5, the web's `labCursorWhite` default).
- Blurred sheets / near-blur bands: `encodeBlurredPass` draws into `sheetTintTargets` beside
  `sheetTargets`, blurs and composites both.
- Cost when off: `tintOn` (= `config.anyLayerTint`, which needs the palette effect and a colour on
  a sheet that is drawn) decides at renderer build: no MRT pipeline, no textures, plain palette.
- Swift: `Tint` enum (hueRGB, asHue, layer(amount:hue:) clamping 0–1 / 0–360 at the point of use),
  `RainLayer.tint`, `tintTable` (16 × SIMD4, all 0 until the dive / Agent Hunter fill it).
- Settings: `mainTint`, `mainTintHue`, `layer0Tint`/`TintHue` (the sheet in front: web's layer0 is
  our `frontLayer`), `layer1Tint`/`TintHue`, `layer2Tint`/`TintHue`. Parsers uncapped (backstop
  only); local-only for the rezmason.github.io link. Panel: main page "Main rain colour" + "Hue"
  (group Colour); Faux 3D window: "Own colour" with "Hue" beside it per sheet (window 870 × 844).
- Tests: ConfigParity has a deep-matrix section (its config.js run in JavaScriptCore, christmas
  module inlined) for the tint keys; SettingsPanel counts 24 faux 3D sliders and checks their keys.

## Decisions
- Tint amount and hue are clamped where used, not parsed (Hugo's rule); the web clamps as it
  parses, so ConfigParity marks out-of-range as a deliberate deviation (same picture).
- Front sheet's colour keys are the web's `layer0Tint`/`layer0TintHue`.
- Per-cell colours: the machinery only (table + effect B/A); nothing in this build writes them
  yet. The dive (chosen glyph's colour) and Agent Hunter will.

## Next step
Phase 1 pushed (e3f0ac9, test fix after). Next: phase 2, the look tweaks.
