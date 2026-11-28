#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter: the pieces' motion for this frame, one slot per lattice cell.
//
// A piece's transform depends only on the clock and the piece, never on the
// pixel, so it is worked out here once per frame on a tiny target (160 x 10)
// instead of once per candidate per pixel in the shatter pass (that was most
// of a 6 ms frame). Each cell gets LAT_SLOT texels, two 16-bit numbers each:
//
//   k = 0  the cell's seed (static)                     [-6, 6]
//   k = 1  where the seed is on screen now (moved)       [-8, 8]
//   k = 2  cos / sin of the piece's spin
//   k = 3  cos of its tumble, 1 / its scale
//   k = 4  tumble axis (8 + 8 bit), sin of the tumble (8 bit), valid flag
//
// so the shatter pass maps a pixel back into the cell with
//   qo = seed + untumble(unspin(q - moved) * invScale)
//
// Must stay in step with shatter.fsh: both derive the timing (rise, tp, fall)
// from the same ShatterConfig in the same way.

#include <minecraft:globals.glsl>
#include <event_test:shatter_clock.glsl>
#include <event_test:shatter_common.glsl>

uniform sampler2D InSampler;   // only for its size (SamplerInfo.InSize)

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
};

layout(std140) uniform ShatterConfig {
    vec4 Clock;
    vec4 Beats;
    vec4 Impact;
    vec4 Energy;
    vec4 Look;
    vec4 Motion;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    ivec2 px = ivec2(floor(texCoord * OutSize));
    int cell = px.x / LAT_SLOT;
    int k = px.x - cell * LAT_SLOT;
    float j = float(px.y);
    float ii = float(cell);

    sectors = clamp(Impact.z, 3.0, float(LAT_SECTORS));
    logG = log(max(Impact.w, 1.05));
    fragColor = vec4(0.0);
    if (ii >= sectors) return;

    vec2 s = seedAt(j, ii);
    if (k == 0) {
        fragColor = packPair(s, SEED_RANGE);
        return;
    }

    float t = sh_elapsed(Clock.x, Clock.y);
    float B2 = Beats.x;
    float tau = t - Beats.y;
    bool broken = tau >= 0.0;
    float rise = smoothstep(B2 + 1.5, Beats.y, t);
    float tp = broken ? tau + POP * (1.0 - exp(-tau)) : 0.0;
    float fall = broken ? 0.5 * Motion.w * tau * tau : 0.0;
    float jt = t * 3.0;
    float pxU = 1.0 / max(InSize.y, 1.0);
    float k1080 = InSize.y / 1080.0;

    // The piece this cell belongs to: its run of rings inside the wedge,
    // between the ring cracks that actually open. Every cell of a piece gets
    // the same transform, so a piece moves as one rigid shard (long blades and
    // small chips, no seams where nothing broke).
    float lo = j;
    for (int n = 0; n < 3; ++n) {
        if (lo <= 0.0 || ringCracks(lo, ii)) break;
        lo -= 1.0;
    }
    float hi = j;
    for (int n = 0; n < 3; ++n) {
        if (ringCracks(hi + 1.0, ii)) break;
        hi += 1.0;
    }
    vec2 sLo = seedAt(lo, ii);
    vec2 sHi = seedAt(hi, ii);
    vec2 pc = 0.5 * (sLo + sHi);
    float rIn = length(sLo) * exp(-0.5 * logG);
    float rOut = length(sHi) * exp(0.5 * logG);
    float rs = length(pc);
    vec2 dir = pc / max(rs, 1.0e-5);
    vec4 h = hash42(vec2(lo * 1.13 + 0.7, ii * 2.71 + 9.1));
    vec4 h2 = hash42(vec2(lo * 4.21 + 3.3, ii * 0.57 + 1.9));

    // beat 2: the piece slips once the ring crack outside it has run past
    float slip = (t >= B2) ? spring(t - (B2 + frontTime(min(rOut, REACH), CRACK2))) : 0.0;
    vec2 slipVec = ((h.xy - 0.5) * 2.0 + dir * 0.5) * LURCH_PX * k1080 * pxU * slip;
    float slipRot = (h.z - 0.5) * 0.014 * slip;

    // the build: the pane bows toward the viewer and trembles
    float bow = rise * rise * (0.6 + 0.8 * h.w) * exp(-rs * 1.4);
    vec2 trem = (hash22(vec2(floor(jt) + lo * 13.0, ii)) - 0.5) * 2.0 * 1.1 * rise * k1080 * pxU;
    vec2 base = pc + slipVec + dir * 0.012 * bow + trem;

    // the break: toward the camera, outward, falling, spinning, tumbling
    float vz = Motion.x * (0.86 + 0.28 * h2.x);
    float kap = Motion.y * (0.75 + 0.50 * h2.y);
    float z = broken ? 1.0 - vz * tp : 1.0;
    float scale = (1.0 + 0.025 * bow) / max(z, 0.01);
    vec2 pos = broken ? (base * (1.0 + kap * tp) + dir * MU * tp) / max(z, 0.01) - vec2(0.0, fall)
                      : base;
    // small chips spin fast, long blades slowly
    float spin = (h2.z - 0.5) * 2.0 * Motion.z * clamp(0.10 / (rOut - rIn + 0.02), 0.35, 2.2);
    float ang = slipRot + (broken ? spin * tp : 0.0);
    // every piece tumbles at least a little, so a glint sweeps past instead of
    // parking a slow piece in the highlight
    float tr = (h2.w - 0.5) * 2.0;
    tr = sign(tr) * (0.35 + 0.65 * abs(tr));
    float tilt = broken ? tr * TILT * tp : 0.0;
    float axA = hash11(lo * 17.0 + ii * 3.0 + 0.5) * TAU;
    vec2 ax = vec2(cos(axA), sin(axA));
    float ct = cos(tilt);
    float cs = cos(ang);
    float sn = sin(ang);

    // where this cell's seed is on screen: pos + spin(scale * tumble(s - pc))
    vec2 u = s - pc;
    u += ax * (dot(u, ax) * (ct - 1.0));
    u *= scale;
    vec2 moved = pos + vec2(cs * u.x - sn * u.y, sn * u.x + cs * u.y);

    bool valid = z > 0.09 && abs(moved.x) < POS_RANGE && abs(moved.y) < POS_RANGE;

    if (k == 1) {
        fragColor = packPair(moved, POS_RANGE);
    } else if (k == 2) {
        fragColor = packPair(vec2(cs, sn), 1.0);
    } else if (k == 3) {
        fragColor = vec4(pack16(ct * 0.5 + 0.5), pack16(1.0 / scale));
    } else {
        fragColor = vec4(ax * 0.5 + 0.5, sin(tilt) * 0.5 + 0.5, valid ? 1.0 : 0.0);
    }
    // keeps the (size-only) input referenced, so the pass's bind group always
    // matches what the JSON supplies
    if (texture(InSampler, vec2(0.5)).a < -1.0) fragColor = vec4(1.0);
}
