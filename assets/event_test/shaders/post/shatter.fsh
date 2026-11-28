#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter, pass 3 of 3: the screen breaks like a pane of glass.
// event_test:shatter_<nnn>  (one variant per tick of a 480-tick window)
//
// Built for the Incident's 2:08 drop. The music is 128 BPM, so a beat is
// 9.375 ticks, and the drop itself lands on a beat:
//
//   beat 1  t = 0       IMPACT. The frame freezes (time stops), a two-tone
//                       impact frame flashes, and radial cracks race out from
//                       the impact point with the crystal's energy glowing in
//                       them. The whole pane jolts.
//   beat 2  t = 9.375   The ring cracks race out, every shard slips a few
//                       pixels and springs back (the pane is now loose), the
//                       energy pulses. From here the cracks get hotter and the
//                       pane bows toward the viewer.
//   beat 3  t = 18.75   BREAK. The shards blow toward the camera, spinning and
//                       tumbling, and catch the light as they go. Behind them is
//                       the LIVE world, flooded white-magenta, with a shockwave
//                       ring and light rays tearing out of the impact point.
//   t = 18.75 .. ~70    The flood and the chromatic split settle to an exact
//                       copy of the frame; the controller then removes the id.
//
// HOW THE GLASS IS FROZEN. The chain keeps a persistent copy of the frame
// ("frozen") that shatter_freeze refreshes every frame until the impact and
// then stops refreshing. shatter_stamp, a 1x1 persistent state machine, decides
// that from the clock alone and also makes the effect safe to add late (it
// freezes the first frame it sees) and impossible to replay if the controller
// never removes it (state "done" sticks). See shatter_clock.glsl.
//
// HOW THE SHARDS MOVE. The pane is a Voronoi diagram whose seeds sit on a
// jittered log-polar lattice around the impact point: N sectors (the radial
// cracks) and rings that grow by a factor G each, so the chips are small at the
// impact and the blades long at the edges, like a struck pane. Every shard is a
// rigid piece with its own motion (scale toward the camera, outward spread,
// spin, a tumble about an in-plane axis, gravity). To draw a pixel, each
// shard that could have landed there is inverse-transformed and tested against
// its ORIGINAL cell. The nearest-to-camera shard that contains the pixel wins.
// Nothing is approximated by smearing: pieces keep their exact outline.
//
// Stack order: post effects composite in the order they were added. The
// Incident adds this right after the letterbox slide, so the static
// `cine_hold` bars (added later by cinebars.py) sit on top and stay clean.

#include <minecraft:globals.glsl>
#include <event_test:shatter_clock.glsl>
#include <event_test:shatter_common.glsl>

uniform sampler2D InSampler;       // the live frame (everything under this effect)
uniform sampler2D FrozenSampler;   // the frame held at the impact
uniform sampler2D StampSampler;    // this frame's state (1x1)
uniform sampler2D LatticeSampler;  // the pieces' motion this frame (shatter_lattice)

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
    vec2 FrozenSize;
    vec2 StampSize;
    vec2 LatticeSize;
};

