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
- **Phase 1, the colour system: done.** Built and tested on Hugo's Mac (Xcode via DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; xcode-select still points at the CLT). Tint off: captures byte-identical to before. Baseline `make test` was all green. GridText's "at heights of their own" check failed once on this branch and passed five reruns here and three on the untouched baseline: it is random, not caused by the port.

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

- **Phase 2: done.** Part 1 (cover, sheet defaults, bloom ease-in, CRT additions, film grain)
  in 33450bb + fbbbf55; part 2 (rings and waves of their own) after it.

### Phase 2: what is built here
- Cover: `glyphOpacity` (1) is how much a faux 3D sheet's glyphs cover what is behind them;
  `layer0Opacity` (0.6) the same for the sheet in front. Only with the faux 3D sheets on and not
  volumetric (`covers` in `makeLayers`); 0 adds as before. `rainLight` returns the cover in alpha
  (`glyphOpacity × symbol × smoothstep(0, 0.4, how lit)`), drawn with an "over" blend
  (`rainCoverPipeline`, `rainTintCoverPipeline`, `sheetCompositeCoverPipeline`). Layers are now
  drawn back to front; consecutive sharp ones share an encoder.
- Sheet defaults as on the web (3aaa1f8): layer1 scale 3, brightness 0.47, fall 0.41, drops 1.42;
  layer2 scale 6. Faux 3D window: "Opacity" beside the section switch, the front sheet's beside
  its "In front" check (26 sliders).
- Bloom high pass eases in below its threshold (`highPassed`: `x * smoothstep(0, t, x)`).
- CRT (the web's tube came from here, so these are ports back): `crtJitterHeight` (band of rows
  that start late together, 1; was the scanline spacing), `crtVertical` (the tube on its side:
  `tubeFrame` swaps x/y for size, warp, pixel and uv; reads swap back), `crtLens` (ribbed glass,
  0), scanlines measured from a pixel's middle (2 px lines show). Adrian's CRT is a built-in look
  in the Screen window; Glyph Overflow's own CRT defaults are unchanged (the web's became Adrian's).
  The dive parts of the web's CRT (rasterZoom/Share, painted lines) wait for phase 3.
- Film grain: `filmGrain` (0), `filmGrainSize` (1.5): `grainFragment`, the last pass of all (the
  picture draws into `grainSource` while it is on). Controls in the Screen window under "Film";
  the main page's old "Film grain" (ditherMagnitude) is called "Dither", as on the web.
