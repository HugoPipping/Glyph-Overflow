// Port of Rezmason's rainPass, from shaders/glsl/rainPass.*.glsl
//
// Derived from Rezmason's Matrix — © 2018 Rezmason, MIT license.
// https://github.com/Rezmason/matrix — see LICENSE at the root of this repo.
//
// COORDINATE CONVENTIONS — read this before changing anything.
//
// WebGL and Metal disagree about which way is up, in two separate places:
//
//   * gl_FragCoord has its origin bottom-left; Metal's [[position]] is
//     top-left. So a fragment's y means opposite things in the two APIs.
//   * GL texture coordinate t=0 is the bottom of a texture; Metal's v=0 is
//     the top.
//
// Rather than flip images or render targets, this port keeps everything in
// Metal-native orientation (v = 0 is the top, of both the screen and every
// texture) and converts only where the *simulation* cares which way is down:
//
//   fragCoord   Metal pixel centre, origin top-left
//   texUV       fragCoord / gridSize — reads our own state textures
//   glyphPos    GL-style grid position, y measured from the BOTTOM
//   screenPos   glyphPos / gridSize — matches the original's screenPos
//
// Consequences, each marked at its site below:
//   1. compute passes derive glyphPos.y as (numRows - fragCoord.y)
//   2. the render pass negates clip-space y so vUV.y = 0 is the screen top
//   3. getSymbolUV drops the original's atlas row flip
//   4. glyphRotation is negated on the Swift side (v runs the other way)

#include <metal_stdlib>
using namespace metal;

#define PI 3.14159265359
#define SQRT_2 1.4142135623730951
#define SQRT_5 2.23606797749979

// Layout must match `RainUniforms` in Swift exactly. Scalars first (an even
// count, so the float2 block lands 8-byte aligned), then vectors, then the
// matrix, then flags as uint32.
struct RainUniforms {
    float numColumns;
    float numRows;
    float time;
    float tick;

    float animationSpeed;
    float fallSpeed;
    float cycleSpeed;
    float cycleFrameSkip;

    float brightnessDecay;
    float raindropLength;
    float glyphSequenceLength;
    float glyphHeightToWidth;

    float glyphVerticalSpacing;
    float glyphEdgeCrop;
    float baseBrightness;
    float baseContrast;

    float glintBrightness;
    float glintContrast;
    float brightnessOverride;
    float brightnessThreshold;

    float density;
    float forwardSpeed;
    float msdfPxRange;
    float slantScale;

    float rippleType;      // -1 none, 0 box, 1 circle
    float rippleScale;
    float rippleSpeed;
    float rippleThickness;

    // The band of depth this pass draws, and how far its edges bleed into the
    // neighbouring bands. See rainVertex.
    float sliceLo;
    float sliceHi;
    float sliceFade;
    float wordLegibility;  // how hard written text insists on being read
    float clockLegibility;
    float legibilityPad;   // keeps the scalar count even; see RainUniforms.swift

    float layerBrightness;  // this sheet of rain, relative to the main one
    // How much this sheet's glyphs cover what is behind them, rather than
    // adding to it: deep-matrix's glyphOpacity. 0 adds every layer's light,
    // as the film's own rain does. (The slot was layerBlur once, then a pad.)
    float glyphOpacity;
    // This rain's seed, as the offset its column hashes take (the dive's: each
    // rain has its own). 0 is the rain as ever.
    float columnSeed;
    float _pad3;

    float2 slantVec;
    float2 quadSize;
    float2 screenSize;
    float2 glyphTextureGridSize;
    float2 glyphMSDFSize;
    float2 glintMSDFSize;
    float2 messageGridSize;   // the message atlas, in glyph cells
    float2 messageMSDFSize;
    float2 clockGridSize;     // the clock's own atlas, when it has one
    float2 clockMSDFSize;

    float2x2 glyphTransform;

    uint skipIntro;
    uint loops;
    uint showDebugView;
    uint volumetric;
    uint isPolar;
    uint isolateCursor;
    uint isolateGlint;
    uint hasThunder;
    uint hasBaseTexture;
    uint hasGlintTexture;
    uint wordUsesCursorColor;
    uint clockUsesCursorColor;
    uint _pad1;
};

constexpr sampler stateSampler(coord::normalized,
                               address::clamp_to_edge,
                               filter::nearest);   // cell values must not blend

constexpr sampler linearSampler(coord::normalized,
                                address::clamp_to_edge,
                                filter::linear);

// For the noise tile, which is laid edge to edge across the whole screen and
// whose texels are values rather than a picture: repeat, and never blend.
constexpr sampler tileSampler(coord::normalized,
                              address::repeat,
                              filter::nearest);

// MARK: - Randomness (ported verbatim)

static inline float randomFloat(float2 uv) {
    const float a = 12.9898, b = 78.233, c = 43758.5453;
    float dt = dot(uv, float2(a, b));
    float sn = fmod(dt, PI);
    return fract(sin(sn) * c);
}

static inline float2 randomVec2(float2 uv) {
    return fract(float2(sin(uv.x * 591.32 + uv.y * 154.077),
                        cos(uv.x * 391.32 + uv.y * 49.077)));
}

static inline float wobble(float x) {
    return x + 0.3 * sin(SQRT_2 * x) + 0.2 * sin(SQRT_5 * x);
}

// MARK: - Shared fullscreen triangle for the compute passes

struct ComputeVaryings {
    float4 position [[position]];
};