layout(std140) uniform ShatterConfig {
    // x = baked start tick within the window, y = window, z = end tick,
    // w = impact frame length (ticks)
    vec4 Clock;
    // x = second crack (beat 2), y = break (beat 3), z = shard flight (ticks),
    // w = flood decay (ticks)
    vec4 Beats;
    // xy = impact point (uv, y up), z = sectors (radial cracks), w = ring growth
    vec4 Impact;
    // rgb = energy colour (the crystal), w = crack glow gain
    vec4 Energy;
    // x = impact frame strength, y = glint strength, z = chromatic split (px
    // at 1080p), w = light ray strength
    vec4 Look;
    // x = speed toward the camera (1/tick), y = outward spread (1/tick),
    // z = spin (rad/tick), w = gravity (screen heights/tick^2)
    vec4 Motion;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

float glowReach;

float reachMask(float rho) {
    return exp(-max(rho - glowReach, 0.0) / 0.07);
}

float luma(vec3 c) {
    return dot(c, vec3(0.299, 0.587, 0.114));
}

// ---- per-pixel context, set in main() before the shard search ---------------
vec2 gQ;            // pixel, aspect space, relative to the impact (pane jitter in)
vec2 gC;
vec2 gAsp;
float gT;
float gTau;
float gK;           // px at 1080p -> px here
float gPxU;         // one pixel in screen-height units
float gEnergy;
float gF1;          // radial crack front
float gF2;          // ring crack front
float gM1;          // radial front still moving
float gM2;          // ring front still moving
bool gBroken;
bool gStill;
int gJ0;
int gI0;

// ---- the winning shard ------------------------------------------------------
float wScale;
vec2 wOrig;
float wAlpha;
float wCos;
vec3 wNormal;
int wJ;
int wI;
vec2 wS;

// ---- the winner's edges -----------------------------------------------------
vec2 wEdgeN;
float wDistU;       // to its nearest real crack, screen-height units (unscaled)
float wLine;        // revealed crack core
float wGlow;        // revealed crack glow
float wTip;         // crack tip spark

int wrapSector(int i) {
    return int(mod(float(i), sectors));
}

vec4 lat(int ic, int j, int k) {
    return texelFetch(LatticeSampler, ivec2(ic * LAT_SLOT + k, j), 0);
}

// The seed of cell (ring j, sector i), from the lattice. A ring that does not
// exist is a seed infinitely far away: never a neighbour, never a border.
// (Seeds are read from the texture rather than kept in a local table: a
// dynamically indexed array spills to local memory, and an unrolled one made
// a shader the driver took 0.6 s to compile.)
vec2 seedLat(int j, int i) {
    if (j < 0 || j >= LAT_RINGS) return vec2(1.0e4);
    return unpackPair(lat(wrapSector(i), j, 0), SEED_RANGE);
}

// signed distance from p to the bisector of s and n (> 0 on s's side)
float bis(vec2 s, vec2 n, vec2 p) {
    vec2 e = n - s;
    return dot(0.5 * (s + n) - p, e) / max(length(e), 1.0e-6);
}

// Test one lattice cell: read where its piece has moved it (shatter_lattice),
// map the pixel back into the cell's original frame and check the bisectors
// with its eight neighbours.
void testCell(int jc, int ic) {
    if (jc < 0 || jc >= LAT_RINGS - 1) return;     // ring 9+ is never on screen
    vec2 qo = gQ;
    float scale = 1.0;
    float inv = 1.0;
    float ct = 1.0;
    vec3 nrm = vec3(0.0, 0.0, 1.0);
    vec2 s = seedLat(jc, ic);
    if (!gStill) {
        vec4 t4 = lat(ic, jc, 4);
        if (t4.a < 0.5) return;                   // flown past the camera / off the map
        vec4 t3 = lat(ic, jc, 3);
        ct = unpack16(t3.rg) * 2.0 - 1.0;
        if (abs(ct) < 0.06) return;               // edge-on: a sliver of nothing
        inv = unpack16(t3.ba);
        scale = 1.0 / max(inv, 1.0e-4);
        if (scale <= wScale) return;              // something nearer already won
        vec2 moved = unpackPair(lat(ic, jc, 1), POS_RANGE);
        vec2 cssn = unpackPair(lat(ic, jc, 2), 1.0);
        vec2 ax = t4.rg * 2.0 - 1.0;
        // screen -> the cell's original frame
        vec2 rel = gQ - moved;
        rel = vec2(cssn.x * rel.x + cssn.y * rel.y, -cssn.y * rel.x + cssn.x * rel.y) * inv;
        float al = dot(rel, ax);
        rel += ax * (al / ct - al);
        qo = s + rel;
        // the shard's normal: tilted about its (spun) axis
        vec2 axS = vec2(cssn.x * ax.x - cssn.y * ax.y, cssn.y * ax.x + cssn.x * ax.y);
        nrm = vec3(vec2(-axS.y, axS.x) * (t4.b * 2.0 - 1.0), ct);
    }
    if (scale <= wScale) return;

    // the pane only ever covered the screen
    vec2 uvo = gC + qo / gAsp;
    if (uvo.x < 0.0 || uvo.x > 1.0 || uvo.y < 0.0 || uvo.y > 1.0) return;

    for (int k = 0; k < 9; ++k) {
        if (k == 4) continue;
        if (bis(s, seedLat(jc + k / 3 - 1, ic + k - (k / 3) * 3 - 1), qo) < 0.0) return;
    }

    wScale = scale;
    wOrig = qo;
    wAlpha = gBroken ? smoothstep(0.10, 0.30, inv)
                       * (1.0 - smoothstep(max(Beats.z, 1.0) * 0.6, max(Beats.z, 1.0), gTau))
                     : 1.0;
    wCos = ct;
    wNormal = nrm;
    wJ = jc;
    wI = ic;
    wS = s;
}

// One edge of the winning cell: is it a real crack, has its front got here,
// and what does it draw (core line, glow, tip spark)?
void edgeAcc(int da, int db) {
    // A crack between wedges is radial (beat 1). Inside a wedge it is a ring
    // crack (beat 2), and only some open; the crater's rings all go at beat 1.
    int jn = wJ + da;
    bool radial = (db != 0);
    float m = float(max(wJ, jn));
    float ii = float(wI);
    if (!radial && !ringCracks(m, ii)) return;
    vec2 n = seedLat(jn, wI + db);
    vec2 en = normalize(n - wS);
    float dd = dot(0.5 * (wS + n) - wOrig, en);
    if (dd < wDistU) {
        wDistU = dd;
        wEdgeN = en;
    }
    float rho = length(wOrig);
    float iin = mod(ii + float(db), sectors);
    bool early = radial || m <= 2.0;
    float eh = hash12(vec2(float(wJ + jn) * 1.37 + 0.3, ii + iin + 0.7));
    float f = (early ? gF1 : gF2) * (0.80 + 0.40 * eh);
    float mv = early ? gM1 : gM2;
    float rev = 1.0 - smoothstep(f - 0.035, f + 0.004, rho);
    float dpx = max(dd, 0.0) * wScale / gPxU;
    // not every crack is equal: ring cracks are fainter and thinner than the
    // radial ones, and each edge varies
    float eh2 = hash12(vec2(float(wJ + jn) * 2.91 + 5.1, ii + iin + 3.3));
    float bright = radial ? 0.75 + 0.25 * eh2 : 0.40 + 0.45 * eh2;
    float wid = (radial ? 1.30 : 0.95) * (0.8 + 0.4 * eh2) * gK;
    float glowW = (1.4 + 4.2 * gEnergy) * gK;
    wLine = max(wLine, rev * bright * (1.0 - smoothstep(0.3 * wid, wid, dpx)));
    wGlow = max(wGlow, rev * bright * (radial ? 1.0 : 0.55) * exp(-dpx / glowW)
                       * reachMask(rho));
    float tip = exp(-(rho - f) * (rho - f) / (0.045 * 0.045));
    wTip = max(wTip, mv * tip * exp(-dpx / (3.0 * gK)));
}

void main() {
    vec2 pix = floor(texCoord * OutSize);
    vec2 uv = (pix + 0.5) / OutSize;
    vec4 live0 = texture(InSampler, uv);

    float state = sh_stamp_state(texture(StampSampler, vec2(0.5)));
    float t = sh_elapsed(Clock.x, Clock.y);
    if (state < 1.5 || state > 2.5 || t < 0.0 || t >= Clock.z) {
        fragColor = live0;          // exact copy: before, after, or done
        return;
    }

    sectors = clamp(Impact.z, 3.0, float(LAT_SECTORS));
    logG = log(max(Impact.w, 1.05));
    float aspect = OutSize.x / OutSize.y;
    vec2 asp = vec2(aspect, 1.0);
    vec2 C = Impact.xy;
    float pxU = 1.0 / OutSize.y;            // one pixel, in screen-height units
    float k1080 = OutSize.y / 1080.0;       // pixel sizes are authored at 1080p

    float B2 = Beats.x;
    float BR = Beats.y;
    float FLY = max(Beats.z, 1.0);
    float tau = t - BR;                     // ticks since the break
    bool broken = tau >= 0.0;
    float endFade = 1.0 - smoothstep(Clock.z - 14.0, Clock.z, t);

    // ---- energy in the cracks --------------------------------------------
    float e1 = exp(-t / 2.2);
    float e2 = (t >= B2) ? exp(-(t - B2) / 2.0) : 0.0;
    float rise = smoothstep(B2 + 1.5, BR, t);
    float energy = broken ? 0.7 * exp(-tau / 5.0)
                          : 0.32 + 0.95 * e1 + 0.65 * e2 + 1.0 * rise * rise;

    // ---- the pane shakes on each hit ---------------------------------------
    float jAmp = broken ? 0.0
               : (7.0 * exp(-t / 2.5) + ((t >= B2) ? 5.0 * exp(-(t - B2) / 2.0) : 0.0)
                  + 1.2 * rise) * k1080;
    float jt = t * 3.0;                     // three new offsets a tick (60 Hz)
    vec2 jit = mix(hash22(vec2(floor(jt), 7.7)), hash22(vec2(floor(jt) + 1.0, 7.7)),
                   smoothstep(0.0, 1.0, fract(jt))) - 0.5;
    vec2 q = (uv - C) * asp - jit * 2.0 * jAmp * pxU;

    // ---- which part of the lattice can be here? ------------------------------
    // Undo the AVERAGE motion to find the cell this pixel came from, then test
    // the shards around it (per-shard speeds differ, hence the window).
    float tp = broken ? tau + POP * (1.0 - exp(-tau)) : 0.0;
    float zAvg = max(1.0 - Motion.x * tp, 0.10);
    float fall = broken ? 0.5 * Motion.w * tau * tau : 0.0;
    vec2 qg = q + vec2(0.0, fall);
    float r0g = (length(qg) * zAvg - MU * tp) / (1.0 + Motion.y * tp);
    r0g = max(r0g, R0 * 1.05);

    gQ = q;
    gC = C;
    gAsp = asp;
    gT = t;
    gTau = tau;
    gK = k1080;
    gPxU = pxU;
    gEnergy = energy;
    gBroken = broken;
    // Nothing moves before beat 2 (no slip, no bow), so until then a pixel's
    // shard is simply the cell it is in: no transforms, no piece lookup, and a
    // smaller window. Once every shard has flown, there is no glass at all.
    gStill = t < B2;
    bool glassGone = broken && tau >= FLY;
    gJ0 = int(floor(log(r0g / R0) / logG));
    gI0 = int(floor(atan(qg.y, qg.x) / TAU * sectors));

    // how far out the energy has crept along the cracks
    glowReach = broken ? 2.0 : 0.16 + 0.35 * (1.0 - exp(-t / 2.0))
              + ((t >= B2) ? 0.30 * (1.0 - exp(-(t - B2) / 2.0)) : 0.0) + 0.9 * rise;
    gF1 = frontAt(t, CRACK1);
    gF2 = (t >= B2) ? frontAt(t - B2, CRACK2) : 0.0;
    gM1 = 1.0 - smoothstep(CRACK1 * 0.8, CRACK1, t);
    gM2 = (t >= B2) ? 1.0 - smoothstep(CRACK2 * 0.8, CRACK2, t - B2) : 0.0;

    // ---- step 1: which shard is on top here? ---------------------------------
    // Cheap per candidate: four texel reads for its piece's transform, the
    // inverse map, and the bisector tests (bailing at the first miss). The
    // expensive part (which cracks are open, glow, sparks) runs once, for the
    // winner, in step 2. Before beat 2 nothing moves, so only the 3 x 3 cells
    // around the pixel can hold it; after, faster pieces from inner rings and
    // slower ones from outer rings can land here too (rings -2 .. +2).
    wScale = -1.0;
    wJ = -1;
    wI = 0;
    wAlpha = 0.0;
    wCos = 1.0;
    wNormal = vec3(0.0, 0.0, 1.0);
    wS = vec2(0.0);
    wOrig = vec2(0.0);
    if (!glassGone) {
        int reach = gStill ? 1 : 2;
        for (int da = -2; da <= 2; ++da) {
            if (da < -reach || da > reach) continue;
            for (int db = -1; db <= 1; ++db) {
                testCell(gJ0 + da, wrapSector(gI0 + db));
            }
        }
    }

    // ---- step 2: the winner's edges ------------------------------------------
    wEdgeN = vec2(0.0, 1.0);
    wDistU = 1.0e9;
    wLine = 0.0;
    wGlow = 0.0;
    wTip = 0.0;
    if (wScale > 0.0) {
        for (int k = 0; k < 9; ++k) {
            if (k == 4) continue;
            edgeAcc(k / 3 - 1, k - (k / 3) * 3 - 1);
        }
    }
    float wDist = wDistU * wScale / pxU;        // px to the nearest real crack
    vec2 wEdge = wEdgeN;

    // ---- behind the glass ----------------------------------------------------
    float r = length(q);
    vec2 dirq = q / max(r, 1.0e-5);
    vec3 world;
    float flood = 0.0;
    if (broken) {
        // shockwave: a refracting ring racing out of the impact point
        float Rs = 0.12 * tau;
        float w = 0.05 + 0.006 * tau;
        float band = exp(-(r - Rs) * (r - Rs) / (w * w));
        float push = band * 0.040 * exp(-tau / 9.0) * endFade;
        float ca = (Look.z * k1080 * pxU * exp(-tau / 14.0) * smoothstep(0.0, 0.5, r)
                    + band * 0.010 * exp(-tau / 9.0)) * endFade;
        vec2 dUV = dirq * push / asp;
        vec2 cUV = dirq * ca / asp;
        world.r = texture(InSampler, uv - dUV - cUV).r;
        world.g = texture(InSampler, uv - dUV).g;
        world.b = texture(InSampler, uv - dUV + cUV).b;

        // the flood: energy pours out of the break, white-hot, then magenta
        flood = smoothstep(0.0, 0.5, tau) * exp(-tau / max(Beats.w, 0.5)) * endFade;
        float flash = smoothstep(0.0, 0.4, tau) * exp(-tau / 1.2);
        vec3 floodCol = mix(Energy.rgb, vec3(1.0), 0.35);
        world += floodCol * flood * 0.55 + vec3(1.0, 0.95, 1.0) * flash * 0.75;

        // light rays tearing out of the impact point
        float th = atan(q.y, q.x) / TAU * 72.0;
        float rn = mix(hash11(mod(floor(th), 72.0) + 0.5), hash11(mod(floor(th) + 1.0, 72.0) + 0.5),
                       smoothstep(0.0, 1.0, fract(th)));
        float th2 = atan(q.y, q.x) / TAU * 29.0 + 3.0;
        float rn2 = mix(hash11(mod(floor(th2), 29.0) + 7.5), hash11(mod(floor(th2) + 1.0, 29.0) + 7.5),
                        smoothstep(0.0, 1.0, fract(th2)));
        float rays = pow(rn * rn2, 2.0) * exp(-r * 1.1) * smoothstep(0.0, 0.6, tau)
                   * exp(-tau / 7.0) * Look.w * endFade;
        world += mix(Energy.rgb, vec3(1.0), 0.5) * rays * 2.2;

        // the ring's own light
        world += mix(vec3(1.0), Energy.rgb, 0.5) * band * 0.30 * exp(-tau / 7.0) * endFade;

        // afterglow: the frame edges stay faintly charged while it settles
        float vig = smoothstep(0.35, 1.15, r);
        world = mix(world, world * mix(vec3(1.0), Energy.rgb * 1.25, 0.35),
                    vig * 0.6 * exp(-tau / 16.0) * endFade);
    } else {
        // before the break the only gaps are the slipped cracks: light leaks
        world = mix(Energy.rgb, vec3(1.0), 0.35) * (0.55 + 0.65 * energy);
    }

    vec3 col = world;
    float sceneL = luma(world);

    if (wScale > 0.0) {
        vec2 uvo = C + wOrig / asp;
        // the bevel refracts: within a few px of the border the edge bends the
        // picture inward, red more than blue (dispersion)
        float bev = 1.0 - smoothstep(0.0, 7.0 * k1080, wDist);
        float bend = bev * (broken ? 5.0 : 2.0) * k1080 * pxU;
        vec2 off = -wEdge * bend / asp;
        vec3 g;
        g.r = texture(FrozenSampler, uvo + off * 1.7).r;
        g.g = texture(FrozenSampler, uvo + off * 1.0).g;
        g.b = texture(FrozenSampler, uvo + off * 0.35).b;

        // pressure: the pane takes on the crystal's colour as it bows
        g = mix(g, g * Energy.rgb * 1.7, 0.14 * rise);
        sceneL = mix(sceneL, luma(g), wAlpha);

        // the cracks: a thin bright core, energy glowing out of it, sparks at
        // the tips while they run. Once broken they become the shards' rims.
        float crackAmt = broken ? exp(-tau / 3.0) : 1.0;
        g = mix(g, vec3(1.0, 0.97, 1.0), wLine * 0.85 * crackAmt);
        g += Energy.rgb * Energy.w * wGlow * energy * 0.85;
        g += vec3(1.0, 0.92, 1.0) * wTip * 1.6;

        if (broken) {
            float lit = abs(wCos);
            g *= 0.50 + 0.50 * lit;
            if (wCos < 0.0) g *= 0.8;                       // the back of the glass
            float fres = pow(1.0 - lit, 3.0);
            g = mix(g, vec3(0.78, 0.82, 0.92) * 0.40, fres * 0.5);
            // a light up and to the left, close enough that the highlight
            // moves across a shard as a band rather than lighting it flat
            vec3 L = normalize(vec3(-0.35 - 0.5 * q.x, 0.55 - 0.5 * q.y, 0.76));
            vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
            float spec = pow(max(dot(normalize(wNormal), H), 0.0), 160.0) * Look.y;
            float rim = 1.0 - smoothstep(0.6 * k1080, 2.6 * k1080, wDist);
            vec3 rimCol = mix(vec3(1.0), Energy.rgb, 0.45);
            g += rimCol * rim * (0.30 + 1.4 * spec + 0.25 * flood);
            g += vec3(1.0) * spec * 0.55;
            g += Energy.rgb * flood * 0.22;                 // backlit by the flood
            g += vec3(1.0) * exp(-tau / 1.2) * 0.20 * smoothstep(0.0, 0.4, tau);
        }
        col = mix(world, g, wAlpha);
    }

    // the impact point itself: white-hot until the pane lets go
    if (!broken) {
        float core = exp(-r / 0.020) * (0.6 + 0.8 * energy);
        float halo = exp(-r / 0.10) * 0.35 * energy;
        col += vec3(1.0, 0.96, 1.0) * core * 1.4 + Energy.rgb * halo;
    }

    // ---- the impact frame: two tones, inverted, for a couple of ticks ---------
    float ifr = Look.x * (1.0 - smoothstep(max(Clock.w - 1.2, 0.0), Clock.w, t));
    if (ifr > 0.001) {
        // threshold at the frame's own mean, so it works on any scene
        float mean = 0.0;
        for (int y = 0; y < 4; ++y) {
            for (int x = 0; x < 4; ++x) {
                mean += luma(texture(FrozenSampler, (vec2(float(x), float(y)) + 0.5) / 4.0).rgb);
            }
        }
        mean /= 16.0;
        float ink = smoothstep(mean - 0.03, mean + 0.03, sceneL);
        vec3 imp = mix(vec3(1.0, 0.95, 1.0), vec3(0.03, 0.0, 0.06), ink);
        // the cracks cut through it in the opposite tone, the core blazes
        float cut = clamp(wLine * 1.4 + wTip, 0.0, 1.0);
        imp = mix(imp, mix(vec3(0.03, 0.0, 0.06), vec3(1.0, 0.95, 1.0), ink), cut);
        imp = mix(imp, vec3(1.0), clamp(exp(-r / 0.025), 0.0, 1.0));
        col = mix(col, imp, ifr);
    }

    // soft highlight rolloff while anything bright is on screen (gated, so the
    // last frames are an exact copy)
    vec3 soft = min(col, 0.85) + 0.15 * (1.0 - exp(-max(col - 0.85, 0.0) / 0.15));
    float gate = broken ? max(flood * 4.0, 1.0 - smoothstep(0.0, 6.0, tau)) : 1.0;
    col = mix(col, soft, clamp(gate, 0.0, 1.0) * endFade);

    // after the shards are gone and the flood has settled, nothing is left but
    // the live frame: blend the last few ticks back to an exact copy
    col = mix(live0.rgb, col, broken ? endFade : 1.0);
    fragColor = vec4(col, 1.0);
}
