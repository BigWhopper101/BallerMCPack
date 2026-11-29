#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter: every piece's 3D pose for this frame, one slot per lattice cell,
// at LAT_TIMES moments across the shutter (layout in shatter_common.glsl).
//
// A piece is a flat polygon of the pane, which sits at depth 1 in front of a
// pinhole camera. Before the break it only slips and bows; once it is
// released (staggered outward from the impact) it flies as a rigid body:
// toward the camera and outward, falling, tumbling about a 3D axis. The
// shatter pass hits each candidate piece's plane with the pixel's view ray,
// which gives real perspective: a tilting shard foreshortens, its near edge
// grows, pieces cross in depth.
//
// Must stay in step with shatter.fsh: both derive the timing from the same
// ShatterConfig in the same way.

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
    vec4 Glass;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    ivec2 px = ivec2(floor(texCoord * OutSize));
    int cell = px.x / LAT_SLOT;
    int k = px.x - cell * LAT_SLOT;
    int smp = px.y / LAT_RINGS;
    float j = float(px.y - smp * LAT_RINGS);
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

    float t = sh_elapsed(Clock.x, Clock.y) + sampleOffset(smp) * Glass.y;
    float B2 = Beats.x;
    float rise = smoothstep(B2 + 1.5, Beats.y, t);
    float jt = t * 3.0;
    float pxU = 1.0 / max(InSize.y, 1.0);
    float k1080 = InSize.y / 1080.0;
    vec2 cOff = (Impact.xy - 0.5) * vec2(InSize.x / max(InSize.y, 1.0), 1.0);

    // The piece this cell belongs to: its run of rings inside the wedge,
    // between the ring cracks that actually open (at most 4 rings).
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
    // quantised here, so both passes rotate the piece about the same point
    vec2 pc = unpackS2(packS2(0.5 * (sLo + sHi), PC_RANGE), PC_RANGE);
    float rIn = length(sLo) * exp(-0.5 * logG);
    float rOut = length(sHi) * exp(0.5 * logG);
    float rs = length(pc);
    vec2 dir = pc / max(rs, 1.0e-5);
    vec4 h = hash42(vec2(lo * 1.13 + 0.7, ii * 2.71 + 9.1));
    vec4 h2 = hash42(vec2(lo * 4.21 + 3.3, ii * 0.57 + 1.9));
    vec4 h3 = hash42(vec2(lo * 2.37 + 8.1, ii * 1.33 + 4.4));

    // ---- before the release: slip at beat 2, bow and tremble in the build ----
    float slip = (t >= B2) ? spring(t - (B2 + frontTime(min(rOut, REACH), CRACK2))) : 0.0;
    vec2 slipPane = ((h.xy - 0.5) * 2.0 + dir * 0.5) * LURCH_PX * k1080 * pxU * slip;
    float slipRot = (h.z - 0.5) * 0.014 * slip;
    float bow = rise * rise * (0.6 + 0.8 * h.w) * exp(-rs * 1.4);
    vec2 trem = (hash22(vec2(floor(jt) + lo * 13.0, ii)) - 0.5) * 2.0 * 1.1 * rise * k1080 * pxU;
    // pane units -> world units at depth 1 is a divide by K_PROJ; the bow pulls
    // the pane toward the viewer, and perspective does the rest
    vec3 D = vec3((slipPane + trem) / K_PROJ, -0.035 * bow);
    vec4 q = quatAxisAngle(vec3(0.0, 0.0, 1.0), slipRot);
    float img = 1.0;

    // ---- the release: staggered out from the impact, then a rigid flight ----
    float tRel = Beats.y + Glass.x * rs + 0.9 * h3.x;
    float tau = t - tRel;
    if (tau > 0.0) {
        float tp = tau + POP * (1.0 - exp(-tau));
        // depth speed varies +-20% per piece: enough for pieces to pass each
        // other in depth, little enough that the shatter pass's search window
        // (built from the average flight) still finds every piece
        float vz = Motion.x * (0.80 + 0.40 * h2.x);
        float vo = Motion.y * (0.60 + 0.80 * h2.y);
        vec2 lat = (h3.yz - 0.5) * 1.2 * Motion.y;
        D += vec3((dir * vo + lat) * tp, -vz * tp);
        D.y -= 0.5 * Motion.w * tau * tau;
        // tumble about a 3D axis, mostly in the pane's plane; small chips
        // spin fast, long blades slowly
        float axA = hash11(lo * 17.0 + ii * 3.0 + 0.5) * TAU;
        vec3 ax3 = normalize(vec3(cos(axA), sin(axA), (h.w - 0.5) * 0.6));
        float tr = (h2.w - 0.5) * 2.0;
        tr = sign(tr) * (0.35 + 0.65 * abs(tr));
        float w = tr * Motion.z * clamp(0.10 / (rOut - rIn + 0.02), 0.4, 2.2);
        q = quatMul(quatAxisAngle(ax3, w * tp), q);
        // the frozen picture peels off the glass as it flies
        // (it holds for a few ticks first, so the frozen frame is seen breaking)
        img = 1.0 - smoothstep(3.0, 3.0 + max(Beats.z, 0.5), tau);
    }

    bool valid = (1.0 + D.z) > 0.18 && abs(D.x) < D_RANGE && abs(D.y) < D_RANGE
              && D.z > -DZ_RANGE;

    // where this cell's seed point is now, as a displacement from where it sits
    // on the pane at rest (exactly zero at rest: an unmoved pane must map
    // every pixel back onto itself)
    vec2 sp = (s - pc) / K_PROJ;
    vec3 Ds = D + quatRot(q, vec3(sp, 0.0)) - vec3(sp, 0.0);
    bool okS = abs(Ds.x) < D_RANGE && abs(Ds.y) < D_RANGE && Ds.z > -DZ_RANGE;

    if (k == 1) {
        fragColor = packS2(Ds.xy, D_RANGE);
    } else if (k == 2) {
        // how far the piece reaches from this cell's seed point (world units
        // / 2, rounded up; 0 = gone): the shatter pass's crater-chip bound
        float radPane = length(vec2((rOut - rIn) * 0.75 + 0.01, rOut * 3.1416 / sectors * 1.6));
        if (lo == 0.0) radPane = max(radPane, 4.0 * rs + 0.02);     // crater chips reach the centre
        float radW = (radPane + length(s - pc)) / K_PROJ;
        float enc = clamp(ceil(radW / 2.0 * 255.0) / 255.0, 1.0 / 255.0, 1.0);
        fragColor = vec4(packS16(Ds.z, DZ_RANGE), img, (valid && okS) ? enc : 0.0);
    } else if (k == 3) {
        fragColor = packS2(q.xy, 1.0);
    } else {
        fragColor = packS2(q.zw, 1.0);
    }
    // keeps the (size-only) input referenced, so the pass's bind group always
    // matches what the JSON supplies
    if (texture(InSampler, vec2(0.5)).a < -1.0) fragColor = vec4(1.0);
}
