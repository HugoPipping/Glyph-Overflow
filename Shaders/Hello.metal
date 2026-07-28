// M1 "first light" shader.
//
// Draws one triangle big enough to cover the screen and shades it with a
// slow green pulse. Its only job is to prove the whole chain works inside
// the screensaver sandbox before we port any of Rezmason's real shaders.

#include <metal_stdlib>
using namespace metal;

struct Varyings {
    float4 position [[position]];
    float2 uv;
};

struct Uniforms {
    float time;         // seconds since the view started animating
    float2 resolution;  // drawable size in pixels
};

// The classic fullscreen-triangle trick: three vertices, no vertex buffer.
// vertex 0 -> (-1,-1), vertex 1 -> (3,-1), vertex 2 -> (-1,3).
// The triangle overhangs the screen, which is cheaper than two quad triangles.
vertex Varyings fullscreenVertex(uint vertexID [[vertex_id]]) {
    float2 p = float2((vertexID << 1) & 2, vertexID & 2);
    Varyings out;
    out.uv = p;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

fragment half4 helloFragment(Varyings in [[stage_in]],
                             constant Uniforms &u [[buffer(0)]]) {
    // Slow breathing pulse so we can tell animation is actually running,
    // not just a single frame stuck on screen.
    float pulse = 0.5 + 0.5 * sin(u.time * 1.5);

    // Correct for aspect ratio so the vignette is round, not oval.
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 centred = (in.uv - 0.5) * float2(aspect, 1.0);
    float vignette = 1.0 - smoothstep(0.2, 0.85, length(centred));

    float g = (0.20 + 0.55 * pulse) * vignette;

    // Phosphor green, roughly the palette we are heading towards.
    return half4(half(g * 0.10), half(g), half(g * 0.22), 1.0h);
}