vertex ComputeVaryings computeVertex(uint vertexID [[vertex_id]]) {
    float2 p = float2((vertexID << 1) & 2, vertexID & 2);
    ComputeVaryings out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

// Convention note 1: y flipped into the simulation's bottom-up space.
struct GridCoords {
    float2 fragCoord;
    float2 texUV;
    float2 glyphPos;
    float2 screenPos;
};

static inline GridCoords gridCoords(float4 position, constant RainUniforms &u) {
    GridCoords g;
    g.fragCoord = position.xy;
    float2 size = float2(u.numColumns, u.numRows);
    g.texUV = g.fragCoord / size;
    g.glyphPos = float2(g.fragCoord.x, u.numRows - g.fragCoord.y);
    g.screenPos = g.glyphPos / size;
    return g;
}

// MARK: - Intro pass
// R: raindrop length. Governs the initial sweep from a blank screen.

fragment float4 introFragment(ComputeVaryings in [[stage_in]],
                              constant RainUniforms &u [[buffer(0)]]) {
    GridCoords g = gridCoords(in.position, u);

    if (u.skipIntro != 0) {
        return float4(2.0, 0.0, 0.0, 0.0);
    }

    float simTime = u.time * u.animationSpeed;

    float columnTimeOffset;
    int column = int(g.glyphPos.x);
    if (column == int(u.numColumns / 2.0)) {
        columnTimeOffset = -1.0;
    } else if (column == int(u.numColumns * 0.75)) {
        columnTimeOffset = -2.0;
    } else {
        columnTimeOffset = randomFloat(float2(g.glyphPos.x, 0.0)) * -4.0;
        columnTimeOffset += (sin(g.glyphPos.x / u.numColumns * PI) - 1.0) * 2.0 - 2.5;
    }
    float introTime = (simTime + columnTimeOffset) * u.fallSpeed / u.numRows * 100.0;

    return float4(introTime, 0.0, 0.0, 0.0);
}

// MARK: - Raindrop pass
// R: brightness   G: is cursor   B: activated   A: intro progress
//
// The heart of the effect. Glyphs in a column light together and are brighter
// toward the bottom; fract() truncates the lit region into discrete drops.

/// The glyph a dive is flying into (must match `DiveCellUniformsSwift`): its
/// cell (row 0 at the top), how low its drop may fade (below 0: no floor), and
/// whether it stops changing. Nothing is held when its cell is negative.
struct DiveCellUniforms {
    float2 heldCell;
    float heldFloor;
    float heldFreeze;
    float heldSymbol;   // the glyph to put back, backing out into it; -1 none
    float heldPad;
};

static inline bool isHeldCell(float2 fragCoord, constant DiveCellUniforms &d) {
    return d.heldCell.x >= 0.0 && all(floor(fragCoord) == d.heldCell);
}

static inline float getRainBrightness(float simTime, float2 glyphPos,
                                      constant RainUniforms &u) {
    float x = glyphPos.x + u.columnSeed;
    float columnTimeOffset = randomFloat(float2(x, 0.0)) * 1000.0;
    float columnSpeedOffset = randomFloat(float2(x + 0.1, 0.0)) * 0.5 + 0.5;
    if (u.loops != 0) {
        columnSpeedOffset = 0.5;
    }
    float columnTime = columnTimeOffset + simTime * u.fallSpeed * columnSpeedOffset;
    float rainTime = (glyphPos.y * 0.01 + columnTime) / u.raindropLength;
    if (u.loops == 0) {
        rainTime = wobble(rainTime);
    }
    return 1.0 - fract(rainTime);
}

fragment float4 raindropFragment(ComputeVaryings in [[stage_in]],
                                 constant RainUniforms &u [[buffer(0)]],
                                 constant DiveCellUniforms &held [[buffer(1)]],
                                 texture2d<float> previousState [[texture(0)]],
                                 texture2d<float> introState [[texture(1)]]) {
    GridCoords g = gridCoords(in.position, u);
    float simTime = u.time * u.animationSpeed;
    bool isFirstFrame = u.tick <= 1.0;

    float4 previous = previousState.sample(stateSampler, g.texUV);
    float4 intro = introState.sample(stateSampler, float2(g.texUV.x, 0.5));

    float brightness = getRainBrightness(simTime, g.glyphPos, u);
    float brightnessBelow = getRainBrightness(simTime, g.glyphPos + float2(0.0, -1.0), u);

    float introProgress = intro.r - (1.0 - g.glyphPos.y / u.numRows);
    float introProgressBelow = intro.r - (1.0 - (g.glyphPos.y - 1.0) / u.numRows);

    bool activated = bool(previous.b) || (u.skipIntro != 0) || introProgress > 0.0;
    bool activatedBelow = (u.skipIntro != 0) || introProgressBelow > 0.0;

    bool cursor = brightness > brightnessBelow || (activated && !activatedBelow);

    // Blend with the previous frame so glyphs wink on and off organically.
    if (!isFirstFrame) {
        brightness = mix(previous.r, brightness, u.brightnessDecay);
    }
    // The glyph a dive is flying into fades no lower than Hold lets it.
    if (held.heldFloor >= 0.0 && isHeldCell(g.fragCoord, held)) {
        brightness = max(brightness, held.heldFloor);
    }

    return float4(brightness, cursor ? 1.0 : 0.0, activated ? 1.0 : 0.0, introProgress);
}

// What `symbolState.b` says a cell is. Two things share the one channel — what
// kind of cell it is, and which of the two put it there — because the state
// textures have no spare one and a fifth texture for a flag is not worth it.
//
//   0  the rain's own glyph, belonging to nobody
//   1  a letter        2  a blank inside text   3  text drawing the rain's glyph
//   +3 again for the same three, when it is the clock rather than a message
//
// The third kind is the one that was missing. A cell can be text and still have
// no letter in it: a shape is picked out of the rain by brightness alone, and a
// message character that has corrupted goes back to cycling glyphs while
// keeping the phrase's light. Those cells used to say "rain", so the clock and
// the messages could not be told apart in them — a shape clock was lit and
// coloured with the messages' settings, and `clockLegibility` did nothing at
// all.
constant float kindRain = 0.0;
constant float kindLetter = 1.0;
constant float kindBlank = 2.0;
constant float kindGlyph = 3.0;
constant float kindClockOffset = 3.0;

static inline bool cellIsClock(float kind) { return kind > 3.5; }
/// What the cell is, with the clock offset taken back off.
static inline float cellKind(float kind) {
    return cellIsClock(kind) ? kind - kindClockOffset : kind;
}
static inline bool cellIsBlank(float kind) {
    float k = cellKind(kind);
    return k > 1.5 && k < 2.5;
}
/// Only a cell holding an actual character draws from a message atlas, and only
/// such a cell can be the cursor at the head of a phrase being written.
static inline bool cellIsLetter(float kind) {
    float k = cellKind(kind);
    return k > 0.5 && k < 1.5;
}

// MARK: - Symbol pass
// R: glyph index   G: age

// Glyph index table. Entry i holds the atlas cell to draw for the i-th usable
// glyph, and the table's width is how many usable glyphs there are. That lets
// blank cells be excluded on the CPU without the shader knowing which ones —
// and with the identity table it reproduces the original's plain
// floor(sequenceLength * random) exactly.
static inline float pickGlyph(float r, texture2d<float> table) {
    uint n = max(table.get_width(), 1u);
    uint i = min(uint(r * float(n)), n - 1);
    return round(table.read(uint2(i, 0)).r * 255.0);
}

// R: which glyph   G: age   B: 1 when the glyph comes from the message atlas
// A: how strongly this cell has been written into
fragment float4 symbolFragment(ComputeVaryings in [[stage_in]],
                               constant RainUniforms &u [[buffer(0)]],
                               constant DiveCellUniforms &held [[buffer(1)]],
                               texture2d<float> previousState [[texture(0)]],
                               texture2d<float> raindropState [[texture(1)]],
                               texture2d<float> glyphIndices [[texture(2)]],
                               texture2d<float> writtenText [[texture(3)]]) {
    GridCoords g = gridCoords(in.position, u);
    float simTime = u.time * u.animationSpeed;
    bool isFirstFrame = u.tick <= 1.0;
    // Each rain its own glyphs: the seed moves every hash below (0, none).
    g.screenPos += u.columnSeed;

    float4 previous = previousState.sample(stateSampler, g.texUV);
    float4 raindrop = raindropState.sample(stateSampler, g.texUV);

    float previousSymbol = previous.r;
    float previousAge = previous.g;

    bool resetGlyph = isFirstFrame;
    if (u.loops != 0) {
        resetGlyph = resetGlyph || raindrop.r <= 0.0;
    }
    if (resetGlyph) {
        previousAge = randomFloat(g.screenPos + 0.5);
        previousSymbol = pickGlyph(randomFloat(g.screenPos), glyphIndices);
    }

    // A cell that was showing a letter kept the letter in its symbol channel:
    // the early return below stores `letter` there, because a letter does not
    // cycle. So the moment a character corrupts back into code, the cell
    // inherits an index into the *message* atlas and draws it as if it were a
    // rain glyph — which lands wherever it lands, blank cells included, until
    // the cycle next comes round and picks properly. That is the blank flash
    // seen when a phrase corrupts, and it is worst with skipBlankGlyphs on,
    // where every honest glyph comes from the usable table and only this one
    // does not. A cell arriving from text gets a real glyph immediately.
    float previousKind = previous.b;
    if (cellIsLetter(previousKind) || cellIsBlank(previousKind)) {
        previousSymbol = pickGlyph(randomFloat(g.screenPos + simTime), glyphIndices);
        previousAge = randomFloat(g.screenPos + simTime + 0.5);
    }

    float cycleSpeed = u.animationSpeed * u.cycleSpeed;
    float age = previousAge;
    float symbol = previousSymbol;

    // The glyph a dive is flying into stops changing (Freeze).
    bool frozen = held.heldFreeze > 0.5 && isHeldCell(g.fragCoord, held) && !isFirstFrame;
    // Backed out into, the glyph come through is the one it was.
    if (held.heldSymbol >= 0.0 && isHeldCell(g.fragCoord, held)) {
        symbol = held.heldSymbol;
    }
    if (!frozen && fmod(u.tick, u.cycleFrameSkip) == 0.0) {
        age += cycleSpeed * u.cycleFrameSkip;
        if (age >= 1.0) {
            symbol = pickGlyph(randomFloat(g.screenPos + simTime), glyphIndices);
            age = fract(age);
        }
    }

    // Text written into the grid. R is how strongly this cell is inside a
    // letterform; G carries the character to draw, or 0 for "none" — offset by
    // one so that zero can mean nothing, since a texture cannot hold -1. B
    // marks the cursor at the leading edge of a word being written.
    float4 written = writtenText.sample(stateSampler, g.texUV);
    float emphasis = written.r;
    float letter = round(written.g * 255.0) - 1.0;
    float cursor = written.b;
    // A carries which of the two wrote this cell, so the fragment can give it
    // that one's atlas, legibility and colour.
    bool fromClock = written.a > 0.5;

    // 254 means a space inside a phrase: part of the word, drawing nothing.
    // Leaving those cells to the rain puts code falling through the gaps
    // between words, which is not what a written phrase looks like.
    float whose = fromClock ? kindClockOffset : 0.0;

    if (letter == 254.0) {
        return float4(0.0, 0.0, kindBlank + whose, emphasis);
    }

    if (letter >= 0.0) {
        // A cell showing a letter stops cycling: a word that keeps changing
        // its own characters is not a word.
        return float4(letter, cursor, kindLetter + whose, emphasis);
    }

    // No letter, but still text if anything lit it: a shape, or a character
    // that has corrupted back into code. It draws the rain's own glyph and goes
    // on cycling, and it still has to say whose it is.
    return float4(symbol, age, emphasis > 0.0 ? kindGlyph + whose : kindRain, emphasis);
}

// MARK: - Effect pass
// R: multiplied effects   G: added effects

static inline float getThunder(float simTime, float2 screenPos, constant RainUniforms &u) {
    if (u.hasThunder == 0) { return 0.0; }

    float thunderTime = simTime * 0.5;
    float thunder = 1.0 - fract(wobble(thunderTime));
    if (u.loops != 0) {
        thunder = 1.0 - fract(thunderTime + 0.3);
    }
    thunder = log(thunder * 1.5) * 4.0;
    thunder = clamp(thunder, 0.0, 1.0) * 10.0 * pow(screenPos.y, 2.0);
    return thunder;
}

static inline float getRipple(float simTime, float2 screenPos, constant RainUniforms &u) {
    int rippleType = int(u.rippleType);
    if (rippleType == -1) { return 0.0; }

    float rippleTime = (simTime * 0.5 + sin(simTime) * 0.2) * u.rippleSpeed + 1.0;
    if (u.loops != 0) {
        rippleTime = (simTime * 0.5) * u.rippleSpeed + 1.0;
    }

    float2 offset = randomVec2(float2(floor(rippleTime), 0.0)) - 0.5;
    if (u.loops != 0) {
        offset = float2(0.0);
    }
    float2 ripplePos = screenPos * 2.0 - 1.0 + offset;

    float rippleDistance = 0.0;
    if (rippleType == 0) {
        float2 boxDistance = abs(ripplePos) * float2(1.0, u.glyphHeightToWidth);
        rippleDistance = max(boxDistance.x, boxDistance.y);
    } else if (rippleType == 1) {
        rippleDistance = length(ripplePos);
    }

    float rippleValue = fract(rippleTime) * u.rippleScale - rippleDistance;
    if (rippleValue > 0.0 && rippleValue < u.rippleThickness) {
        return 0.75;
    }
    return 0.0;
}

/// Ripples set off by clicking.
///
/// Kept in their own buffer rather than added to RainUniforms, whose field
/// order is matched byte for byte against the Swift side and is not worth
/// disturbing for something this self-contained.
struct ClickRipples {
    /// x, y in screen space, and the time the click happened. A far-past time
    /// means the slot is empty.
    float3 clicks[5];
    float type;         // -1 none, 0 box, 1 circle
    float scale;
    float speed;        // already multiplied by the click ripple's own speed
    float thickness;
    float glyphHeightToWidth;
    float lifetime;     // seconds before a ring is dropped
    float _pad0;
    float _pad1;
};

/// One expanding ring per click, on the same footing as the automatic ripples.
///
/// The wave travels outward from where it was clicked, thins as it goes, and
/// fades out — an automatic ripple repeats forever, so it has no need to end,
/// but one of these has to stop being drawn or it would hang around as a
/// stationary line at the edge of the screen.
static inline float getClickRipples(float simTime, float2 screenPos,
                                    constant ClickRipples &c) {
    int type = int(c.type);
    if (type < 0) { return 0.0; }

    float total = 0.0;
    for (int i = 0; i < 5; i++) {
        float3 click = c.clicks[i];
        float age = simTime - click.z;
        if (age < 0.0 || age > c.lifetime) { continue; }

        float2 offset = (screenPos - click.xy) * 2.0;
        float distance = 0.0;
        if (type == 0) {
            float2 boxDistance = abs(offset) * float2(1.0, c.glyphHeightToWidth);
            distance = max(boxDistance.x, boxDistance.y);
        } else {
            distance = length(offset);
        }

        float value = age * c.speed * c.scale - distance;
        if (value > 0.0 && value < c.thickness) {
            // Fading with age rather than with distance, so the ring stays
            // even in brightness as it grows instead of thinning on one side.
            total += 0.75 * saturate(1.0 - age / c.lifetime);
        }
    }
    return total;
}

fragment float4 effectFragment(ComputeVaryings in [[stage_in]],
                               constant RainUniforms &u [[buffer(0)]],
                               constant ClickRipples &c [[buffer(1)]]) {
    GridCoords g = gridCoords(in.position, u);
    float simTime = u.time * u.animationSpeed;

    float multiplied = 1.0 + getThunder(simTime, g.screenPos, u);
    float added = getRipple(simTime, g.screenPos, u) + getClickRipples(simTime, g.screenPos, c);

    return float4(multiplied, added, 0.0, 0.0);
}

// MARK: - Render pass

struct RainVaryings {
    float4 position [[position]];
    float2 uv;
    float4 raindrop;
    float4 symbol;
    float4 effect;
    float depth;
    /// How much of this quad's light belongs to this pass. One in the middle of
    /// the band, tapering to nothing at its edges, so a column crossing from
    /// one band to the next hands its light over rather than jumping.
    float share;
};

// [tl, tr, br, tl, br, bl] — same winding as the original's quadVertices.
constant float2 kQuadCorners[6] = {
    float2(0.0, 0.0), float2(0.0, 1.0), float2(1.0, 1.0),
    float2(0.0, 0.0), float2(1.0, 1.0), float2(1.0, 0.0)
};

// Camera and model transform for volumetric mode. Kept in its own buffer so
// adding it did not disturb the validated RainUniforms layout.
struct CameraUniforms {
    float4x4 camera;
    float4x4 transform;
};

vertex RainVaryings rainVertex(uint vertexID [[vertex_id]],
                               constant RainUniforms &u [[buffer(0)]],
                               constant uint2 &quadGrid [[buffer(1)]],
                               constant CameraUniforms &cam [[buffer(2)]],
                               texture2d<float> raindropState [[texture(0)]],
                               texture2d<float> symbolState [[texture(1)]],
                               texture2d<float> effectState [[texture(2)]]) {
    uint quadIndex = vertexID / 6;
    uint cornerIndex = vertexID % 6;

    float2 aPosition = float2(float(quadIndex % quadGrid.x), float(quadIndex / quadGrid.x));
    float2 aCorner = kQuadCorners[cornerIndex];

    RainVaryings out;

    // How far along this column is, and whether this pass is the one that draws
    // it.
    //
    // **A column is the unit of depth here.** `aPosition.x` is the column and
    // nothing else feeds the hash, so every glyph in a column shares one depth
    // and the whole column slides forward together. That is what makes a slice
    // of depth a sensible thing to render on its own: it is a set of whole
    // columns, and a column is never half in and half out except by the
    // deliberate fade below.
    //
    // The blur wants columns grouped by *how blurred* they are, and a handful
    // of bands is enough for that — but a column crossing a band boundary would
    // jump between two blur widths, and since depth moves continuously with
    // time it would jump over and over. So the bands overlap: inside the fade a
    // column is drawn by **both** passes, with shares that sum to one, and its
    // light crosses over gradually instead.
    //
    // Computed before anything else so a quad this pass does not want costs a
    // hash, a fract and a degenerate triangle — not three state-texture reads.
    float quadDepth = 0.0;
    out.depth = 0.0;
    out.share = 1.0;
    if (u.volumetric != 0) {
        float startDepth = randomFloat(float2(aPosition.x, 0.0));
        quadDepth = fract(startDepth + u.time * u.animationSpeed * u.forwardSpeed);
        out.depth = quadDepth;

        if (u.sliceFade > 0.0) {
            // The ramps are **centred on the band's edges**, not laid outside
            // them, and that is the whole trick. Two neighbouring bands then
            // ramp across the same stretch of depth in opposite directions, so
            // their shares sum to exactly one everywhere and a column loses
            // nothing on the way across. Ramps laid outside the edges would
            // overlap at full strength and the column would brighten as it
            // passed a boundary.
            float ramp = 2.0 * u.sliceFade;
            float rising = saturate((quadDepth - (u.sliceLo - u.sliceFade)) / ramp);
            float falling = saturate(((u.sliceHi + u.sliceFade) - quadDepth) / ramp);
            out.share = min(rising, falling);
            if (out.share <= 0.0) {
                // Behind the camera and the same point for all six corners, so
                // the triangles have no area and are thrown away early.
                out.position = float4(0.0, 0.0, -2.0, 1.0);
                out.uv = float2(0.0);
                out.raindrop = float4(0.0);
                out.symbol = float4(0.0);
                out.effect = float4(0.0);
                return out;
            }
        }
    }

    out.uv = (aPosition + aCorner) * u.quadSize;

    // The half is what stops a quad reading the cell above it.
    //
    // Volumetric mode reads each cell's state once, here, and hands it to the
    // fragment shader — the 2D path samples per fragment instead, which is why
    // this only ever went wrong in 3D. A nearest sample takes the texel at
    // floor(uv * size), so the corner of cell j, at j * (1/rows), sits exactly
    // on the boundary between j-1 and j. `quadSize` is a rounded Float, so
    // j * (1/rows) * rows lands a hair under j about as often as on it, and the
    // sample falls into the cell above. Whole rows, always the same ones for a
    // given grid, drew their neighbour's glyph: "wake up neo" came out as
    // "wwke uu nee", each wrong letter a copy of the one before it.
    //
    // The original does the same thing, and hides it: the miss depends on how
    // 1/rows rounds, and the default 80 rows happens to be one of the sizes
    // that divides cleanly. 2592 of the first 4096 grid sizes do not — 100,
    // 200 and 400 among them — so raising the column count walked into it.
    // Aiming at the centre of the cell leaves half a texel of slack, which no
    // grid size in that range comes close to spending.
    float2 stateUV = (aPosition + 0.5) * u.quadSize;
    out.raindrop = raindropState.sample(stateSampler, stateUV);
    out.symbol   = symbolState.sample(stateSampler, stateUV);
    out.effect   = effectState.sample(stateSampler, stateUV);

    float2 position = (aPosition * float2(1.0, u.glyphVerticalSpacing)
                       + aCorner * float2(u.density, 1.0)) * u.quadSize;
    if (u.volumetric != 0) {
        position.y += randomFloat(float2(aPosition.x, 1.0)) * u.quadSize.y;
    }

    float4 pos = float4((position - 0.5) * 2.0, quadDepth, 1.0);

    // Convention note 2: flip so uv.y = 0 lands at the top of the screen,
    // matching Metal's texture origin, which in turn keeps glyphs upright.
    // Done before the projection so both paths share it.
    pos.y = -pos.y;

    if (u.volumetric != 0) {
        pos.x /= u.glyphHeightToWidth;
        pos = cam.camera * cam.transform * pos;
    } else {
        pos.xy *= u.screenSize;
    }

    out.position = pos;
    return out;
}

/// Screen uv → picture uv, filling the screen without distorting the picture.
///
/// `pictureScale` is under 1 on whichever axis has to be cropped, so the
/// sampled window is a centred sub-rectangle of the picture — the same thing
/// "Fill Screen" does in Desktop settings. Stretching a photograph to the
/// shape of the display instead is the one thing nobody wants.
static inline float2 coverUV(float2 uv, float2 pictureScale) {
    return (uv - 0.5) * pictureScale + 0.5;
}

static inline float median3(float3 i) {
    return max(min(i.r, i.g), min(max(i.r, i.g), i.b));
}

static inline float modI(float a, float b) {
    float m = a - floor((a + 0.5) / b) * b;
    return floor(m + 0.5);
}

static inline float2 getUV(float2 uv, constant RainUniforms &u) {
    if (u.volumetric != 0) { return uv; }

    if (u.isPolar != 0) {
        // Curved space, so letters appear to radiate from overhead.
        uv -= 0.5;
        uv *= 0.5;
        uv.y -= 0.5;
        float radius = length(uv);
        float angle = atan2(uv.y, uv.x) / (2.0 * PI) + 0.5;
        uv = float2(fract(angle * 4.0 - 0.5), 1.5 * (1.0 - sqrt(radius)));
    } else {
        // Slant, scaled so the viewport stays covered.
        uv = float2(
            (uv.x - 0.5) * u.slantVec.x + (uv.y - 0.5) * u.slantVec.y,
            (uv.y - 0.5) * u.slantVec.x - (uv.x - 0.5) * u.slantVec.y
        ) * u.slantScale + 0.5;
    }

    uv.y /= u.glyphHeightToWidth;
    return uv;
}

// Convention note 3: the original flips the atlas row here
// (`symbolY = gridSize.y - symbolY - 1`) because its atlases are uploaded
// with flipY. Ours are not, so glyph 0 is already the top-left cell.
static inline float2 getSymbolUV(float index, float2 gridSize) {
    float symbolX = modI(index, gridSize.x);
    float symbolY = (index - symbolX) / gridSize.x;
    return float2(symbolX, symbolY);
}

/// Resolves one MSDF sample at a position inside the glyph's own cell.
///
/// Taps that fall outside the cell return nothing rather than sampling, which
/// keeps a blurred glyph from bleeding into whatever sits in the neighbouring
/// atlas cell — those are unrelated characters, not more of this one.
///
/// `atlasStep` is how far one screen pixel moves across the atlas, and it must
/// be measured by the caller from the **continuous** grid coordinate. Taking
/// `fwidth(atlasUV)` here instead looks equivalent and is not: the local
/// coordinate is a `fract()`, so its derivative explodes on every cell seam.
/// The whole 2x2 quad straddling a seam then loses its sharpening term, falls
/// back to the raw distance field, and draws a faint rectangle around the cell.
/// Against the rain that is invisible — the film's glyphs sit well inside their
/// cells — but a message glyph reaches its cell edge, so every written letter
/// wore a box. Diagnosed by rendering with the rain switched off and the boxes
/// staying put.
static inline float sampleGlyphCoverage(texture2d<float> atlas,
                                        float2 localUV,
                                        float2 cell,
                                        float2 gridSize,
                                        float2 atlasSize,
                                        float pxRange,
                                        float2 atlasStep) {
    if (localUV.x < 0.0 || localUV.x > 1.0 || localUV.y < 0.0 || localUV.y > 1.0) {
        return 0.0;
    }
    float2 atlasUV = (localUV + cell) / gridSize;
    float2 unitRange = float2(pxRange) / atlasSize;
    float2 screenTexSize = float2(1.0) / max(atlasStep, float2(1e-8));
    float screenPxRange = max(0.5 * dot(unitRange, screenTexSize), 1.0);

    float signedDistance = median3(atlas.sample(linearSampler, atlasUV).rgb);
    return clamp(screenPxRange * (signedDistance - 0.5) + 0.5, 0.0, 1.0);
}

static inline float2 getSymbol(float2 uv, float index,
                               constant RainUniforms &u,
                               texture2d<float> glyphMSDF,
                               texture2d<float> glintMSDF,
                               texture2d<float> messageMSDF,
                               texture2d<float> clockMSDF,
                               float kind) {
    float2 gridUV = uv * float2(u.numColumns, u.numRows);

    // How far one screen pixel travels across a cell, measured *before* the
    // wrap. See `sampleGlyphCoverage` for why this cannot be taken afterwards.
    float crop = clamp(1.0 - u.glyphEdgeCrop, 0.0, 1.0);
    float2 cellStep = fwidth(gridUV) * crop;

    uv = fract(gridUV);
    uv -= 0.5;
    uv = u.glyphTransform * uv;
    uv *= crop;
    uv += 0.5;

    // A blank cell inside a phrase draws nothing at all.
    if (cellIsBlank(kind)) { return float2(0.0); }

    // A written letter comes from its own atlas, so the rain can keep the
    // film's glyphs while the message is in a typeface anyone can read. The
    // clock has an atlas of its own when its typeface differs from the
    // phrases'; when they match, both of these are the same texture.
    if (cellIsLetter(kind)) {
        bool fromClock = cellIsClock(kind);
        float2 grid = fromClock ? u.clockGridSize : u.messageGridSize;
        float2 size = fromClock ? u.clockMSDFSize : u.messageMSDFSize;
        float2 cell = getSymbolUV(index, grid);
        float coverage = fromClock
            ? sampleGlyphCoverage(clockMSDF, uv, cell, grid, size, u.msdfPxRange,
                                  cellStep / grid)
            : sampleGlyphCoverage(messageMSDF, uv, cell, grid, size, u.msdfPxRange,
                                  cellStep / grid);
        return float2(coverage, 0.0);
    }

    float2 cell = getSymbolUV(index, u.glyphTextureGridSize);
    float2 atlasStep = cellStep / u.glyphTextureGridSize;

    float2 symbol = float2(0.0);
    symbol.r = sampleGlyphCoverage(glyphMSDF, uv, cell, u.glyphTextureGridSize,
                                   u.glyphMSDFSize, u.msdfPxRange, atlasStep);
    if (u.isolateGlint != 0) {
        symbol.g = sampleGlyphCoverage(glintMSDF, uv, cell, u.glyphTextureGridSize,
                                       u.glintMSDFSize, u.msdfPxRange, atlasStep);
    }
    return symbol;
}

// MARK: - The dive (deep-matrix's rainPass.dive.glsl)
//
// How a sheet of rain is seen while a dive zooms it, and what the glyphs show
// once they open. Must match `DiveDrawUniformsSwift`. With `on` at 0 none of it
// applies and the rain is drawn as ever.

struct DiveDrawUniforms {
    float2 centre;      // state uv the screen's centre looks at, unzoomed: c
    float2 aim;         // where the aim is on the screen, in state uv: a
    float2 home;        // the screen's centre in state uv, unzoomed: h
    float2 pick;        // the chosen glyph's cell (row 0 at the top); -1 none
    float2 worldSize;   // the world behind the glyph, as drawn, in pixels
    float scale;        // state uv per unzoomed state uv: s (uv = c + (flat - h - a) s)
    float on;
    float portal;       // the main rain mid-dive: its glyphs open onto rain
    float open;
    float bright;
    float fill;         // how much of their own light the other glyphs keep
    float chosenFill;   // and the chosen one (its glow)
    float flash;
    float floorLight;   // how dark the rain seen in a glyph may go
    float cellPx;       // this sheet's cell on the screen, in pixels
    float glyphColumns; // columns of the rain inside a glyph, across it
    float seed;         // this rain's seed, for the rains in its glyphs
    float shape;        // glyphs too small to read drawn as their average
    float workedTime;   // the clock of the rains worked out here
    // The front rain: glued to the chosen glyph, in its own cells.
    float2 frontShift;  // its cell at the aim, from home
    float2 frontAim;    // where the aim is on the screen, main cells from its centre
    float2 frontTurnX;  // how the curve turns it (polar), by columns
    float2 frontTurnY;
    float2 madeFront;   // the glyph whose rain it is, for its seed (Made of rain)
    float frontLevel;   // how much of it the chosen glyph shows
    float inner;        // how much of the world behind the chosen glyph shows
    float frontScale;   // its cells per main cell on the screen: 1 / its zoom
    float frontPx;      // its cell on the screen, in pixels
    float frontSeed;
    float frontOver;    // above 0: this draw is the front rain alone, this bright
    float madeFrontSeed;
    float glow;         // rain too small to read, shown this bright
    float normalPx;     // a main cell at rest, in pixels
    float made;         // Made of rain: this sheet's glyphs are windows
    float madeOn;       // Made of rain at all: the worked rains' pace and light
    float madeOwn;
    float madeSpeed;
    float madeBright;
    float winOn;        // 1: a sheet's glyphs open in the dive; 2: the front sheet's rain
    float winColumns;
    float winSeed;
    float winOwn;
    float winOpenAt;
    float winCellPx;
    float winTime;
    float wash;         // the chosen glyph's light, washed over everything
    float2 chosenTint;  // the chosen glyph's colour: tint table entry, how much
    float worldScale;   // the world drawn at this share, in its texture's corner
    float maskUnused;
    float mask;         // the one-glyph mask: 1 skip where the chosen glyph covers, 2 outside its strokes
    float fadeOut;      // the sheets behind, faded out late in a dive (Stop in a dive)
    float2 maskPad;
};

static inline bool diveInGrid(float2 uv) {
    return all(uv >= 0.0) && all(uv < 1.0);
}

// Seeds are whole numbers below 2^24, exact in floats.
static inline float diveMod(float x, float y) {
    float r = x - floor(x / y) * y;
    if (r < 0.0) r += y;
    if (r >= y) r -= y;
    return r;
}
static inline float diveSeedOf(float seed, float2 cell) {
    float a = diveMod(seed * 171.0 + diveMod(cell.x, 1000.0) * 7.0 + 1.0, 30269.0);
    float b = diveMod(a * 172.0 + diveMod(cell.y, 1000.0) * 13.0 + 3.0, 30307.0);
    return diveMod(b * 170.0 + 5.0, 30323.0);
}
static inline float diveRainAt(float row, float offset, float speed, float t,
                               constant RainUniforms &u) {
    float rainTime = (row * 0.01 + offset + t * u.fallSpeed * speed) / u.raindropLength;
    if (u.loops == 0) rainTime = wobble(rainTime);
    return 1.0 - fract(rainTime);
}
/// A rain worked out on the spot: its light at a cell, R the glyphs', G a
/// head's. Rows count up, as the raindrop pass's do.
static inline float3 diveLit(float t, float2 cell, float seed, constant RainUniforms &u) {
    float s = seed / 30323.0 * 731.17;
    float offset = randomFloat(float2(cell.x, s)) * 1000.0;
    float speed = u.loops != 0 ? 0.5 : randomFloat(float2(cell.x + 0.1, s)) * 0.5 + 0.5;
    float b = diveRainAt(cell.y, offset, speed, t, u);
    bool cursor = u.isolateCursor != 0 && b > diveRainAt(cell.y - 1.0, offset, speed, t, u);
    float base = b * u.baseContrast + u.baseBrightness;
    if (u.brightnessOverride > 0.0 && base > u.brightnessThreshold && !cursor) {
        base = u.brightnessOverride;
    }
    return float3(cursor ? float2(0.0, base) : float2(base, 0.0), 0.0);
}
static inline float diveSymbol(float t, float2 cell, float seed, constant RainUniforms &u,
                               texture2d<float> table) {
    float s = seed / 30323.0;
    float phase = t * u.cycleSpeed * 60.0 + randomFloat(cell + float2(s * 97.3, 0.37));
    return pickGlyph(randomFloat(cell + float2(fract(floor(phase) * 0.0137) * 113.0 + s * 53.1,
                                               s * 211.7)), table);
}
/// A glyph's strokes at a point of its cell, sharp at the cell's size.
static inline float diveStroke(float2 inCell, float index, float cellPx,
                               constant RainUniforms &u, texture2d<float> glyphMSDF) {
    float crop = clamp(1.0 - u.glyphEdgeCrop, 0.0, 1.0);
    float2 uv = (u.glyphTransform * (inCell - 0.5)) * crop + 0.5;
    float2 cell = getSymbolUV(index, u.glyphTextureGridSize);
    float2 atlasStep = float2(crop / max(cellPx, 1e-3)) / u.glyphTextureGridSize;
    return sampleGlyphCoverage(glyphMSDF, uv, cell, u.glyphTextureGridSize, u.glyphMSDFSize,
                               u.msdfPxRange, atlasStep);
}
// How bright a glyph too small to make out looks, all told.
#define DIVE_AVERAGE 0.3
static inline float diveShape(float stroke, float cellPx) {
    return mix(DIVE_AVERAGE, stroke, smoothstep(2.0, 6.0, cellPx));
}
/// Rain too small to read is dim, all told; while it is that small it is shown
/// brighter (Glow), easing to its true brightness as its glyphs take shape.
static inline float diveGain(float cellPx, constant DiveDrawUniforms &d) {
    float n = max(d.normalPx, 1e-3);
    return mix(d.glow, 1.0, smoothstep(min(2.0, 0.25 * n), min(8.0, 0.9 * n), cellPx));
}
/// The worked rains' clock: Made of rain's pace.
static inline float diveWorkedClock(constant DiveDrawUniforms &d) {
    return d.workedTime * (d.madeOn > 0.5 ? d.madeSpeed : 1.0);
}
/// The rain inside any glyph but the chosen one, glued to it.
static inline float3 diveWorkedRain(float2 q, float cellPx, float seed,
                                    constant RainUniforms &u, constant DiveDrawUniforms &d,
                                    texture2d<float> glyphMSDF, texture2d<float> table) {
    float2 cell = floor(q);
    float t = diveWorkedClock(d);
    // (Rows down here, up in the rain's sums.)
    float3 lit = diveLit(t, float2(cell.x, -cell.y), seed, u);
    float shape = DIVE_AVERAGE;
    if (cellPx > 1.5) {
        shape = diveShape(diveStroke(q - cell, diveSymbol(t, cell, seed, u, table),
                                     cellPx, u, glyphMSDF), cellPx);
    }
    return lit * shape * diveGain(cellPx, d) * (d.madeOn > 0.5 ? d.madeBright : 1.0);
}
/// The front rain at a point of its grid (cells): the rain the chosen glyph
/// held, a glyph in every cell, glued to the glyph as the camera nears it and
/// flown through after. Grown big, its own glyphs open onto rain of their own.
static inline float4 diveFrontRain(float2 q, float cellPx, float seed,
                                   constant RainUniforms &u, constant DiveDrawUniforms &d,
                                   texture2d<float> glyphMSDF, texture2d<float> table) {
    float2 cell = floor(q);
    float s = d.madeOn > 0.5 ? diveSeedOf(d.madeFrontSeed, d.madeFront)
                             : diveSeedOf(seed, float2(3.0, 7.0));
    float t = diveWorkedClock(d);
    float3 lit = diveLit(t, float2(cell.x, -cell.y), s, u);
    float shape = DIVE_AVERAGE;
    if (cellPx > 1.5) {
        shape = diveShape(diveStroke(q - cell, diveSymbol(t, cell, s, u, table), cellPx, u,
                                     glyphMSDF), cellPx);
    }
    float shows = saturate(lit.r + lit.g);
    float3 color = lit * shape * diveGain(cellPx, d) * (d.madeOn > 0.5 ? d.madeBright : 1.0);
    float columns = max(6.0, floor(d.glyphColumns / 3.0));
    float open = smoothstep(1.8, 4.6, cellPx / columns);
    if (open > 0.0) {
        float3 seen = float3(0.0);
        if (shape > 0.0) {
            float2 home = d.home * u.numColumns;
            float3 inside = diveWorkedRain(home + (q - cell - 0.5) * columns, cellPx / columns,
                                           diveSeedOf(seed + 17.31, cell), u, d, glyphMSDF,
                                           table);
            float window = max(smoothstep(0.0, 0.35, shows), 0.6);
            seen = shape * window * inside * 1.4;
        }
        color = mix(color, seen + color * 0.3, open);
    }
    return float4(color, shape * smoothstep(0.0, 0.4, shows));
}
/// Where the curve puts a point of the flat picture (state uv), as `getUV`
/// does; flat, nothing at all.
static inline float2 diveWarp(float2 p, constant RainUniforms &u) {
    if (u.isPolar == 0) return p;
    float2 uv = float2(p.x, p.y * u.glyphHeightToWidth) - 0.5;
    uv *= 0.5;
    uv.y -= 0.5;
    float radius = length(uv);
    float angle = atan2(uv.y, uv.x) / (2.0 * PI) + 0.5;
    return float2(fract(angle * 4.0 - 0.5), 1.5 * (1.0 - sqrt(radius)) / u.glyphHeightToWidth);
}
/// The front rain at a point of the screen (the flat picture, in state uv).
static inline float4 diveFrontAt(float2 flat, constant RainUniforms &u,
                                 constant DiveDrawUniforms &d,
                                 texture2d<float> glyphMSDF, texture2d<float> table) {
    float2 o = (flat - d.home) * u.numColumns - d.frontAim;
    float2x2 turn = float2x2(d.frontTurnX, d.frontTurnY);
    float2 q = d.home * u.numColumns + d.frontShift + turn * o * d.frontScale;
    return diveFrontRain(q, d.frontPx, d.frontSeed, u, d, glyphMSDF, table);
}

static inline float3 getBrightness(float4 raindrop, float4 effect,
                                   float emphasis, bool writtenCursor, bool fromClock,
                                   float quadDepth, float2 uv,
                                   constant RainUniforms &u,
                                   texture2d<float> baseTexture,
                                   texture2d<float> glintTexture) {
    float base = raindrop.r + max(0.0, 1.0 - raindrop.a * 5.0);
    bool isCursor = bool(raindrop.g) && (u.isolateCursor != 0);
    float glint = base;
    float multipliedEffects = effect.r;
    float addedEffects = effect.g;

    float2 textureUV = fract(uv * float2(u.numColumns, u.numRows));

    base = base * u.baseContrast + u.baseBrightness;
    if (u.hasBaseTexture != 0) {
        base *= baseTexture.sample(linearSampler, textureUV).r;
    }
    glint = glint * u.glintContrast + u.glintBrightness;
    if (u.hasGlintTexture != 0) {
        glint *= glintTexture.sample(linearSampler, textureUV).r;
    }

    // Modes that don't fade glyphs pin their brightness here instead.
    if (u.brightnessOverride > 0.0 && base > u.brightnessThreshold && !isCursor) {
        base = u.brightnessOverride;
    }

    base = base * multipliedEffects + addedEffects;
    glint = glint * multipliedEffects + addedEffects;

    // Written text, in two parts, which is what the legibility setting moves
    // between.
    //
    // *Revealed* brightens rain that is already falling through a letter. At
    // zero legibility that is all there is, so the words only surface where
    // the rain happens to be.
    //
    // *Held* lights the cell whether or not any rain is there. This has to be
    // a floor rather than something added, because by this point an empty cell
    // sits at baseBrightness — around -0.5 — and adding to that just produces
    // a less negative number that still clamps away to nothing. Taking the
    // larger of the two is what makes the text hold its own against the dark.
    if (emphasis > 0.0) {
        float revealed = base * (1.0 + emphasis);
        // The clock and the phrases keep their own legibility: one is often
        // drawn large as a shape while the other is written at the rain's own
        // scale, and a setting that suits one cannot suit the other.
        float legibility = fromClock ? u.clockLegibility : u.wordLegibility;
        float held = emphasis * legibility * 1.25;
        base = max(revealed, held);
        glint = max(glint * (1.0 + emphasis), held);
    }

    if (u.volumetric != 0 && u.showDebugView == 0) {
        base = base * min(1.0, quadDepth);
        glint = glint * min(1.0, quadDepth);
    }

    // The cursor writing a word takes the cursor's colour whatever the text
    // is otherwise set to: that leading character is the whole point of the
    // effect, and it is the rain's own cursor by any other name.
    uint usesCursorColor = fromClock ? u.clockUsesCursorColor : u.wordUsesCursorColor;
    bool asCursor = isCursor || writtenCursor
        || (emphasis > 0.5 && usesCursorColor != 0);
    float2 pair = (asCursor ? float2(0.0, 1.0) : float2(1.0, 0.0)) * base;
    // Written cells are exempt from the "has this column been activated yet"
    // gate: text asked to be shown, and the intro sweep is no reason to
    // withhold it.
    float visible = max(raindrop.b, emphasis > 0.0 ? 1.0 : 0.0);
    return float3(pair, glint) * visible * u.layerBrightness;
}

/// One glyph's light, as both rain fragments draw it. `effectOut` hands the
/// cell's effect state back, since its B and A say which colour the light is.
// MARK: - The lean shader (deep-matrix's leanShader, 8 Dec)
//
// The rain's fixed settings written into its shader as function constants
// when its pipelines are made, so the code they switch off is left out. Not
// given (leanShader=false), every branch is kept and decided as it runs.
constant bool fcLean [[function_constant(20)]];
constant bool fcDive [[function_constant(21)]];
constant bool fcMade [[function_constant(22)]];
constant bool fcWin [[function_constant(23)]];
constant bool fcVol [[function_constant(24)]];
constant bool fcPolar [[function_constant(25)]];
constant bool fcDebug [[function_constant(26)]];
constant bool kLean = is_function_constant_defined(fcLean) && fcLean;
constant bool kDive = !kLean || (is_function_constant_defined(fcDive) && fcDive);
constant bool kMade = !kLean || (is_function_constant_defined(fcMade) && fcMade);
constant bool kWin = !kLean || (is_function_constant_defined(fcWin) && fcWin);
constant bool kVol = !kLean || (is_function_constant_defined(fcVol) && fcVol);
constant bool kPolar = !kLean || (is_function_constant_defined(fcPolar) && fcPolar);
constant bool kDebug = !kLean || (is_function_constant_defined(fcDebug) && fcDebug);

static inline float4 rainLight(RainVaryings in,
                               constant RainUniforms &u,
                               texture2d<float> raindropState,
                               texture2d<float> symbolState,
                               texture2d<float> effectState,
                               texture2d<float> glyphMSDF,
                               texture2d<float> glintMSDF,
                               texture2d<float> baseTexture,
                               texture2d<float> glintTexture,
                               texture2d<float> messageMSDF,
                               texture2d<float> clockMSDF,
                               constant DiveDrawUniforms &d,
                               texture2d<float> glyphIndices,
                               texture2d<float> diveWorld,
                               texture2d<float> diveWorldTint,
                               thread float4 &effectOut,
                               thread float &worldLight,
                               thread float3 &worldTint) {
    float2 uv = getUV(in.uv, u);
    worldLight = 0.0;
    worldTint = float3(0.0);

    bool vol = kVol && u.volumetric != 0;
    bool diving = kDive && d.on > 0.5 && !vol;
    // The flat picture: the camera works on it, and in polar the curve is
    // put on after (deep-matrix's diveUV and diveWarp).
    bool polar = kPolar && u.isPolar != 0;
    float2 flat = polar ? float2(in.uv.x, in.uv.y / u.glyphHeightToWidth) : uv;

    // The front rain alone, over the world behind or the screen: glued to the
    // glyph come through, lingering after; and the chosen glyph's light,
    // washed over all of it.
    if (diving && d.frontOver >= 0.0 && (d.frontOver > 0.0 || d.wash > 0.0)) {
        // In the chosen glyph's own colour (the tint table entry it asks for).
        effectOut = float4(1.0, 0.0, d.chosenTint);
        float4 front = d.frontOver > 0.0
            ? diveFrontAt(flat, u, d, glyphMSDF, glyphIndices) * d.frontOver : float4(0.0);
        return float4(front.rgb + float3(d.wash, 0.0, 0.0), front.a) * in.share;
    }

    if (diving) {
        uv = diveWarp(d.centre + (flat - d.home - d.aim) * d.scale, u);
    }
    float4 raindropData, symbolData, effectData;
    if (vol) {
        raindropData = in.raindrop;
        symbolData = in.symbol;
        effectData = in.effect;
    } else if (diving && !diveInGrid(uv)) {
        // Past the grid's edges, which the dive can bring onto the screen: the
        // rain worked out as the raindrop pass would, so its columns carry on.
        float2 cell = floor(uv * float2(u.numColumns, u.numRows));
        float2 glyphPos = float2(cell.x + 0.5, u.numRows - (cell.y + 0.5));
        float simTime = u.time * u.animationSpeed;
        float b = getRainBrightness(simTime, glyphPos, u);
        float below = getRainBrightness(simTime, glyphPos + float2(0.0, -1.0), u);
        raindropData = float4(b, b > below ? 1.0 : 0.0, 1.0, 1.0);
        symbolData = float4(diveSymbol(simTime, cell, u.columnSeed, u, glyphIndices), 0.0, 0.0, 0.0);
        effectData = float4(1.0, 0.0, 0.0, 0.0);
    } else {
        raindropData = raindropState.sample(stateSampler, uv);
        symbolData = symbolState.sample(stateSampler, uv);
        effectData = effectState.sample(stateSampler, uv);
    }
    effectOut = effectData;

    float emphasis = symbolData.a;
    float kind = symbolData.b;
    // Only a letter carries the cursor flag; in a cycling cell that channel is
    // the glyph's age, and reading it as a cursor would light the wrong cells.
    bool writtenCursor = cellIsLetter(kind) && symbolData.g > 0.5;
    float3 brightness = getBrightness(raindropData, effectData, emphasis, writtenCursor,
                                      cellIsClock(kind),
                                      in.depth, uv, u, baseTexture, glintTexture);

    // Nothing is blurred here. Every glyph is drawn sharp, and whatever blur a
    // pass wants is done to the finished picture of that pass — the same
    // arrangement for a faux-3D sheet as for a slice of volumetric depth. A
    // blur applied inside the cell can never spread light past the cell, since
    // the neighbouring cell of the atlas holds an unrelated character, and past
    // about a third of a cell that shows as a grid of soft squares.
    float2 symbol = getSymbol(uv, symbolData.r, u, glyphMSDF, glintMSDF,
                              messageMSDF, clockMSDF, kind);
    // A zoomed-out sheet's glyphs too small to read: their average, not a
    // speckle.
    if (diving && d.shape > 0.5) {
        symbol.r = diveShape(symbol.r, d.cellPx);
    }

    if (kDebug && u.showDebugView != 0) {
        float3 debug = float3(
            raindropData.g,
            float2(1.0 - ((1.0 - raindropData.r) * 3.0),
                   1.0 - ((1.0 - raindropData.r) * 8.0)) * (1.0 - raindropData.g)
        ) * symbol.r;
        return float4(debug, 1.0);
    }

    // How much of what is behind this glyph it covers, carried in alpha for
    // the "over" blend (from deep-matrix): its strokes hide what is there and
    // the space between them stays clear. Wholly while it can be clearly seen,
    // however dim its layer — measured after the contrast, since a fading
    // glyph goes dark well before its drop does — and see-through only in the
    // last of its fading. 0 with the opacity off, which the additive blend
    // ignores anyway.
    float cover = 0.0;
    float shows = saturate(max(brightness.r, brightness.g)
                           / max(u.layerBrightness, 1e-4));
    if (u.glyphOpacity > 0.0) {
        cover = u.glyphOpacity * symbol.r * smoothstep(0.0, 0.4, shows);
    }

    float3 color = float3(brightness.rg * symbol.r, brightness.b * symbol.g);
    float2 grid = uv * float2(u.numColumns, u.numRows);
    float2 cell = floor(grid);
    float2 home = d.home * u.numColumns;
    bool made = kMade && d.made > 0.5 && !vol;
    if ((diving && d.portal > 0.5) || made) {
        // The glyphs open: the chosen one onto the world behind it, already
        // drawn, and the front rain until that comes in; the rest each onto a
        // rain of its own, glued to it. What is inside shows only through the
        // strokes, never darker than the floor, brightening to full as the
        // glyph nears. Made of rain, they are open from the start.
        bool chosen = diving && d.portal > 0.5 && all(cell == d.pick);
        float opened = made ? 1.0 : d.open;
        float3 own = color;
        if (opened > 0.0) {
            float3 seen = float3(0.0);
            if (symbol.r > 0.0) {
                float lit = saturate(brightness.r + brightness.g);
                float window = mix(max(smoothstep(0.0, 0.35, lit), d.floorLight), 1.0, d.bright);
                float3 inside;
                if (chosen) {
                    float2 at = in.position.xy * d.worldScale / max(d.worldSize, float2(1.0));
                    float3 world = diveWorld.sample(linearSampler, at).rgb;
                    inside = world;
                    float worldShare = 1.0;
                    if (d.inner < 1.0 && d.frontLevel > 0.0) {
                        float3 front = diveFrontAt(flat, u, d, glyphMSDF, glyphIndices).rgb
                            * d.frontLevel;
                        inside = mix(front, world, d.inner);
                        worldShare = d.inner;
                    }
                    float through = opened * symbol.r * window * worldShare;
                    worldLight = through * (world.r + world.g);
                    worldTint = through * diveWorldTint.sample(linearSampler, at).rgb;
                } else {
                    inside = diveWorkedRain(home + (grid - cell - 0.5) * d.glyphColumns,
                                            d.cellPx / d.glyphColumns,
                                            diveSeedOf(d.seed, cell), u, d, glyphMSDF,
                                            glyphIndices);
                }
                seen = symbol.r * window * inside;
            }
            float kept = (chosen ? d.chosenFill : d.fill) * (made ? d.madeOwn : 1.0);
            color = mix(own, seen + own * kept, opened);
            cover = symbol.r * max(opened, cover);
        }
        // The glyph just picked lights up like a drop's head, for a moment.
        if (d.flash > 0.0 && chosen) {
            float lit = symbol.r * d.flash;
            color.r = max(color.r, min(1.0, lit));
            color.g += 0.8 * lit;
            cover = max(cover, min(1.0, lit));
        }
    }

    if (kWin && d.winOn > 1.5 && !vol) {
        // The front sheet's glyphs, made of rain of their own: lit where its
        // drops are, dark where they have gone, over a glow of their own.
        float2 inner = home + (grid - cell - 0.5) * d.winColumns;
        float2 innerCell = floor(inner);
        float seed = diveSeedOf(d.winSeed, cell);
        float px = d.winCellPx / d.winColumns;
        float3 lit = float3(0.0);
        float shape = DIVE_AVERAGE;
        if (symbol.r > 0.0) {
            lit = diveLit(d.winTime, float2(innerCell.x, -innerCell.y), seed, u);
            if (px > 1.5) {
                shape = diveShape(diveStroke(inner - innerCell,
                                             diveSymbol(d.winTime, innerCell, seed, u,
                                                        glyphIndices), px, u, glyphMSDF), px);
            }
        }
        float window = max(smoothstep(0.0, 0.35, shows), 0.6);
        color = symbol.r * window * lit * shape * 1.4 + color * d.winOwn;
    } else if (kWin && d.winOn > 0.5 && diving && !vol) {
        // A faux 3D sheet's glyphs, grown in the dive, open onto a rain of
        // their own, as the main rain's do.
        float open = smoothstep(d.winOpenAt, d.winOpenAt * 2.5, d.winCellPx / d.winColumns);
        if (open > 0.0) {
            float3 seen = float3(0.0);
            if (symbol.r > 0.0) {
                float3 inside = diveWorkedRain(home + (grid - cell - 0.5) * d.winColumns,
                                               d.winCellPx / d.winColumns,
                                               diveSeedOf(d.winSeed, cell), u, d, glyphMSDF,
                                               glyphIndices);
                float window = max(smoothstep(0.0, 0.35, shows), d.floorLight);
                seen = symbol.r * window * inside;
            }
            color = mix(color, seen + color * d.winOwn, open);
            cover = max(cover, u.glyphOpacity * symbol.r * open);
        }
    }

    // The share last, after `getBrightness` has done its thresholds and curves.
    // Splitting a column's light between two passes only works if the split is
    // of the *light* — halving something on its way into a threshold would
    // change what the threshold does, and the two halves would not add back up.
    return float4(color, cover) * in.share;
}

// MARK: - The dive's one-glyph mask
//
// deep-matrix's diveMaskAt with diveMaskGlyph, its default: drawn first each
// frame of the dive, inside the chosen glyph's cell only, with the main rain's
// uniforms. R: the main rain's chosen glyph covers this point wholly (its
// strokes, opened), so the sheets behind need not be drawn there. G: this point
// is on its strokes at all, so the world behind the glyph shows there and
// nowhere else. Worked out exactly as `rainLight` works it out, so a layer
// skips only where it would have been multiplied by nothing.

static inline bool diveMasked(float4 position, constant DiveDrawUniforms &d,
                              texture2d<float> mask) {
    if (d.mask < 0.5) return false;
    // (The world, drawn small, reads the mask at its own scale.)
    float2 at = d.mask > 1.5 ? position.xy / max(d.worldScale, 0.01) : position.xy;
    float2 m = mask.read(uint2(min(at, float2(mask.get_width() - 1, mask.get_height() - 1)))).rg;
    return d.mask < 1.5 ? m.r > 0.5 : m.g < 0.5;
}

fragment float4 rainFragment(RainVaryings in [[stage_in]],
                             constant RainUniforms &u [[buffer(0)]],
                             texture2d<float> raindropState [[texture(0)]],
                             texture2d<float> symbolState [[texture(1)]],
                             texture2d<float> effectState [[texture(2)]],
                             texture2d<float> glyphMSDF [[texture(3)]],
                             texture2d<float> glintMSDF [[texture(4)]],
                             texture2d<float> baseTexture [[texture(5)]],
                             texture2d<float> glintTexture [[texture(6)]],
                             texture2d<float> messageMSDF [[texture(7)]],
                             texture2d<float> clockMSDF [[texture(8)]],
                             texture2d<float> glyphIndices [[texture(9)]],
                             texture2d<float> diveWorld [[texture(10)]],
                             texture2d<float> diveWorldTint [[texture(11)]],
                             texture2d<float> diveMask [[texture(12)]],
                             constant DiveDrawUniforms &d [[buffer(2)]]) {
    if (diveMasked(in.position, d, diveMask)) return float4(0.0);
    float4 effect;
    float worldLight;
    float3 worldTint;
    return (1.0 - d.fadeOut) * rainLight(in, u, raindropState, symbolState, effectState, glyphMSDF, glintMSDF,
                     baseTexture, glintTexture, messageMSDF, clockMSDF, d, glyphIndices,
                     diveWorld, diveWorldTint, effect, worldLight, worldTint);
}

// MARK: - The tint
//
// Port of deep-matrix's colour system (js/regl/tint.js). A second picture is
// drawn beside the rain's light, in the same draw, saying which colour each
// glyph's light is: every pixel holds hue × amount × light, the light being R +
// G, the glyphs' own and the heads'. Because it is drawn, blended, blurred and
// scaled exactly as the light is, it goes wherever the light goes — a blurred
// sheet, the bloom — and the palette pass turns each pixel's share of the light
// to its hue (`applyTint`). So a glyph keeps its own colour, and its glow's.
//
// Who asks for a colour: each layer (its own hue and amount), and each cell —
// the effect state's B names an entry of a table of sixteen colours (0: none,
// the layer's own) and its A says how much. Nothing in this build writes B or A
// yet; the dive's chosen glyph and Agent Hunter's beacons will.
//
// Only drawn while something asks for a colour. With every colour at 0 the
// renderer uses the plain pipelines above and allocates none of this, so the
// picture and its cost are exactly what they were.

#define TINT_TABLE 16

/// Must match `TintUniformsSwift`.
struct TintUniforms {
    float4 layerTint;               // the layer's hue (brightest channel 1), and how much
    float4 table[TINT_TABLE];       // hues the cells name; entry 0 is never read
};

/// The colour a cell's light is to be, times how much of it.
static inline float3 cellTint(float4 effect, constant TintUniforms &t) {
    int index = int(fmod(floor(abs(effect.b) + 0.5), float(TINT_TABLE)));
    if (index == 0) { return t.layerTint.rgb * t.layerTint.a; }
    return t.table[index].rgb * effect.a;
}

struct RainTintOut {
    float4 light [[color(0)]];
    float4 tint [[color(1)]];
};

fragment RainTintOut rainTintFragment(RainVaryings in [[stage_in]],
                                      constant RainUniforms &u [[buffer(0)]],
                                      constant TintUniforms &t [[buffer(1)]],
                                      texture2d<float> raindropState [[texture(0)]],
                                      texture2d<float> symbolState [[texture(1)]],
                                      texture2d<float> effectState [[texture(2)]],
                                      texture2d<float> glyphMSDF [[texture(3)]],
                                      texture2d<float> glintMSDF [[texture(4)]],
                                      texture2d<float> baseTexture [[texture(5)]],
                                      texture2d<float> glintTexture [[texture(6)]],
                                      texture2d<float> messageMSDF [[texture(7)]],
                                      texture2d<float> clockMSDF [[texture(8)]],
                                      texture2d<float> glyphIndices [[texture(9)]],
                                      texture2d<float> diveWorld [[texture(10)]],
                                      texture2d<float> diveWorldTint [[texture(11)]],
                                      texture2d<float> diveMask [[texture(12)]],
                                      constant DiveDrawUniforms &d [[buffer(2)]]) {
    RainTintOut out;
    if (diveMasked(in.position, d, diveMask)) {
        out.light = float4(0.0);
        out.tint = float4(0.0);
        return out;
    }
    float4 effect;
    float worldLight;
    float3 worldTint;
    out.light = (1.0 - d.fadeOut) * rainLight(in, u, raindropState, symbolState, effectState, glyphMSDF,
                          glintMSDF, baseTexture, glintTexture, messageMSDF, clockMSDF,
                          d, glyphIndices, diveWorld, diveWorldTint,
                          effect, worldLight, worldTint);
    // The light's own cover, so the tint is covered exactly as the light is.
    // The world seen through a chosen glyph keeps its own colour.
    out.tint = float4(cellTint(effect, t) * max(0.0, out.light.r + out.light.g - worldLight)
                      + worldTint, out.light.a);
    return out;
}

// MARK: - Palette pass
// Port of shaders/glsl/palettePass.frag.glsl. Bloom arrives in M5; until then
// the bloom texture is a 1x1 black placeholder so the maths stays identical.

struct PaletteUniforms {
    float3 backgroundColor;
    float3 cursorColor;
    float3 glintColor;
    float cursorIntensity;
    float glintIntensity;
    float ditherMagnitude;
    float time;
};

struct ScreenVaryings {
    float4 position [[position]];
    float2 uv;
};

vertex ScreenVaryings screenVertex(uint vertexID [[vertex_id]]) {
    float2 p = float2((vertexID << 1) & 2, vertexID & 2);
    ScreenVaryings out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    // v = 0 at the top, matching every render target we sample.
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

fragment float4 diveMaskFragment(ScreenVaryings in [[stage_in]],
                                 constant RainUniforms &u [[buffer(0)]],
                                 texture2d<float> symbolState [[texture(1)]],
                                 texture2d<float> glyphMSDF [[texture(3)]],
                                 texture2d<float> glintMSDF [[texture(4)]],
                                 texture2d<float> messageMSDF [[texture(7)]],
                                 texture2d<float> clockMSDF [[texture(8)]],
                                 constant DiveDrawUniforms &d [[buffer(2)]]) {
    float2 uv = getUV(in.uv, u);
    bool polar = u.isPolar != 0;
    float2 flat = polar ? float2(in.uv.x, in.uv.y / u.glyphHeightToWidth) : uv;
    uv = diveWarp(d.centre + (flat - d.home - d.aim) * d.scale, u);
    float2 cell = floor(uv * float2(u.numColumns, u.numRows));
    if (any(cell != d.pick) || !diveInGrid(uv)) return float4(0.0);
    float4 symbolData = symbolState.sample(stateSampler, uv);
    float stroke = getSymbol(uv, symbolData.r, u, glyphMSDF, glintMSDF,
                             messageMSDF, clockMSDF, symbolData.b).r;
    float opened = d.made > 0.5 ? 1.0 : d.open;
    float cover = stroke * opened;
    if (d.flash > 0.0) cover = max(cover, min(1.0, stroke * d.flash));
    return float4(cover >= 1.0 ? 1.0 : 0.0, stroke > 0.0 ? 1.0 : 0.0, 0.0, 0.0);
}

static inline float randTime(float2 uv, float t) {
    const float a = 12.9898, b = 78.233, c = 43758.5453;
    float dt = dot(uv, float2(a, b));
    float sn = fmod(dt, PI);
    return fract(sin(sn) * c + t);
}

fragment float4 paletteFragment(ScreenVaryings in [[stage_in]],
                                constant PaletteUniforms &u [[buffer(0)]],
                                texture2d<float> tex [[texture(0)]],
                                texture2d<float> bloomTex [[texture(1)]],
                                texture2d<float> paletteTex [[texture(2)]]) {
    float4 primary = tex.sample(linearSampler, in.uv);
    float4 bloom = bloomTex.sample(linearSampler, in.uv);
    float4 brightness = primary + bloom;

    brightness -= randTime(in.position.xy, u.time) * u.ditherMagnitude / 3.0;

    float3 color = paletteTex.sample(linearSampler, float2(brightness.r, 0.5)).rgb
        + min(u.cursorColor * u.cursorIntensity * brightness.g, float3(1.0))
        + min(u.glintColor * u.glintIntensity * brightness.b, float3(1.0))
        + u.backgroundColor;

    return float4(color, 1.0);
}

static inline float most3(float3 c) { return max(c.r, max(c.g, c.b)); }
static inline float least3(float3 c) { return min(c.r, min(c.g, c.b)); }

/// Turns each pixel's share of light that has a colour of its own to that
/// colour: the picture's and the glow's. Port of the TINT block in
/// deep-matrix's palettePass.frag.glsl.
///
/// The tint holds hue × amount × light, so the tint's brightest channel over the
/// light is the share of the light here in a colour. That share of the rain's
/// colour is turned to the hue, keeping how bright and how white it is; and of
/// the heads' colour, to the hue at the cursor's brightness, going white at a
/// head's heart as far as `cursorWhite` says (0 all colour, 1 a white glyph in a
/// coloured glow).
static inline void applyTint(thread float3 &base, thread float3 &cursor,
                             float4 primary, float4 bloom, float4 brightness,
                             float3 tintHere, float3 tintGlow,
                             texture2d<float> paletteTex,
                             constant PaletteUniforms &u, float cursorWhite) {
    float lightHere = primary.r + primary.g;
    float lightGlow = bloom.r + bloom.g;
    float shareHere = lightHere > 1e-4 ? clamp(most3(tintHere) / lightHere, 0.0, 1.0) : 0.0;
    float shareGlow = lightGlow > 1e-4 ? clamp(most3(tintGlow) / lightGlow, 0.0, 1.0) : 0.0;
    float3 sum = tintHere + tintGlow;
    float strongest = most3(sum);
    if (strongest <= 1e-5 || shareHere + shareGlow <= 0.0) { return; }

    float3 hue = sum / strongest;
    float w = (primary.r * shareHere + bloom.r * shareGlow) / max(primary.r + bloom.r, 1e-4);
    float wc = (primary.g * shareHere + bloom.g * shareGlow) / max(primary.g + bloom.g, 1e-4);
    // How white it goes, the palette's least channel, by the glyph's own light
    // alone and not the glow over it: so a colour that glows more glows more in
    // its colour, and its glyphs go only as white as their own brightness takes
    // them.
    float3 own = paletteTex.sample(linearSampler, float2(primary.r, 0.5)).rgb;
    base = mix(base, hue * most3(base) + (1.0 - hue) * min(least3(base), least3(own)),
               saturate(w));
    float core = smoothstep(0.25, 0.75, primary.g / max(primary.g + bloom.g, 1e-4));
    float3 head = mix(hue * most3(u.cursorColor), float3(1.0), saturate(cursorWhite * core));
    cursor = mix(cursor, min(head * u.cursorIntensity * brightness.g, float3(1.0)),
                 saturate(wc));
}

/// `paletteFragment`, with the tint. A separate entry point rather than a
/// branch, so a look without colours runs the plain one untouched.
fragment float4 paletteTintFragment(ScreenVaryings in [[stage_in]],
                                    constant PaletteUniforms &u [[buffer(0)]],
                                    constant float &cursorWhite [[buffer(2)]],
                                    texture2d<float> tex [[texture(0)]],
                                    texture2d<float> bloomTex [[texture(1)]],
                                    texture2d<float> paletteTex [[texture(2)]],
                                    texture2d<float> tintTex [[texture(3)]],
                                    texture2d<float> bloomTintTex [[texture(4)]]) {
    float4 primary = tex.sample(linearSampler, in.uv);
    float4 bloom = bloomTex.sample(linearSampler, in.uv);
    float4 brightness = primary + bloom;

    brightness -= randTime(in.position.xy, u.time) * u.ditherMagnitude / 3.0;

    float3 base = paletteTex.sample(linearSampler, float2(brightness.r, 0.5)).rgb;
    float3 cursor = min(u.cursorColor * u.cursorIntensity * brightness.g, float3(1.0));
    applyTint(base, cursor, primary, bloom, brightness,
              tintTex.sample(linearSampler, in.uv).rgb,
              bloomTintTex.sample(linearSampler, in.uv).rgb,
              paletteTex, u, cursorWhite);

    float3 color = base + cursor
        + min(u.glintColor * u.glintIntensity * brightness.b, float3(1.0))
        + u.backgroundColor;
    return float4(color, 1.0);
}

// MARK: - Atlas debug view
//
// Renders a glyph atlas straight to the screen with the MSDF decoded, so the
// bundled texture's orientation and cell layout can be checked against the
// source PNG. Used to validate the M2 asset pipeline; not part of the effect.

fragment float4 atlasFragment(ScreenVaryings in [[stage_in]],
                              texture2d<float> atlas [[texture(0)]]) {
    float3 sample = atlas.sample(linearSampler, in.uv).rgb;
    float signedDistance = median3(sample);
    float v = clamp((signedDistance - 0.5) * 10.0 + 0.5, 0.0, 1.0);
    return float4(v * 0.2, v, v * 0.3, 1.0);
}

// MARK: - Bloom
//
// Port of bloomPass.{highPass,blur,combine}.frag.glsl.
//
// A pyramid of five progressively halved textures. Each level is high-passed
// (so only bright things bloom), then blurred horizontally and vertically.
// Summing the levels approximates a wide gaussian far more cheaply than one
// large kernel would.

struct HighPassUniforms {
    float threshold;
};

/// What the high pass keeps of one channel. Shared with the tint's high pass,
/// which has to keep of the tint exactly what this keeps of the light.
///
/// Eased in below the threshold rather than cut there (deep-matrix's bloom):
/// with a hard cut, a whole screen of glow crossing the threshold switched the
/// bloom off everywhere in one frame.
static inline float highPassed(float x, float threshold) {
    if (threshold <= 0.0) { return x; }
    return x * smoothstep(0.0, threshold, x);
}

fragment float4 bloomHighPassFragment(ScreenVaryings in [[stage_in]],
                                      constant HighPassUniforms &u [[buffer(0)]],
                                      texture2d<float> tex [[texture(0)]]) {
    float4 color = tex.sample(linearSampler, in.uv);
    color.r = highPassed(color.r, u.threshold);
    color.g = highPassed(color.g, u.threshold);
    color.b = highPassed(color.b, u.threshold);
    return color;
}

/// The tint kept as the light's high pass keeps the light, so the glow's tint
/// says which colour the glow's light is, as the picture's says of its light.
/// Port of deep-matrix's bloomPass.tintHighPass.frag.glsl.
fragment float4 bloomTintHighPassFragment(ScreenVaryings in [[stage_in]],
                                          constant HighPassUniforms &u [[buffer(0)]],
                                          texture2d<float> tintTex [[texture(0)]],
                                          texture2d<float> lightTex [[texture(1)]]) {
    float4 tint = tintTex.sample(linearSampler, in.uv);
    float4 light = lightTex.sample(linearSampler, in.uv);
    float before = light.r + light.g;
    float after = highPassed(light.r, u.threshold) + highPassed(light.g, u.threshold);
    float kept = abs(before) > 1e-5 ? clamp(after / before, 0.0, 1.0) : 0.0;
    return float4(tint.rgb * kept, 0.0);
}

struct BlurUniforms {
    float2 direction;
    float width;
    float height;
};

fragment float4 bloomBlurFragment(ScreenVaryings in [[stage_in]],
                                  constant BlurUniforms &u [[buffer(0)]],
                                  texture2d<float> tex [[texture(0)]]) {
    // NOTE: the original passes viewportWidth as `height` and viewportHeight
    // as `width` (bloomPass.js). Whether or not that was intended, it makes
    // the step size an even one pixel on both axes, and changing it would
    // change how the bloom looks — so the swap is reproduced on the Swift
    // side and the maths below is left exactly as written.
    float2 size = u.width > u.height ? float2(u.width / u.height, 1.0)
                                     : float2(1.0, u.height / u.width);
    float2 step = u.direction / max(u.width, u.height) * size;

    return tex.sample(linearSampler, in.uv) * 0.442
         + (tex.sample(linearSampler, in.uv + step)
          + tex.sample(linearSampler, in.uv - step)) * 0.279;
}

struct CombineUniforms {
    float bloomStrength;
};

fragment float4 bloomCombineFragment(ScreenVaryings in [[stage_in]],
                                     constant CombineUniforms &u [[buffer(0)]],
                                     texture2d<float> pyr0 [[texture(0)]],
                                     texture2d<float> pyr1 [[texture(1)]],
                                     texture2d<float> pyr2 [[texture(2)]],
                                     texture2d<float> pyr3 [[texture(3)]],
                                     texture2d<float> pyr4 [[texture(4)]]) {
    float4 total = float4(0.0);
    total += pyr0.sample(linearSampler, in.uv) * 0.96549;
    total += pyr1.sample(linearSampler, in.uv) * 0.92832;
    total += pyr2.sample(linearSampler, in.uv) * 0.88790;
    total += pyr3.sample(linearSampler, in.uv) * 0.84343;
    total += pyr4.sample(linearSampler, in.uv) * 0.79370;
    return total * u.bloomStrength;
}

// MARK: - Alternative end effects
//
// The original swaps the final colouring pass depending on config.effect:
//   palette / plain          -> palettePass   (above)
//   stripes / pride / trans  -> stripePass
//   image                    -> imagePass
//   mirror                   -> mirrorPass
//   none                     -> no pass at all; the raw rain output is shown

/// Port of stripePass.frag.glsl. Same uniforms as the palette pass; the only
/// difference is that brightness multiplies a horizontal stripe gradient
/// instead of indexing a brightness ramp.
fragment float4 stripeFragment(ScreenVaryings in [[stage_in]],
                               constant PaletteUniforms &u [[buffer(0)]],
                               texture2d<float> tex [[texture(0)]],
                               texture2d<float> bloomTex [[texture(1)]],
                               texture2d<float> stripeTex [[texture(2)]]) {
    float3 color = stripeTex.sample(linearSampler, float2(in.uv.x, 0.5)).rgb;

    float4 brightness = tex.sample(linearSampler, in.uv)
                      + bloomTex.sample(linearSampler, in.uv);
    brightness -= randTime(in.position.xy, u.time) * u.ditherMagnitude / 3.0;

    float3 result = color * brightness.r
        + min(u.cursorColor * u.cursorIntensity * brightness.g, float3(1.0))
        + min(u.glintColor * u.glintIntensity * brightness.b, float3(1.0))
        + u.backgroundColor;

    return float4(result, 1.0);
}

/// Port of imagePass.frag.glsl. The original loads the image from a URL; this
/// build is offline, so it comes from a local file instead.
fragment float4 imageFragment(ScreenVaryings in [[stage_in]],
                              constant float2 &pictureScale [[buffer(0)]],
                              texture2d<float> tex [[texture(0)]],
                              texture2d<float> bloomTex [[texture(1)]],
                              texture2d<float> backgroundTex [[texture(2)]]) {
    // The original samples the picture with the screen's own uv, which
    // stretches it to the shape of the display. Cropping to fill instead is a
    // deliberate difference: the `mirror` pass in the original already does
    // this, and a distorted photograph is never what was wanted.
    float3 bgColor = backgroundTex.sample(linearSampler,
                                          coverUV(in.uv, pictureScale)).rgb;
    float4 brightness = tex.sample(linearSampler, in.uv)
                      + bloomTex.sample(linearSampler, in.uv);
    // Blown out deliberately, to reveal more of the image.
    return float4(bgColor * (brightness.r + brightness.g * 2.0), 1.0);
}

struct MirrorUniforms {
    float3 clicks[5];
    float time;
    float aspectRatio;
    float sourceAspectRatio;
    float unused;
};

/// Port of mirrorPass.frag.glsl.
///
/// The original mixes the rain with a live webcam feed. A screensaver cannot
/// ask for camera permission and shouldn't try, so the webcam sampler is fed a
/// still image instead. The click-ripple maths is kept: with no clicks
/// recorded its contribution is negligible, exactly as on first load.
fragment float4 mirrorFragment(ScreenVaryings in [[stage_in]],
                               constant MirrorUniforms &u [[buffer(0)]],
                               texture2d<float> tex [[texture(0)]],
                               texture2d<float> bloomTex [[texture(1)]],
                               texture2d<float> sourceTex [[texture(2)]]) {
    float intensity = 0.0;
    for (int i = 0; i < 5; i++) {
        float3 click = u.clicks[i];
        float distanceToClick = length((click.xy - in.uv) * float2(u.aspectRatio, 1.0));
        float elapsedTime = clamp(u.time - click.z, -100.0, 100.0);
        float t = distanceToClick - elapsedTime * 0.5;
        intensity += sin(t * 40.0) / t;
    }
    intensity *= 0.2;

    float2 uv = in.uv + intensity * 0.001;

    float aspectAdjust = u.sourceAspectRatio / u.aspectRatio;
    float2 transform = float2(1.0, aspectAdjust);
    if (aspectAdjust > 1.0) {
        transform = float2(1.0 / aspectAdjust, 1.0);
    }
    float2 sourceUV = ((uv - 0.5) * transform) + 0.5;

    float3 source = sourceTex.sample(linearSampler, 1.0 - sourceUV).rgb;
    source *= mix(float3(0.1, 0.3, 0.0), float3(0.9, 1.0, 0.7),
                  1.0 - length(in.uv - 0.5) * 1.5);

    float3 code = mix(source, float3(0.7, 1.0, 0.4),
                      tex.sample(linearSampler, uv).r * (1.0 + intensity * 0.3)
                    + bloomTex.sample(linearSampler, uv).r * 0.5);

    return float4(code, 1.0);
}

/// Straight copy, used by effect=none to show the rain pass's debug view.
fragment float4 blitFragment(ScreenVaryings in [[stage_in]],
                             texture2d<float> tex [[texture(0)]]) {
    return float4(tex.sample(linearSampler, in.uv).rgb, 1.0);
}

// MARK: - The click wave
//
// Rezmason's mirror effect answers a click with something quite unlike our
// expanding ring: `sin(t * 40) / t`, where t is the distance from the click
// minus how far the wavefront has travelled. That is a sinc, so it is not one
// ring but a *train* of them, loudest at the front and falling away as 1/t on
// both sides — and it is used twice over, to nudge where the picture is
// sampled and to lift its brightness. The two together are what make it read
// as water rather than as a lit hoop.
//
// Lifted out of the mirror pass and applied to the finished frame instead, so
// it works under every effect rather than only the one with a camera in it.
// One deviation follows from that: the original ripples the code alone, over a
// still webcam image, while this ripples everything the colouring pass drew,
// background picture included. Water over the glass rather than water in the
// code — which is the better answer once there is no camera to be the "real"
// layer behind it.

struct WaveUniforms {
    float3 clicks[5];   // x, y in screen uv with v down, and the moment
    float time;
    float aspectRatio;
    float strength;
    float speed;
    float travels;      // 0 the film's own, 1 the travelling packet
    float lifetime;     // seconds until a travelling wave is entirely gone
    float width;        // how broad the travelling packet is (waveWidth)
    float _pad1;
};

fragment float4 clickWaveFragment(ScreenVaryings in [[stage_in]],
                                  constant WaveUniforms &u [[buffer(0)]],
                                  texture2d<float> tex [[texture(0)]]) {
    float intensity = 0.0;
    for (int i = 0; i < 5; i++) {
        float3 click = u.clicks[i];
        float distanceToClick = length((click.xy - in.uv) * float2(u.aspectRatio, 1.0));
        float elapsedTime = clamp(u.time - click.z, -100.0, 100.0);
        float front = elapsedTime * 0.5 * u.speed;
        float t = distanceToClick - front;

        if (u.travels < 0.5) {
            // The film's own. `sin(t * 40) / t` is a sinc, and a sinc is not
            // zero anywhere: the instant a click lands, every pixel on screen
            // is already ringing, loudest at the front and falling away as
            // 1/t in both directions. Faithful, and it looks like the whole
            // screen was struck at once rather than one place on it.
            //
            // The original divides straight through by t, which is a divide by
            // zero exactly on the wavefront. Never seen on a screen, because
            // the wavefront is a circle of measure zero between two pixels —
            // but an inf here would be a black or white pixel, so the
            // denominator is held off zero and the sign kept.
            float safe = abs(t) < 1e-4 ? (t < 0.0 ? -1e-4 : 1e-4) : t;
            intensity += sin(t * 40.0) / safe;
            continue;
        }

        // The travelling one. Same ringing, but carried in a packet that sits
        // on the wavefront instead of filling the plane — so at the moment of
        // the click the only disturbed place is the click itself, and the
        // rings move outward from there.
        //
        // Nothing before the click, however the times are clamped.
        if (elapsedTime < 0.0) { continue; }

        // A Gaussian window about a tenth of a unit wide by default, which is
        // a shade over one period of the ringing either side of the front:
        // three or four rings travelling together rather than a screenful
        // standing still. `waveWidth` sets it, as on the web.
        float width = max(u.width, 0.005);
        float envelope = exp(-(t * t) / (width * width));

        // Weaker the further it has run, the way a real ring is: the same
        // energy is spread around a circumference that grows with the radius.
        float spread = 1.0 / (1.0 + front * 3.0);

        // And gone. The 1/t falloff of the original never quite ends, which is
        // fine for something that was only ever going to be clicked once in a
        // demo and wrong for a screensaver setting them off by itself all
        // night. This one is faded out over its lifetime and then costs
        // nothing, because the pass stops being encoded at all.
        float remaining = u.lifetime > 0.0
            ? clamp(1.0 - elapsedTime / u.lifetime, 0.0, 1.0) : 1.0;
        // Eased, so it does not stop mid-ring.
        remaining *= remaining;

        // 40 to meet the film's own amplitude at the front, where its 1/t is
        // about that: the two styles then answer a click equally hard and the
        // intensity slider means one thing rather than two.
        intensity += sin(t * 40.0) * envelope * spread * remaining * 40.0;
    }
    intensity *= 0.2 * u.strength;

    float2 uv = in.uv + intensity * 0.001;
    float3 color = tex.sample(linearSampler, uv).rgb * (1.0 + intensity * 0.3);
    return float4(max(color, 0.0), 1.0);
}

// MARK: - The frame-rate counter
//
// The one piece of text in this app that is not written into the rain's grid,
// and it cannot be. A grid cell has a fixed place on screen only while the rain
// is flat: in the corridor each *column* takes its depth from a hash of its own
// x, so a horizontal string spans columns at different depths and the counter
// is not misplaced but torn into digits scattered at three distances, each
// drifting towards the lens and wrapping. The clock's answer in 3D — write it
// down one column — is no answer for an instrument that has to stay put.
//
// So it is an overlay: its own quad, its own place, the same in every mode.
// Drawn before the tube, so scanlines, curvature and phosphor reach it and it
// reads as part of the picture rather than bolted to the front of it.

struct CounterUniforms {
    float2 origin;      // top-left of the block, in screen uv
    float2 cellSize;    // one digit, in screen uv
    float2 atlasGrid;   // cells across and down the clock's atlas
    float2 atlasSize;   // its size in pixels, for the sharpening term
    float4 digits;      // atlas cell index per character, -1 for none
    float3 color;
    float count;        // how many of `digits` are real
    float pxRange;
};

/// Four corners of the counter's own rectangle. No fullscreen triangle: the
/// counter covers a hundredth of the screen and there is no reason to shade
/// the rest of it.
vertex ScreenVaryings counterVertex(uint vertexID [[vertex_id]],
                                    constant CounterUniforms &u [[buffer(0)]]) {
    // A triangle strip: (0,0) (1,0) (0,1) (1,1).
    float2 corner = float2(float(vertexID & 1), float((vertexID >> 1) & 1));
    float2 size = float2(u.cellSize.x * u.count, u.cellSize.y);
    float2 uv = u.origin + corner * size;

    ScreenVaryings out;
    // uv has v = 0 at the top, so the clip-space y is flipped back.
    out.position = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
    // Carried through in cells rather than in uv: the fragment wants to know
    // which digit it is in and where inside it, and nothing else.
    out.uv = corner * float2(u.count, 1.0);
    return out;
}

fragment float4 counterFragment(ScreenVaryings in [[stage_in]],
                                constant CounterUniforms &u [[buffer(0)]],
                                texture2d<float> clockMSDF [[texture(0)]]) {
    float2 cellPos = in.uv;
    int digit = int(floor(cellPos.x));
    if (digit < 0 || digit >= int(u.count)) { discard_fragment(); }

    float index = u.digits[digit];
    if (index < 0.0) { discard_fragment(); }

    // Measured from the continuous coordinate, never from the fract: see
    // `sampleGlyphCoverage`, whose comment explains what taking fwidth of a
    // fract does to every cell seam.
    float2 atlasStep = fwidth(cellPos) / u.atlasGrid;
    float2 local = float2(fract(cellPos.x), cellPos.y);

    float coverage = sampleGlyphCoverage(clockMSDF, local,
                                         getSymbolUV(index, u.atlasGrid),
                                         u.atlasGrid, u.atlasSize,
                                         u.pxRange, atlasStep);
    return float4(u.color * coverage, coverage);
}

// MARK: - Blurring a whole sheet
//
// A faux-3D sheet is out of focus *as a whole*, so there is nothing per-pixel
// to work out and the blur does not belong inside the glyph at all.
//
// It used to be there, and could not work. The rain draws one glyph per grid
// cell, and a tap that leaves the cell has to return nothing, because the
// neighbouring cell of the atlas holds an unrelated character. But the screen
// cell and the atlas cell are the same cell, so light could never cross a cell
// boundary: every blurred glyph was clipped to its own square, and at any
// serious blur the squares tiled the screen. No kernel fixes that — a blur has
// to spread light past the thing it is blurring, and that arrangement forbids
// it by construction.
//
// So the sheet is drawn sharp into a target of its own and blurred afterwards,
// where there are no cells left to be trapped in — only pixels.
//
// **Separable.** A Gaussian is the one blur that can be done as a horizontal
// pass and then a vertical one and come out identical to the round kernel, so
// a disc of r² taps becomes two lines of r. Weights are computed rather than
// tabulated, because the radius changes with the slider.
//
// **Half resolution.** The sheet is rendered at half size to begin with. It is
// about to be blurred, so the detail being thrown away is detail that would
// have been destroyed a moment later, and it makes both the rain pass and the
// blur cost a quarter of what they would.

struct SheetBlurUniforms {
    float2 direction;   // (1,0) then (0,1)
    float2 texelSize;   // 1 / the source's size, in the source's own pixels
    float radius;       // in those same pixels
};

fragment float4 sheetBlurFragment(ScreenVaryings in [[stage_in]],
                                  constant SheetBlurUniforms &u [[buffer(0)]],
                                  texture2d<float> tex [[texture(0)]]) {
    if (u.radius <= 0.5) { return tex.sample(linearSampler, in.uv); }

    // One tap per pixel out to the radius, capped. Past the cap the taps
    // spread out instead of multiplying, which costs a little smoothness at
    // the very top of the slider and keeps the cost bounded.
    int reach = clamp(int(ceil(u.radius)), 1, 16);
    float step = u.radius / float(reach);

    // Three standard deviations to the radius: past that a Gaussian is worth
    // less than a thousandth of its peak, so the cut is invisible.
    float sigma = max(u.radius / 3.0, 0.5);
    float2 offset = u.direction * u.texelSize * step;

    float4 total = tex.sample(linearSampler, in.uv);
    float weightTotal = 1.0;
    for (int i = 1; i <= reach; i++) {
        float d = float(i) * step;
        float w = exp(-0.5 * d * d / (sigma * sigma));
        total += (tex.sample(linearSampler, in.uv + offset * float(i))
                + tex.sample(linearSampler, in.uv - offset * float(i))) * w;
        weightTotal += 2.0 * w;
    }
    // Normalised, so the sheet keeps the light it had: a glyph spread over
    // more pixels is dimmer in each of them by exactly as much as it is wider.
    return total / weightTotal;
}

/// Adds a finished sheet to the rain. Alpha stays out of it — the rain's
/// fourth channel carries how far out of focus each pixel is, and a sheet that
/// has already been blurred has nothing left to say about that.
fragment float4 sheetCompositeFragment(ScreenVaryings in [[stage_in]],
                                       texture2d<float> tex [[texture(0)]]) {
    return float4(tex.sample(linearSampler, in.uv).rgb, 0.0);
}

/// Lays a finished sheet over the rain, its glyphs covering what is behind
/// them by their own (blurred) cover, as a sharp sheet's do.
fragment float4 sheetCompositeCoverFragment(ScreenVaryings in [[stage_in]],
                                            texture2d<float> tex [[texture(0)]]) {
    return tex.sample(linearSampler, in.uv);
}

// MARK: - Background picture
//
// Not in the original. The `image` effect there multiplies a picture *by* the
// rain, so the picture only exists where rain is. This does the opposite: the
// picture sits underneath, dimmed and blurred to taste, with the rain drawn
// over it. Wallpaper with rain falling across it.

// MARK: - Preparing the picture
//
// All of this runs **once**, when the picture is loaded, not per frame. The
// picture never moves, so blurring it every frame was only ever paying the
// same bill sixty times a second.
//
// ## Light, not ink
//
// sRGB values are not proportional to light: they are roughly the square root
// of it, because human vision has more to say about dark tones than bright
// ones. Averaging them as though they were light darkens the result — the
// average of two square roots is less than the square root of the average —
// which is why blurred edges muddy and colours drift towards grey.
//
// So every average here happens in **linear light**. The picture is loaded in
// an sRGB pixel format, which makes the hardware convert on every read,
// including the reads inside bilinear filtering. The result is kept in half
// float, which has the range to hold linear values without banding in the
// darks. Only at the very end, in the colour pass, is it encoded back.

struct PictureBlurUniforms {
    float2 step;    // one texel along the axis being blurred, in uv
    float sigma;    // in texels
    int radius;     // taps each side; 0 is a straight copy
};

/// Halves the picture, one bilinear tap per output texel.
///
/// A bilinear sample placed exactly between four texels returns their average,
/// so this is a true 2×2 box filter for the price of one read. Repeated, it
/// builds a clean pyramid — and stepping down before a wide blur is most of
/// what stops the result looking chopped up, because it removes the detail
/// that a sparse set of taps would otherwise alias.
fragment float4 pictureHalveFragment(ScreenVaryings in [[stage_in]],
                                     texture2d<float> source [[texture(0)]]) {
    return float4(source.sample(linearSampler, in.uv).rgb, 1.0);
}

/// One axis of a separable Gaussian blur.
///
/// Separable because a 2-D Gaussian is the product of two 1-D ones: two passes
/// of 2r+1 taps instead of one pass of (2r+1)², which is what makes a wide,
/// genuinely smooth blur affordable at all.
fragment float4 pictureBlurFragment(ScreenVaryings in [[stage_in]],
                                    constant PictureBlurUniforms &u [[buffer(0)]],
                                    texture2d<float> source [[texture(0)]]) {
    if (u.radius <= 0 || u.sigma <= 0.0) {
        return float4(source.sample(linearSampler, in.uv).rgb, 1.0);
    }

    float3 total = source.sample(linearSampler, in.uv).rgb;
    float weightTotal = 1.0;
    float twoSigmaSquared = 2.0 * u.sigma * u.sigma;

    for (int i = 1; i <= u.radius; i++) {
        float weight = exp(-float(i * i) / twoSigmaSquared);
        float2 offset = u.step * float(i);
        total += source.sample(linearSampler, in.uv + offset).rgb * weight;
        total += source.sample(linearSampler, in.uv - offset).rgb * weight;
        weightTotal += 2.0 * weight;
    }
    return float4(total / weightTotal, 1.0);
}

/// Linear light → sRGB, the exact inverse of what the hardware did on read.
///
/// The rain and its palette are in the original's own display space, and the
/// drawable is not an sRGB format, so the picture has to be encoded before the
/// two are put together.
static inline float3 encodeSRGB(float3 linearColor) {
    float3 c = clamp(linearColor, 0.0, 1.0);
    float3 low = c * 12.92;
    float3 high = 1.055 * pow(c, 1.0 / 2.4) - 0.055;
    return select(high, low, c <= 0.0031308);
}

struct BackgroundUniforms {
    float2 texelSize;   // one pixel of the background, in uv
    float dim;
    float blur;
    float2 pictureScale;
};

fragment float4 backgroundPaletteFragment(ScreenVaryings in [[stage_in]],
                                          constant PaletteUniforms &u [[buffer(0)]],
                                          constant BackgroundUniforms &b [[buffer(1)]],
                                          texture2d<float> tex [[texture(0)]],
                                          texture2d<float> bloomTex [[texture(1)]],
                                          texture2d<float> paletteTex [[texture(2)]],
                                          texture2d<float> backgroundTex [[texture(3)]]) {
    // Already blurred, and in linear light — see "Preparing the picture".
    float3 picture = encodeSRGB(
        backgroundTex.sample(linearSampler, coverUV(in.uv, b.pictureScale)).rgb);

    // Dimming stays a plain multiply on the encoded value, so the slider keeps
    // behaving the way it looks: halfway along really is halfway to black by
    // eye. Doing it in linear would be defensible as physics and would quietly
    // brighten every picture anyone had already tuned.
    picture *= (1.0 - b.dim);

    float4 brightness = tex.sample(linearSampler, in.uv)
                      + bloomTex.sample(linearSampler, in.uv);
    brightness -= randTime(in.position.xy, u.time) * u.ditherMagnitude / 3.0;

    float3 rain = paletteTex.sample(linearSampler, float2(brightness.r, 0.5)).rgb
        + min(u.cursorColor * u.cursorIntensity * brightness.g, float3(1.0))
        + min(u.glintColor * u.glintIntensity * brightness.b, float3(1.0));

    // Added, not blended: the rain is light falling on the picture, and the
    // palette's own dark end is already near-black, so it does not wash the
    // picture out where there is no rain.
    return float4(picture + rain + u.backgroundColor, 1.0);
}

/// `backgroundPaletteFragment`, with the tint (see `applyTint`).
fragment float4 backgroundPaletteTintFragment(ScreenVaryings in [[stage_in]],
                                              constant PaletteUniforms &u [[buffer(0)]],
                                              constant BackgroundUniforms &b [[buffer(1)]],
                                              constant float &cursorWhite [[buffer(2)]],
                                              texture2d<float> tex [[texture(0)]],
                                              texture2d<float> bloomTex [[texture(1)]],
                                              texture2d<float> paletteTex [[texture(2)]],
                                              texture2d<float> backgroundTex [[texture(3)]],
                                              texture2d<float> tintTex [[texture(4)]],
                                              texture2d<float> bloomTintTex [[texture(5)]]) {
    float3 picture = encodeSRGB(
        backgroundTex.sample(linearSampler, coverUV(in.uv, b.pictureScale)).rgb);
    picture *= (1.0 - b.dim);

    float4 primary = tex.sample(linearSampler, in.uv);
    float4 bloom = bloomTex.sample(linearSampler, in.uv);
    float4 brightness = primary + bloom;
    brightness -= randTime(in.position.xy, u.time) * u.ditherMagnitude / 3.0;

    float3 base = paletteTex.sample(linearSampler, float2(brightness.r, 0.5)).rgb;
    float3 cursor = min(u.cursorColor * u.cursorIntensity * brightness.g, float3(1.0));
    applyTint(base, cursor, primary, bloom, brightness,
              tintTex.sample(linearSampler, in.uv).rgb,
              bloomTintTex.sample(linearSampler, in.uv).rgb,
              paletteTex, u, cursorWhite);

    float3 rain = base + cursor
        + min(u.glintColor * u.glintIntensity * brightness.b, float3(1.0));
    return float4(picture + rain + u.backgroundColor, 1.0);
}

// MARK: - The screen itself
//
// Everything above draws what is *on* the screen. This draws the screen: a
// cathode ray tube, with a curved face, a raster of scanlines, a phosphor mask,
// and phosphor that keeps glowing after the beam has gone.
//
// ## What this is not
//
// Almost every published CRT shader exists to upscale a 240-line game onto a
// modern panel, and most of their machinery — integer scaling, sharp-versus-
// soft pixel filters, one scanline per source line — is about lining the output
// up with a source resolution. The rain has no source resolution: it is drawn
// at whatever the display is, continuously. So the scanline spacing here is a
// setting in physical pixels rather than something derived, and there is
// nothing to align to. Borrowing that machinery would have produced a panel of
// controls that meant nothing.
//
// ## What does carry over
//
// **Physical pixels.** The mask and the raster tile against real pixels
// (`outputSize`), never points. On a Retina display a stripe drawn one point
// wide covers two pixels, and the pattern beats against the panel's own grid
// into moire. This is the likeliest way for the whole effect to look bad.
//
// **Linear light.** All of it happens in linear light, decoded on the way in
// and encoded on the way out. Multiplying by a mask in sRGB space is what makes
// CRT filters look muddy rather than dim.
//
// **Compensation.** A mask throws away most of the light — two channels in
// three are darkened at every pixel — so the image sinks unless the loss is
// given back. Here the gain is the reciprocal of the mask's own mean, which
// makes it exact rather than a taste adjustment, and leaves the brightness
// setting free to be a taste adjustment.

/// The inverse of `encodeSRGB`, which the rain needs because it is handed its
/// own finished, display-encoded image to work on rather than light.
static inline float3 decodeSRGB(float3 encoded) {
    float3 c = clamp(encoded, 0.0, 1.0);
    float3 low = c / 12.92;
    float3 high = pow((c + 0.055) / 1.055, 2.4);
    return select(high, low, c <= 0.04045);
}

struct CRTUniforms {
    float2 outputSize;      // physical pixels, not points

    // The overall strength setting is not here: it is applied on the Swift side
    // as it fills this struct, so every value below is already the final one
    // and the shader has one less thing to remember to multiply by.
    float2 warp;            // barrel amount per axis
    float fill;             // 1: zoom until the warped image covers the screen
    float corner;
    float vignette;
    float bezel;

    float scanSpacing;      // physical pixels
    float scanStrength;
    float beamBloom;

    int maskKind;           // 0 none · 1 aperture grille · 2 slot · 3 dot
    float maskPitch;        // physical pixels for one whole triad
    float maskStrength;
    float brightness;

    float3 glowTint;        // multiplies the afterglow
    float decay;            // what fraction of the glow survives this frame
    float flickerGain;      // computed per frame on the CPU; 1 is no flicker
    float roll;
    float rollPosition;     // 0…1 down the screen

    float time;
    float noise;
    float noiseSize;        // screen pixels per grain, measured down the screen
    float jitter;
    float rgbShift;
    float ambient;
    uint frameIndex;        // whole frames; see the static, below
    float jitterHeight;     // pixels: how tall a band that starts late together is
    int vertical;           // 1: the tube on its side, lines running down the screen
    float lens;             // ribbed glass, 0…1
    // The raster growing with a dive (deep-matrix's crtRasterDive): painted on
    // the main rain, it grows about the point dived into, handing back to its
    // own size as the rain inside the glyph takes over.
    float rasterZoom;
    float rasterShare;      // how much is painted; 0 none
    float paintedStrength;  // the painted lines' strength, darkening as they grow
    float rasterPad;
    float2 rasterShift;     // the point at the centre now, from where it was (vUV)
};

/// A scanline's beam at a line: thin when dim, blooming across the gap when
/// bright.
static inline float crtBeam(float line, float spacing, float width, float strength) {
    float offCentre = abs(fract(line / max(spacing, 1.0)) - 0.5) * 2.0;
    float beam = exp2(-4.0 * (offCentre / width) * (offCentre / width));
    return mix(1.0 - strength, 1.0, beam);
}

/// The screen's x and y in the tube's own frame, and back: swapped when it is
/// on its side. Everything along or across the lines turns with them — the
/// mask, jitter, roll, static and lensing — while the curve, corners and
/// vignette look as before, because they are symmetric in the swap.
static inline float2 tubeFrame(float2 v, int vertical) {
    return vertical != 0 ? v.yx : v;
}

/// Phosphor persistence.
///
/// Real phosphor keeps emitting after the beam has moved on, and shaders model
/// it as feedback: keep the brighter of the decayed previous frame and the new
/// one. It suits this screensaver unusually well, because the rain's trails are
/// already decay — the glow reads as the same physics one level further down.
///
/// This runs in the tube's own flat space, *before* any geometry, because that
/// is where it happens: the phosphor is on the face, and the curve is only how
/// the face is shaped. Kept in linear light and in a float target, so a long
/// decay does not stair-step its way down.
fragment float4 crtGlowFragment(ScreenVaryings in [[stage_in]],
                                constant CRTUniforms &u [[buffer(0)]],
                                texture2d<float> tex [[texture(0)]],
                                texture2d<float> previous [[texture(1)]]) {
    float3 current = decodeSRGB(tex.sample(linearSampler, in.uv).rgb);
    float3 was = previous.sample(linearSampler, in.uv).rgb;
    return float4(max(was * u.decay, current), 1.0);
}

/// Lottes' barrel: each axis bulges in proportion to the square of the other.
static inline float2 crtWarp(float2 uv, float2 amount) {
    float2 p = uv * 2.0 - 1.0;
    p *= float2(1.0 + (p.y * p.y) * amount.x, 1.0 + (p.x * p.x) * amount.y);
    return p * 0.5 + 0.5;
}

/// Which channel this pixel's phosphor belongs to, and how much of the others
/// it lets through.
///
/// Tiled on `pixel`, which is in real pixels. Aperture grille is Sony's
/// vertical stripe and the only one of the three that survives a 1080p display;
/// slot staggers those stripes the way a television does; dot is the triad of a
/// PC monitor. Both of the latter want 1440p at least.
static inline float3 crtMask(float2 pixel, int kind, float pitch, float strength) {
    if (kind <= 0 || strength <= 0.0) { return float3(1.0); }

    float dark = 1.0 - strength;
    float2 p = pixel / max(pitch, 1.0);

    if (kind == 2) {
        // Slot: every other row of triads is offset by half a triad, which is
        // what breaks the stripes into the brickwork of a television mask.
        float row = floor(p.y * 2.0);
        p.x += fmod(row, 2.0) * 0.5;
    } else if (kind == 3) {
        // Dot: as slot, but darkening between the rows as well, so the phosphor
        // reads as separated dots rather than continuous bars.
        float row = floor(p.y * 2.0);
        p.x += fmod(row, 2.0) * 0.5;
        float3 rgb = float3(dark);
        rgb[int(fract(p.x) * 3.0)] = 1.0;
        float band = abs(fract(p.y * 2.0) - 0.5) * 2.0;  // 0 mid-row, 1 at the join
        return rgb * mix(1.0, dark, band);
    }

    float3 rgb = float3(dark);
    int which = int(fract(p.x) * 3.0);
    rgb[which] = 1.0;
    return rgb;
}

/// The mask's mean transmission, so the light it throws away can be given back.
///
/// Two channels in three are darkened at every pixel, so the mean is
/// `(1 + 2·dark)/3` and the gain is its reciprocal. Exact, not a taste
/// adjustment — which is the point, because it leaves `brightness` free to be
/// one. The dot mask darkens between rows as well, hence the extra term.
static inline float crtMaskGain(int kind, float strength) {
    if (kind <= 0 || strength <= 0.0) { return 1.0; }
    float dark = 1.0 - strength;
    float mean = (1.0 + 2.0 * dark) / 3.0;
    if (kind == 3) { mean *= (1.0 + dark) * 0.5; }
    return 1.0 / max(mean, 0.05);
}

fragment float4 crtFragment(ScreenVaryings in [[stage_in]],
                            constant CRTUniforms &u [[buffer(0)]],
                            texture2d<float> tex [[texture(0)]],
                            texture2d<float> glowTex [[texture(1)]],
                            texture2d<float> noiseTile [[texture(2)]]) {
    // --- geometry ---
    //
    // Zooming in before the warp is what "fill the screen" means: the warp
    // pushes the edges outward past the frame, so pre-shrinking by the same
    // proportion brings them back inside it. Without it the corners fall off
    // the image and go black, which is the more convincing look and the reason
    // both are offered.
    //
    // Worked out in the tube's own frame, where its lines run along x; `readAt`
    // turns a point on the face back into a texture read. Turned on its side
    // only when asked, so the usual tube runs exactly as it always has.
    const int vertical = u.vertical;
    float2 size = tubeFrame(u.outputSize, vertical);
    float2 bulge = tubeFrame(u.warp, vertical);
    float2 pixel = tubeFrame(in.position.xy, vertical);
    float2 p = tubeFrame(in.uv, vertical);
    if (u.fill > 0.5) {
        float zoom = 1.0 / (1.0 + max(bulge.x, bulge.y));
        p = (p - 0.5) * zoom + 0.5;
    }
    float2 uv = crtWarp(p, bulge);

    // Off the face of the tube: the surround, not the picture.
    float2 edge = abs(uv - 0.5) * 2.0;
    float outside = max(edge.x, edge.y);

    // A rounded corner, measured on the tube's own face so it curves with it.
    float radius = max(u.corner, 0.0001) * 0.5;
    float2 inner = max(edge - (1.0 - radius), 0.0);
    float cornerCut = length(inner / max(radius, 0.0001));

    float2 texel = 1.0 / max(size, float2(1.0));
    float softness = max(texel.x, texel.y) * 2.0;
    float onScreen = (1.0 - smoothstep(1.0 - softness, 1.0 + softness, outside))
                   * (1.0 - smoothstep(1.0 - softness * 2.0, 1.0, cornerCut));

    // --- the signal, before the picture is read ---
    //
    // Sync jitter and colour fringing are faults in what arrives at the tube,
    // not in the tube, so they move where the picture is sampled from rather
    // than changing it after the fact. Whole scanlines shift together, because
    // that is what losing horizontal sync does — the line starts late.
    float2 sampleUV = uv;
    // Bands this many pixels tall start late together: one is every row on its
    // own, a fine fraying. Apart from the scanlines, so both can be had at once.
    float rasterLine = floor(uv.y * size.y / max(u.jitterHeight, 1.0));
    if (u.jitter > 0.0) {
        float wander = randTime(float2(rasterLine, rasterLine * 0.37), u.time) - 0.5;
        // Squared, so most lines barely move and the occasional one tears well
        // clear of the rest. An even wobble on every line reads as blur.
        sampleUV.x += wander * abs(wander) * u.jitter * 0.16;
    }

    // Where the raster's lines are. Measured from a pixel's middle, not its
    // edge: fragment positions sit on half pixels, so at exactly 2 px apart
    // every pixel would fall halfway between a line's middle and its gap and
    // all come out the same grey. Now a line's middle lands on a pixel at any
    // whole spacing.
    float line = uv.y * size.y - 0.5;

    // --- lensing: ribbed glass, a cylinder lens along each line ---
    //
    // Each band's picture is drawn in toward its middle and pinched at its
    // edges by a share of the band's own height, so it is faint on fine lines
    // and plain on coarse ones. Red and blue bend a little more and less than
    // green, and each ridge catches a glint on its upper shoulder.
    float bend = 0.0;
    float ridge = 0.0;
    if (u.lens > 0.0) {
        float spacing = max(u.scanSpacing, 1.0);
        float phase = fract(line / spacing) - 0.5;
        bend = -sin(2.0 * M_PI_F * phase) / (2.0 * M_PI_F) * spacing * u.lens * 0.9 / size.y;
        ridge = pow(max(0.0, cos(2.0 * M_PI_F * (phase + 0.15))), 8.0) * 0.18 * u.lens;
    }
    float2 read = tubeFrame(sampleUV + float2(0.0, bend), vertical);

    // --- the image, with its afterglow ---
    float3 current;
    if (u.rgbShift > 0.0 || u.lens > 0.0) {
        // The three guns landing in slightly different places. On a monochrome
        // palette this makes coloured fringes rather than the misconvergence it
        // is imitating, which is why it is off unless asked for.
        float spread = u.rgbShift * 0.006;
        current = float3(
            decodeSRGB(tex.sample(linearSampler,
                tubeFrame(sampleUV + float2(spread, bend * 1.12), vertical)).rgb).r,
            decodeSRGB(tex.sample(linearSampler, read).rgb).g,
            decodeSRGB(tex.sample(linearSampler,
                tubeFrame(sampleUV + float2(-spread, bend * 0.88), vertical)).rgb).b);
    } else {
        current = decodeSRGB(tex.sample(linearSampler, read).rgb);
    }
    float3 trail = glowTex.sample(linearSampler, read).rgb;
    // Only the part of the trail that the current frame does not already
    // account for gets the glow's own colour. With a white tint this is exactly
    // `trail`, so following the palette costs nothing.
    float3 color = current + max(trail - current, 0.0) * u.glowTint;

    // --- the raster ---
    //
    // Scanlines are measured along the *warped* coordinate, so they bend with
    // the face of the tube the way real ones do.
    //
    // The beam widens as it brightens. That one behaviour is most of what
    // separates a tube from a picture of stripes laid over the image: a dim
    // line sits thin inside its scanline and the gap above stays black, while a
    // bright one blooms across the gap until the raster all but disappears.
    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    float width = mix(0.32, 3.0, saturate(luma) * u.beamBloom + (1.0 - u.beamBloom) * 0.25);
    // --- and the phosphor mask, on real pixels ---
    float3 own = crtBeam(line, u.scanSpacing, width, u.scanStrength)
        * crtMask(pixel, u.maskKind, u.maskPitch, u.maskStrength);
    if (u.rasterShare > 0.0) {
        // In a dive, painted on the main rain where each line and mask stripe
        // was at its start, so they grow with it about the point dived into.
        float2 shift = tubeFrame(u.rasterShift, vertical) * max(size.x, size.y);
        float zoom = max(u.rasterZoom, 1.0);
        float paintedLine = size.y * 0.5 + (uv.y - 0.5) * size.y / zoom + shift.y - 0.5;
        float2 maskPixel = (pixel - size * 0.5) / zoom + shift + size * 0.5;
        float3 painted = crtBeam(paintedLine, u.scanSpacing, width, u.paintedStrength)
            * crtMask(maskPixel, u.maskKind, u.maskPitch, u.maskStrength);
        own = mix(own, painted, u.rasterShare);
    }
    color *= own;
    // Scanlines genuinely dim a tube, so this only gives back half of what they
    // took — enough that turning them up does not send the whole picture dark,
    // not so much that they stop reading as scanlines.
    color /= 1.0 - u.scanStrength * 0.5;
    // The mask paid back at its own exact mean.
    color *= crtMaskGain(u.maskKind, u.maskStrength);
    // The glint multiplies, so black stays black.
    color *= 1.0 + ridge;

    // --- the glass and the room ---
    float fromCentre = length((uv - 0.5) * 2.0);
    color *= 1.0 - u.vignette * saturate(fromCentre * fromCentre) * 0.75;

    // --- the roll ---
    if (u.roll > 0.0) {
        // The band a camera sees when its shutter and the tube's refresh
        // disagree: a broad brightening, with a hard dark edge running just
        // ahead of it where the beam has not arrived yet.
        //
        // Wrapped to run from -0.5 to 0.5 about the bar rather than 0 to 1, so
        // the band is continuous as it leaves the bottom and returns at the
        // top instead of being cut in half at the seam.
        float d = fract(uv.y - u.rollPosition);
        if (d > 0.5) { d -= 1.0; }
        //
        // The dark edge has to sit well clear of the bright band or the band
        // simply swallows it: a first attempt put it nine hundredths away and
        // the darkening never got below a twentieth, because the brightening
        // was still at seven eighths of full where the dark edge peaked.
        float bright = exp2(-30.0 * d * d);
        float dim = exp2(-120.0 * (d + 0.18) * (d + 0.18));
        color *= 1.0 + u.roll * (bright * 0.9 - dim * 0.9);
    }
    color *= u.flickerGain * u.brightness;

    // The surround is not perfectly black — a switched-off corner of a tube
    // still catches the light in the room.
    //
    // The coefficient is small because this is linear light and sRGB is steep
    // near the bottom: a hundredth of the way up in linear encodes to nearly a
    // tenth on screen. A first attempt at six hundredths read as a plainly grey
    // border rather than a dark one.
    float3 surround = float3(1.0 - u.bezel) * 0.01;
    color = mix(surround, color, onScreen);

    // --- the room ---
    //
    // Both of these belong to the glass rather than to the picture, so they
    // happen after the surround: grain sits on the whole face, and so does the
    // light in the room. Ambient light is what stops black being black, and it
    // does more for the look of a real tube than anything else on this list.
    if (u.noise > 0.0) {
        // --- the static ---
        //
        // Four things had to change together for this to look like anything.
        //
        // **A tile, not a hash.** The values come from a 64×64 blue-noise tile
        // grown by `make blue-noise`. Blue noise holds the same values in the
        // same quantity as white noise — the same amount of error — arranged
        // so that nearly all of it sits at high frequencies, where the eye
        // discards it. White noise clumps at every scale, which is why the old
        // static read as mottling. And thresholding blue noise leaves points
        // that are *evenly spread* rather than clustered, which is the whole
        // trick at the sparse end below.
        //
        // **A frame counter, not a clock.** The tile is walked forward by the
        // golden ratio each frame, which decorrelates it in time while leaving
        // every single frame's spectrum untouched. The old hash added a float
        // `time` to a value of magnitude 43758; left running overnight, that
        // sum has fewer than a hundred distinct fractional values, and the
        // grain quietly coarsens. A `uint` count of frames has no such horizon.
        //
        // **A grain with a size.** One grain per screen pixel is below what the
        // eye resolves on a dense display, which is why the old one washed out
        // however far the slider went. The cell is 2.5 times wider than it is
        // tall, because that is the other half of what makes snow look like
        // snow: the beam sweeps horizontally and the signal has a bandwidth, so
        // the picture cannot change as fast along a line as it can down the
        // screen, and real snow is short dashes rather than round dots.
        //
        // **A shape that moves with the amount.** Low down it is signed and
        // symmetric — an even grain sitting on the glass. High up a threshold
        // rises until only the top sixth of cells light at all, and those ramp
        // to full: sparse bright specks on black, which is what a picture
        // arriving through a weak signal actually looks like. Positive only up
        // there, because snow is light landing on the picture rather than holes
        // dug out of it.
        const float cellStretch = 2.5;
        float grainHeight = max(u.noiseSize, 1.0);
        float2 cell = float2(grainHeight * cellStretch, grainHeight);

        // One texel per grain, aimed at the texel's centre so the tile lands on
        // whole texels however far across the screen the grain is.
        float2 tileUV = (floor(pixel / cell) + 0.5) / 64.0;
        float value = noiseTile.sample(tileSampler, tileUV).r;
        float n01 = fract(value + float(u.frameIndex) * 0.6180339887498949);

        // Straight, not squared. Squared kept every cell lit until well past
        // the middle and then thinned them all at once, so a half-way setting
        // buried the picture more thoroughly than a full one did. Straight, the
        // cells thin out steadily the whole way — three quarters of them lit at
        // a third, half at two thirds, a sixth at the top — and the slider
        // reads as one continuous thing.
        float toSnow = u.noise;
        float threshold = toSnow * 0.85;
        float spark = max(n01 - threshold, 0.0) / max(1.0 - threshold, 0.001);
        // Held down until the field has thinned. The bright end belongs to the
        // sparse specks; letting the amplitude reach it while half the cells
        // are still lit turns the middle of the slider into a grey blanket
        // that hides more of the picture than the top of it does.
        float level = mix(0.09, 0.9, toSnow * toSnow) * u.noise;

        // Noise in the signal drives the beam, and the beam only knows one
        // colour, so the static comes out whatever the phosphor is. `glowTint`
        // already holds it — the same choice the afterglow is given — and its
        // white default means "follow the picture", which for the afterglow is
        // the palette and here is simply white. That is the right answer for a
        // colour tube anyway; a named green or amber phosphor tints the snow
        // with it. Normalised, so a dark tint changes the hue rather than
        // quietly turning the static off.
        float3 tint = u.glowTint
            / max(max(u.glowTint.r, u.glowTint.g), max(u.glowTint.b, 0.001));

        color += tint * mix((n01 - 0.5) * 2.0, spark, toSnow) * level;
    }
    if (u.ambient > 0.0) {
        // Three hundredths of full, which is a plain grey wash at the top of
        // the control. A hundredth read as almost nothing: it lifted black by
        // about four percent on screen, and the whole point of this one is to
        // be seen sitting on the glass in front of the picture.
        color += u.ambient * 0.03 * saturate(1.0 - 0.45 * fromCentre);
    }

    return float4(encodeSRGB(max(color, 0.0)), 1.0);
}

// MARK: - Film grain

struct GrainUniforms {
    float amount;
    float grainSize;   // screen pixels
    float seed;        // a whole new grain each frame of the rain's clock
};

static inline float grainHash(float2 p) {
    p = fract(p * float2(443.897, 441.423));
    p += dot(p, p.yx + 19.19);
    return fract((p.x + p.y) * p.x);
}

/// Value noise: random values on a lattice a grain apart, blended smoothly, so
/// a grain has a soft edge rather than a square one.
static inline float grainNoise(float2 p, float seed) {
    float2 cell = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = grainHash(cell + seed);
    float b = grainHash(cell + float2(1, 0) + seed);
    float c = grainHash(cell + float2(0, 1) + seed);
    float d = grainHash(cell + float2(1, 1) + seed);
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

/// Grain over the finished picture: soft-edged and monochrome, strongest in the
/// mid-tones and faint over black, so the dark between the drops stays dark.
/// The last thing drawn, over the tube as well, because it is on the film.
fragment float4 grainFragment(ScreenVaryings in [[stage_in]],
                              constant GrainUniforms &u [[buffer(0)]],
                              texture2d<float> tex [[texture(0)]]) {
    float3 color = tex.sample(linearSampler, in.uv).rgb;
    // Two octaves, summed and centred on zero, for a less regular grain
    float2 p = in.position.xy / max(u.grainSize, 0.5);
    float n = (grainNoise(p, u.seed) + grainNoise(p * 2.03 + 17.0, u.seed) * 0.5) / 1.5 - 0.5;
    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    // Most where the picture is mid-lit; a little over black, so it still reads as film
    float weight = mix(0.3, 1.0, saturate(luma * 4.0)) * (1.0 - 0.5 * saturate(luma - 0.5));
    // Value noise clusters near its middle, so it is stretched back out to read as grain
    color += n * 2.5 * u.amount * 0.6 * weight;
    return float4(max(color, 0.0), 1.0);
}