- Rings and waves of their own (a790004): `ripplesOn`/`wavesOn` (section switches; ripplesOn
  off also silences the version's own ripple), `ringOnClick`, `ringAtPointer`, `ringEvery`,
  `ringShape` (nil follows the version's), `ringSpeed` (1 = 6 half-screens/s, the old default
  pace), `ringWidth` (0.2), `waveOnClick`, `waveAtPointer`, `waveEvery`, `waveSpeed`,
  `waveStrength`, `waveTravels`, `waveWidth` (0.11, the shader's old constant). Renderer keeps
  `ringClicks` and `waveClicks` apart, one auto timer each. Old names (clickRipples,
  clickRippleStyle, …) are read by `ConfigParams.upgradeRipples` in `build` and `upgrade`, as
  the web's `migrateParams` does; ConfigParity runs the web's own migrateParams to check it.
  Ripples window: two columns, Rings and Waves, each with its switch in the heading.
  Five slots per kind, as before (the web went to 48 in 361270e; not ported).
- Deferred to phase 3: the sheets at their own rate in pictures of their own (b7f0ff1), since on
  the web it serves the dive.

## Decisions
- Tint amount and hue are clamped where used, not parsed (Hugo's rule); the web clamps as it
  parses, so ConfigParity marks out-of-range as a deliberate deviation (same picture).
- Front sheet's colour keys are the web's `layer0Tint`/`layer0TintHue`.
- Per-cell colours: the machinery only (table + effect B/A); nothing in this build writes them
  yet. The dive (chosen glyph's colour) and Agent Hunter will.

## Decisions (phase 2)
- The CRT's defaults stay Glyph Overflow's own; the web's became Adrian's CRT, which is offered
  here as a built-in look instead. `crtJitterHeight` defaults to 2, as on the web.
- A section switch off (ripplesOn/wavesOn) leaves the settings under it as written and is
  checked where rings and waves are set off; the web zeroes them as it builds. Same picture;
  ConfigParity lists it as a deliberate deviation.

## Phase 3a: the dive, as built here
- `Sources/Dive.swift` (`DiveView`): js/dive.js ported, flat only (no polar warp), **y down**
  (cells and vUV as the rain's uv and state textures count, row 0 at the top). Has plan/at/blend,
  camera, pickAt/checkLit/aimInto, choose, arrive (the auto-dive carries on), fly (quintic),
  slowing, glow fade, flash. Kept by `GlyphOverflowView` and handed to each new renderer, so a
  setting change does not stop a dive. Not ported: front rain, linger, wash, backing out
  (unarrive), wheel/pinch zoom, letters/clock as targets, Made of rain, inner sheets, lab.
- `Sources/GlyphDepth.swift`: glyphDepth.js; the table is read off the glyph atlas on the CPU
  (shared rgba8 texture), sampled through glyphTransform and the crop as getSymbol does.
- Renderer (extension at the end of RainRenderer.swift): `innerLayer` is B (main-sized,
  skipIntro, own seed). Each frame `stepDive` feeds the cells read back the frame before,
  steps the flight, swaps A/B textures on arriving, and makes `diveFrame`. State passes take
  `DiveCellUniforms` at buffer 1 (held cell: floor = Hold × raw drop at pick; Freeze). RainUniforms
  `_pad2` is now `columnSeed` (seedOffset = seed × 101.37; 0 = unchanged rain); the main rain's
  time is shifted by shiftA and its cycleSpeed × rateA. Draw: `DiveDrawUniforms` at fragment
  buffer 2, glyph index table at texture 9, world at 10/11. uv = c + (getUV − h − a)·s for every
  sheet (main: c = centre, s = 1/za; B: c = h, a = aimOnScreen, s = 1/zb; sheets: c = aim,
  s = za^−power). Not through: B drawn into `diveWorld` first, main drawn with the cover
  pipeline and opens (chosen glyph onto the world, the rest onto `diveWorkedRain`). Through: B
  alone. Cells past the grid worked out procedurally.
- Settings (web names): dive, diveAuto, diveSpeed (lo 0.05), diveColumns (lo 2), diveSlow,
  diveFlash (lo 0), diveHold, diveFloor, diveAutoMin, diveAutoMax; Dive… window (row 3, right).
  Others fixed at the web's defaults inside DiveView.Settings (open 0.1, parallax 0.5,
  centring 0.33, snap 0.2, settle 1, freeze on, freezeSize 0.1, sheetParallax 0.5).
- Click: mouseDown → `renderer.diveTap` (and rings/waves as before); clicksPlay includes the dive
  so the full screen view hands clicks over. Preview: `--dive x,y --diveAgo s`.
- Tests: ConfigParity "a dive", "an auto-dive"; RenderSmoke "the dive" section (unused = rms 0,
  click zooms, off ignores clicks, auto dives, arrived is rain, glyph depth).

## Phase 3b: the rest of the dive, as built here (6 Dec)
- `DiveView` now has: polar (warp/unwarp/turnAt with GO's getUV sums; the camera works on the
  flat picture, in.uv.y/ghw), letters and the clock as targets (`Depths` glyph/letter/clock,
  read off messageMSDF/clockMSDF; cell kinds 1 letter, +3 clock), the back stack + `unarrive`
  (pending .back: A/B swap again, A reseeded with the old seed, the come-through glyph put back
  via `heldSymbol`), `zoomBy` (wheel: exp(Δ·0.002), Δ×40 for a notched wheel; pinch: 1+mag;
  Smooth wheel glides in glide/3 time constants), front fade/left/zoom/shift/turn, linger,
  glowOn wash, every web setting. F = madeColumns when madeOfRain && diveFront, else C.
- Shader: `DiveDrawUniforms` grew to 224 bytes (front*, made*, win*, wash). `rainLight`:
  frontOver > 0 or wash > 0 draws the front rain alone (+ wash) — the "over" pass; the chosen
  glyph shows mix(front·frontLevel, world, inner); Made of rain (made=1 on main and B, with or
  without the dive); winOn 1 = a faux 3D sheet's glyphs opening in a dive, 2 = the front
  sheet's rain (layer0Rain, always). `diveGain` (diveGlow) and madeSpeed/madeBright in the
  worked rains. Kept for the chosen glyph = chosenGlow (as the web's diveChosenFill).
- Renderer: `innerSheets` (copies of layer1/2, isInner, seeded seedB × 1.37/1.71; main sheets
  seedA × the same; layer0 × 1.93, front rain × 2.13) drawn into the world before B at
  zb^power, swapped with the main sheets on arrive/back. World pass: sheets, B, then the front
  rain over pass. Through: world layers to the screen + over (front, glow). After: linger and
  wash over passes. `diveZoom` API; GlyphOverflowView scrollWheel/magnify.
- CRT: `crtRasterDive`, `crtScanlineDiveStrength` (CRTUniforms + rasterZoom/Share/
  paintedStrength/Shift); painted line = size/2 + (uv.y−½)·size/zoom + shift.y.
- Windows: Dive window is two columns (1080×840): flight, auto-dive slowing, wheel | front
  rain, Made of rain, sheets in the dive, the sheet in front made of rain. Screen window 820
  tall with "Grows with the dive" + "Darkest in a dive".
- Not done: the web's world mask and world scaling (performance), Fewer layers, the lab.

## Loose ends (7 Dec)
- World drawn only inside the chosen glyph's cell (`Frame.pickBox` → scissor), not through,
  not polar: 7–10% off a 4K run mid-dive. A lower-resolution world (web diveWorldRes, adaptive)
  measured ~1% on top, within noise: not ported. diveMask is off on the web itself: not ported.
  Fewer layers: no frame-health machinery here, and the world's sheets now draw in one cell
  only: not ported.
- The chosen glyph's colour: `Cells.tint` (effect B/A read back with the cells),
  `Frame.chosenTint`, `DiveDrawUniforms.chosenTint` (struct now 232 bytes); the over pass
  (front rain, wash) sets effectOut to it, so its tint is that table entry. Nothing writes
  per-cell tints yet, so today it is the main rain's colour.
- Every web dive key now has a control and a link key, except diveMask and diveWorldRes (above).
  The web's layer0Size/Brightness/FallSpeed/Drops/CycleSpeed are this app's front* names
  (older, not the dive's).
- docs/NOTES.md: "From the web fork, and back again", "A raster that grows with the dive",
  "Glyphs that cover", "A colour of its own", "The dive". README tour has the dive.

## Performance box (7 Dec)
- `Sources/Perf.swift`: PerfProbe (frames, recording, report, tailTint) and PerfOverlay (NSView
  over the rain view). App/main.swift: P/R via a local key monitor on the rain window only,
  View menu item + corner submenu, shown/corner in UserDefaults (`perfOverlay`, `perfCorner`),
  input/window/settings events. Not a config key: toggling must not rebuild the renderer.
- RainRenderer.encode returns its last command buffer; `perfCut` commits a buffer a part only
  while `perfFrame` is set (box up or recording). Parts: state, dive world, rain, bloom,
  colour, tube, grain (the last buffer, with present).
- Not ported: the bottleneck test, Auto scale lines, draw-call counts, gl.finish wait.

## The web's 5–8 Dec changes (8 Dec)
- Dive picking (GlyphDepth.swift, Dive.swift): spots per 8-connected piece (≥70% of the
  piece's deepest, pieces ≥50% as thick as the thickest); first pick at the upper middle
  (y = 1 − 0.7, GO's y runs down), within 0.2 cell of the deepest; a second click/scroll/pinch
  on the glyph steers (`steer`); early pick of the next glyph once the rain behind shows and
  the glyph fills ≥70% (`earlyNow`, `pickNext`, `hurry`, carry flights).
- Cost (RainRenderer): `diveMaskFragment` → rg8 mask scissored to the pick box; the world pass
  reads it (`diveMasked`, mask 2) and skips outside the strokes; outer sharp sheets skip
  full cover (mask 1). The mask pass draws the main layer with rainVertex via `draw()` (a
  screen-pass version mismatched coordinates late in a dive; fixed 8 Dec evening). Stop in a dive: `hideOuterSheets`,
  `outerShown` faded 0.5 s, `fadeOut` in DiveDraw; outer sheets skipped once gone.
- Resolution: `encodeScaledSheet` draws a sharp sheet into its own smaller target, then
  composites with the sheet composite pipelines. World: drawn into the texture's corner via
  viewport (`worldScale`, eased by 1 − sheetsShow); shader samples at pos·scale/size.
  `diveWorldSheetResolution`: inner sheets drawn into `scaledSheetTargets[100]`, then
  composited at the start of the world pass (untinted only).
- Perf box: short/long view (More/Less), Hide into a glyph (UserDefaults `perfFolded`,
  `perfVerbose`), dive %, P from any app window; Space pauses (`RainRenderer.paused`, clock
  eased over 0.5 s in `rainClock()`), View › Space Pauses the Rain.
- Lean shader: function constants 20–26 on rainFragment/rainTintFragment (dive, made, win,
  vol, polar, debug), set from the config in `RainRenderer.fragment`. The renderer is rebuilt
  on every settings change, so the constants can't go stale.
- Measured at 4K on the M1 (wall time of 600 offscreen frames): mask 10.7 → 10.0 s mid-dive;
  sheetResolution 0.5: 7.2 → 6.1 s; diveWorldResolution: within noise; lean: 7.0 → 6.2 s
  with two sheets, 4.6 → 4.1 s plain. Pictures checked identical for mask and lean.
- New keys: diveGlyphMask, diveSheetsStop, sheetResolution(+Middle/Back), diveWorldResolution,
  diveWorldSheetResolution, spacePauses, leanShader. Dive window: "What it costs".

## Next step
All of the port is in; Hugo is testing.
