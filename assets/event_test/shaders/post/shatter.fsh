#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter: the screen breaks like a pane of glass.
// event_test:shatter_<nnn>  (one variant per tick of a 480-tick window)
//
// Timed to 128 BPM (a beat is 9.375 ticks):
//
//   beat 1  t = 0       IMPACT. The frame freezes, a two-tone impact frame
//                       flashes, radial cracks race out from the impact point
//                       with energy glowing in them. The pane jolts.
//   beat 2  t = 9.375   Ring cracks race out, every piece slips and springs
//                       back, the energy pulses. Then the pane bows toward the
//                       viewer and trembles.
//   beat 3  t = 18.75   BREAK. Pieces are released outward from the impact over
//                       a few ticks and fly as rigid 3D bodies: toward the
//                       camera, outward, falling, tumbling. The frozen picture
//                       peels off them, leaving clear glass that refracts the
//                       live world. They leave by flying past the lens or
//                       falling out of frame; nothing fades out in place.
//   t = 72              An exact copy of the frame again (state "done").
//
// THE FREEZE. A persistent copy of the frame ("frozen") is refreshed by
// shatter_freeze until the impact; shatter_stamp, a persistent 1x1 state
// machine, makes the effect safe to add late and impossible to replay
// (shatter_clock.glsl).
//
// THE GLASS. A Voronoi diagram over a jittered log-polar lattice around the
// impact point. Cells joined by a crack that never opens form one rigid piece.
// shatter_lattice works out every piece's 3D pose (pivot + quaternion) for
// this frame at three moments across the shutter.
//
// DRAWING A PIXEL. The pane sits at depth 1 in front of a pinhole camera. For
// each piece that could be here, the pixel's view ray is intersected with the
// piece's plane, the hit is expressed in the piece's own frame and tested
// against the cell's ORIGINAL bisectors; the nearest hit along the ray wins.
// That is real perspective: tilted shards foreshorten, pieces pass in front of
// each other in depth. It is done for three shutter moments and averaged
// (motion blur); crack lines, rims, glints and glass edges come from the
// middle moment only.
//
// Stack order: post effects composite in the order they were added. The
// Incident adds this right after the letterbox slide, so cinebars' static
// `cine_hold` bars (added later) sit on top and stay clean.

#include <minecraft:globals.glsl>
#include <event_test:shatter_clock.glsl>
#include <event_test:shatter_common.glsl>

uniform sampler2D InSampler;       // the live frame (everything under this effect)
uniform sampler2D FrozenSampler;   // the frame held at the impact
uniform sampler2D StampSampler;    // this frame's state (1x1)
uniform sampler2D LatticeSampler;  // the pieces' poses this frame (shatter_lattice)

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
    // x = second crack (beat 2), y = break (beat 3), z = ticks for the frozen
    // picture to peel off a released piece, w = flood decay (ticks)
    vec4 Beats;
    // xy = impact point (uv, y up), z = sectors (radial cracks), w = ring growth
    vec4 Impact;
    // rgb = energy colour (the crystal), w = crack glow gain
    vec4 Energy;
    // x = impact frame strength, y = glint strength, z = chromatic split (px
    // at 1080p), w = light ray strength
    vec4 Look;
    // x = speed toward the camera, y = outward speed (world units/tick),
    // z = spin (rad/tick), w = gravity (world units/tick^2)
    vec4 Motion;
    // x = release stagger (ticks per screen height from the impact),
    // y = shutter (ticks), z = glass thickness (px at 1080p),
    // w = refraction strength
    vec4 Glass;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const int WIN_RINGS = 2;       // candidate window: rings -2..+2 once things move
const int WIN_SECT = 1;        // sectors -1..+1

float glowReach;

float reachMask(float rho) {
    return exp(-max(rho - glowReach, 0.0) / 0.07);
}

float luma(vec3 c) {
    return dot(c, vec3(0.299, 0.587, 0.114));
}

// ---- per-pixel context, set in main() before the shard search ---------------
vec2 gQ;            // pixel, aspect space, relative to the impact (pane jitter in)
vec2 gCoff;         // impact point minus screen centre, aspect space
vec2 gC;
vec2 gAsp;
float gK;           // px at 1080p -> px here
float gPxU;         // one pixel in screen-height units
float gEnergy;
float gF1;          // radial crack front
float gF2;          // ring crack front
float gM1;          // radial front still moving
float gM2;          // ring front still moving
float gEndGlass;    // last-ticks safety fade for any glass still on screen
bool gStill;
bool gBroken;      // the first piece has let go
int gJ0;
int gI0;
int gJ1;            // second window: where the SLOWEST pieces would come from
int gI1;

// ---- the hit: the nearest piece along the ray ---------------------------------
float hT;           // ray distance to the hit (1 = the pane at rest; 1e9 = none)
vec2 hO;            // hit point in the pane's original coordinates
vec3 hN;            // the piece's normal, facing the camera
float hC;           // |cos| of the piece's turn away from the pane at rest
float hImg;         // how much of the frozen picture is still on the piece
float hA;           // the piece's coverage (near-plane and end fades)
int hJ;
int hSec;
vec2 hS;

int wrapSector(int i) {
    return int(mod(float(i), sectors));
}

vec4 lat(int ic, int row, int k) {
    return texelFetch(LatticeSampler, ivec2(ic * LAT_SLOT + k, row), 0);
}

// The seed of cell (ring j, sector i), from the lattice. A ring that does not
// exist is a seed infinitely far away: never a neighbour, never a border.
vec2 seedLat(int j, int i) {
    if (j < 0 || j >= LAT_RINGS) return vec2(1.0e4);
    return unpackPair(lat(wrapSector(i), j, 0), SEED_RANGE);
}

// sign of the bisector test only (no sqrt, no divide): > 0 on s's side
float side(vec2 s, vec2 n, vec2 p) {
    return dot(0.5 * (s + n) - p, n - s);
}

// The pose of cell (jc, ic) at shutter moment smp: where its seed point is in
// 3D, its rotated axes, and the packed extras (texel 2).
void pose(int jc, int ic, int smp, vec2 s, out vec3 Ps, out vec3 ux, out vec3 uy, out vec4 t2) {
    int row = jc + LAT_RINGS * smp;
    t2 = lat(ic, row, 2);
    Ps = vec3((s + gCoff) / K_PROJ, 1.0)
       + vec3(unpackS2(lat(ic, row, 1), D_RANGE), unpackS16(t2.rg, DZ_RANGE));
    vec4 q = normalize(vec4(unpackS2(lat(ic, row, 3), 1.0), unpackS2(lat(ic, row, 4), 1.0)));
    ux = vec3(1.0 - 2.0 * (q.y * q.y + q.z * q.z), 2.0 * (q.x * q.y + q.w * q.z),
              2.0 * (q.x * q.z - q.w * q.y));
    uy = vec3(2.0 * (q.x * q.y - q.w * q.z), 1.0 - 2.0 * (q.x * q.x + q.z * q.z),
              2.0 * (q.y * q.z + q.w * q.x));
}

const bool USE_BOUND = true;   // (a test switches this off to prove the bound never culls a hit)

// Test one cell: hit its piece's plane with the view ray, map the hit into the
// cell's original frame, check the cell's bisectors.
void testCell(int jc, int ic, bool bound) {
    if (jc < 0 || jc >= LAT_RINGS - 1) return;     // ring 9+ is never on screen
    vec2 s = seedLat(jc, ic);
    vec2 qo = gQ;
    float th = 1.0;
    vec3 nrm = vec3(0.0, 0.0, -1.0);
    float cosv = 1.0;
    float img = 1.0;
    float alpha = 1.0;
    if (!gStill) {
        vec3 Ps;
        vec3 ux;
        vec3 uy;
        vec4 t2;
        pose(jc, ic, 0, s, Ps, ux, uy, t2);
        if (t2.a < 0.5 / 255.0) return;           // past the lens / off the map
        if (USE_BOUND && bound) {
            // Every point of the piece lies within R (world) of the seed
            // point, so on screen within K (R / Zn + |Pxy| (1/Zn - 1/Pz)) of
            // its image, Zn being the nearest depth any part of it can have.
            float R = t2.a * 2.0;
            float zn = Ps.z - R;
            if (zn > 0.02) {
                vec2 scr = K_PROJ * Ps.xy / Ps.z - gCoff;
                float lim = K_PROJ * (R / zn + length(Ps.xy) * (1.0 / zn - 1.0 / Ps.z));
                if (length(gQ - scr) > lim) return;
            }
        }
        vec3 n = cross(ux, uy);
        vec3 d = vec3((gQ + gCoff) / K_PROJ, 1.0);
        float den = dot(d, n);
        float dl = length(d);
        if (abs(den) < 0.04 * dl) return;         // edge-on
        th = dot(Ps, n) / den;
        if (th <= 0.05 || th >= hT) return;       // behind the lens, or not nearer
        vec3 L = d * th - Ps;
        qo = s + vec2(dot(L, ux), dot(L, uy)) * K_PROJ;
        nrm = -n * sign(den);
        // how far the piece has turned from the pane's own orientation (not
        // the view angle: off-centre the view ray is oblique even to a pane at
        // rest, and that must not shade or glint the unbroken glass)
        cosv = abs(n.z);
        img = t2.b;
        // a piece about to pass the lens thins out over its last stretch
        alpha = smoothstep(0.18, 0.32, Ps.z);
    } else if (th >= hT) {
        return;
    }

    // the pane only ever covered the screen
    vec2 uvo = gC + qo / gAsp;
    if (uvo.x < 0.0 || uvo.x > 1.0 || uvo.y < 0.0 || uvo.y > 1.0) return;
    // A crater cell (ring 0) has no inner neighbours, so its bisectors leave
    // it open on the far side of the impact point: a phantom wedge reaching
    // across the frame. Close it: a crater chip ends just past the centre.
    if (jc == 0 && (dot(qo, s) < -0.3 * dot(s, s) || dot(qo, qo) > 9.0 * dot(s, s))) return;
    for (int k = 0; k < 9; ++k) {
        if (k == 4) continue;
        if (side(s, seedLat(jc + k / 3 - 1, ic + k - (k / 3) * 3 - 1), qo) < 0.0) return;
    }

    hT = th;
    hO = qo;
    hN = nrm;
    hC = cosv;
    hImg = img;
    hA = alpha * gEndGlass;
    hJ = jc;
    hSec = ic;
    hS = s;
}

void search(bool glassGone) {
    hT = 1.0e9;
    hJ = -1;
    if (glassGone) return;
    // before the break nothing moves more than a few pixels
    int reach = gBroken ? WIN_RINGS : 1;
    for (int da = -WIN_RINGS; da <= WIN_RINGS; ++da) {
        if (da < -reach || da > reach) continue;
        for (int db = -WIN_SECT; db <= WIN_SECT; ++db) {
            testCell(gJ0 + da, wrapSector(gI0 + db), false);
        }
    }
    if (!gBroken) return;
    // Late in the flight the average pieces have gone and what is left on
    // screen is the slow ones, which come from further out than the average
    // guess says: search around a slow-piece guess too, when it differs.
    int ds = wrapSector(gI1) - wrapSector(gI0);
    if (abs(gJ1 - gJ0) > 1 || (ds != 0 && abs(ds) != int(sectors) - 1 && abs(ds) > 1)) {
        for (int da = -WIN_RINGS; da <= WIN_RINGS; ++da) {
            for (int db = -WIN_SECT; db <= WIN_SECT; ++db) {
                testCell(gJ1 + da, wrapSector(gI1 + db), false);
            }
        }
    }
    // The crater's chips (ring 0) let go first and fly longest, so they end
    // up far from where the average flight says (often several sectors off).
    // There are only `sectors` of them: test them all (the bound rejects most).
    for (int i = 0; i < LAT_SECTORS; ++i) {
        if (float(i) >= sectors) break;
        testCell(0, i, true);
    }
}

// Where the winner's hit point is on screen at shutter moment smp.
vec2 screenAt(int smp) {
    vec3 Ps;
    vec3 ux;
    vec3 uy;
    vec4 t2;
    pose(hJ, hSec, smp, hS, Ps, ux, uy, t2);
    vec2 l = (hO - hS) / K_PROJ;
    vec3 W = Ps + ux * l.x + uy * l.y;
    return K_PROJ * W.xy / max(W.z, 0.05) - gCoff;
}

// The shard's motion across the shutter, packed into one byte for the blur
// pass (shatter_blur.fsh): 5 bits of direction, 3 bits of length.
const float VEL_LEN[8] = float[8](0.0, 2.0, 4.0, 8.0, 13.0, 20.0, 30.0, 45.0);

float packVelocity(vec2 vpx) {
    float len = length(vpx);
    if (len < 1.0) return 0.0;
    int li = 1;
    for (int i = 1; i < 8; ++i) {
        if (len >= 0.5 * (VEL_LEN[i - 1] + VEL_LEN[i])) li = i;
    }
    float a = atan(vpx.y, vpx.x);
    float ai = mod(floor(a / TAU * 32.0 + 0.5), 32.0);
    return (ai * 8.0 + float(li)) / 255.0;
}

// ---- the middle moment's winner, and its edges ------------------------------
int wJ;
int wI;
vec2 wS;
vec2 wOrig;
vec2 wEdgeN;
float wDistU;       // to its nearest real crack, pane units
float wLine;        // revealed crack core
float wGlow;        // revealed crack glow
float wTip;         // crack tip spark

// One edge of the winning cell: is it a real crack, has its front got here,
// and what does it draw (core line, glow, tip spark)?
void edgeAcc(int da, int db, float scale) {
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
    float dpx = max(dd, 0.0) * scale / gPxU;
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

// The colour of the hit over the world behind it.
vec3 glassBase(vec3 world, vec2 uv, float rise) {
    if (hT > 1.0e8) return world;
    vec2 uvo = gC + hO / gAsp;
    vec3 pic = texture(FrozenSampler, uvo).rgb;
    // pressure: the pane takes on the crystal's colour as it bows
    pic = mix(pic, pic * Energy.rgb * 1.7, 0.14 * rise);
    // a tilted piece catches less of the light that lit the picture
    pic *= 0.55 + 0.45 * hC;
    vec3 g = pic;
    if (hImg < 0.999) {
        // clear glass: the live world, bent by the piece's tilt (red more
        // than blue), a hint of green in the body, and the room reflected at
        // grazing angles
        vec2 refr = hN.xy * Glass.w / gAsp;
        vec3 clear = vec3(texture(InSampler, uv + refr * 1.25).r,
                          texture(InSampler, uv + refr).g,
                          texture(InSampler, uv + refr * 0.75).b);
        float fres = 0.04 + 0.96 * pow(1.0 - hC, 5.0);
        clear = mix(clear * vec3(0.90, 0.97, 0.95), vec3(0.62, 0.66, 0.74), fres);
        g = mix(clear, pic, hImg);
    }
    return mix(world, g, hA);
}

void main() {
    vec2 pix = floor(texCoord * OutSize);
    vec2 uv = (pix + 0.5) / OutSize;
    vec4 live0 = texture(InSampler, uv);

    float state = sh_stamp_state(texture(StampSampler, vec2(0.5)));
    float t = sh_elapsed(Clock.x, Clock.y);
    if (state < 1.5 || state > 2.5 || t < 0.0 || t >= Clock.z) {
        fragColor = vec4(live0.rgb, 0.0);   // exact copy (no motion): before, after, or done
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
    float tau = t - BR;                     // ticks since the first piece let go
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
    vec2 cOff = (C - 0.5) * asp;

    // ---- which part of the lattice can be here? ------------------------------
    // Undo the AVERAGE flight (perspective about the screen centre, outward
    // push, fall) to find the cell this pixel most likely came from; the
    // search window covers the per-piece spread around it.
    // Two passes each: the release is staggered by distance from the impact,
    // so the first guess's radius sets the flight time for the second. Guess
    // 0 assumes an average piece, guess 1 the slowest kind (latest release,
    // 80% depth speed, 60% outward speed).
    vec2 paneG = q;
    float r0g = max(length(q), R0 * 1.05);
    vec2 paneS = q;
    float r0s = r0g;
    for (int it = 0; it < 2; ++it) {
        float tl = t - (BR + Glass.x * r0g + 0.45);
        float tp = (tl > 0.0) ? tl + POP * (1.0 - exp(-tl)) : 0.0;
        float zAvg = max(1.0 - Motion.x * tp, 0.10);
        float fall = (tl > 0.0) ? K_PROJ * 0.5 * Motion.w * tl * tl / zAvg : 0.0;
        paneG = (q + cOff + vec2(0.0, fall)) * zAvg - cOff;
        r0g = max(length(paneG) - K_PROJ * Motion.y * tp, R0 * 1.05);

        float tls = t - (BR + Glass.x * r0s + 0.9);
        float tps = (tls > 0.0) ? tls + POP * (1.0 - exp(-tls)) : 0.0;
        float zs = max(1.0 - 0.8 * Motion.x * tps, 0.10);
        float falls = (tls > 0.0) ? K_PROJ * 0.5 * Motion.w * tls * tls / zs : 0.0;
        paneS = (q + cOff + vec2(0.0, falls)) * zs - cOff;
        r0s = max(length(paneS) - 0.6 * K_PROJ * Motion.y * tps, R0 * 1.05);
    }

    gQ = q;
    gCoff = cOff;
    gC = C;
    gAsp = asp;
    gK = k1080;
    gPxU = pxU;
    gEnergy = energy;
    gEndGlass = 1.0 - smoothstep(Clock.z - 16.0, Clock.z - 4.0, t);
    // Nothing moves before beat 2, so until then a pixel's piece is simply the
    // cell it is in: no poses, no rays, a smaller window.
    gStill = t < B2;
    gBroken = broken;
    bool glassGone = t >= Clock.z - 4.0;
    gJ0 = int(floor(log(r0g / R0) / logG));
    gI0 = int(floor(atan(paneG.y, paneG.x) / TAU * sectors));
    gJ1 = int(floor(log(r0s / R0) / logG));
    gI1 = int(floor(atan(paneS.y, paneS.x) / TAU * sectors));

    // how far out the energy has crept along the cracks
    glowReach = broken ? 2.0 : 0.16 + 0.35 * (1.0 - exp(-t / 2.0))
              + ((t >= B2) ? 0.30 * (1.0 - exp(-(t - B2) / 2.0)) : 0.0) + 0.9 * rise;
    gF1 = frontAt(t, CRACK1);
    gF2 = (t >= B2) ? frontAt(t - B2, CRACK2) : 0.0;
    gM1 = 1.0 - smoothstep(CRACK1 * 0.8, CRACK1, t);
    gM2 = (t >= B2) ? 1.0 - smoothstep(CRACK2 * 0.8, CRACK2, t - B2) : 0.0;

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

    // ---- the search -------------------------------------------------------------
    search(glassGone);
    wJ = hJ;
    wI = hSec;
    wS = hS;
    wOrig = hO;
    float wT = hT;
    vec3 wN = hN;
    float wCos = hC;
    float wImg = hImg;
    float wAlpha = hA;
    if (wT > 1.0e8) wJ = -1;
    float scale = 1.0 / max(wT, 0.05);      // pane units -> screen, roughly

    wEdgeN = vec2(0.0, 1.0);
    wDistU = 1.0e9;
    wLine = 0.0;
    wGlow = 0.0;
    wTip = 0.0;
    if (wJ >= 0) {
        for (int k = 0; k < 9; ++k) {
            if (k == 4) continue;
            edgeAcc(k / 3 - 1, k - (k / 3) * 3 - 1, scale);
        }
    }
    float wDist = wDistU * scale / pxU;      // px to the nearest real crack

    vec3 base = glassBase(world, uv, rise);
    float sceneL = luma(base);
    // the bevel refracts: near the border the edge bends the picture inward,
    // red more than blue (only while the picture is still on the glass)
    if (wJ >= 0 && wImg > 0.01) {
        float bev = 1.0 - smoothstep(0.0, 7.0 * k1080, wDist);
        vec2 off = -wEdgeN * bev * (broken ? 5.0 : 2.0) * k1080 * pxU / asp;
        vec2 uvo = C + wOrig / asp;
        vec3 disp = vec3(texture(FrozenSampler, uvo + off * 1.7).r,
                         texture(FrozenSampler, uvo + off).g,
                         texture(FrozenSampler, uvo + off * 0.35).b);
        disp = mix(disp, disp * Energy.rgb * 1.7, 0.14 * rise) * (0.55 + 0.45 * wCos);
        base = mix(base, disp, bev * wImg * wAlpha);
    }
    vec3 col = base;

    // the shard's screen motion across the shutter, for the blur pass
    float vel = 0.0;
    if (wJ >= 0 && broken && wAlpha > 0.05) {
        vec2 v = (screenAt(1) - screenAt(2)) / pxU;
        // Only what the shard carries moves with it: its picture smears, but
        // the world seen through clear glass does not (only the edges and
        // the reflection travel), so a peeled piece barely blurs.
        float carried = 0.15 + 0.85 * wImg;
        vel = packVelocity(v * min(wAlpha * 1.5, 1.0) * carried);
    }

    // ---- what only the middle moment draws -------------------------------------
    if (wJ >= 0) {
        // the cracks: a thin bright core, energy glowing out of it, sparks at
        // the tips. They stay with the picture as it peels off.
        float crackAmt = broken ? wImg * wImg : 1.0;
        col = mix(col, vec3(1.0, 0.97, 1.0), wLine * 0.85 * crackAmt * wAlpha);
        col += (Energy.rgb * Energy.w * wGlow * energy * 0.85 + vec3(1.0, 0.92, 1.0) * wTip * 1.6)
             * wAlpha;

        if (!gStill) {
            // light up and to the left, close enough that a highlight moves
            // across a piece as a band rather than lighting it flat
            vec3 Ld = normalize(vec3(-0.35 - 0.5 * q.x, 0.55 - 0.5 * q.y, -0.76));
            vec3 V = -normalize(vec3((q + cOff) / K_PROJ, 1.0));
            float sinT = sqrt(max(1.0 - wCos * wCos, 0.0));
            // only a piece that has started to turn can catch the light: a
            // face-on pane never glints (that was a blob on the unbroken glass)
            float turned = smoothstep(0.02, 0.15, sinT);
            float spec = pow(max(dot(wN, normalize(Ld + V)), 0.0), 160.0) * Look.y * turned;
            float lit = max(dot(wN, Ld), 0.0);
            // an edge is bright where it faces the light, dim elsewhere: a
            // uniform outline reads as a wireframe, not as glass
            vec2 l2 = normalize(vec2(-0.35, 0.55));
            float facing = pow(max(dot(wEdgeN, l2), 0.0), 2.0);
            // the glass has a thickness: a tilted piece shows its edge as a
            // faintly green band along its border, as wide as the tilt allows
            float band = Glass.z * k1080 * sinT * scale;
            float edge = (1.0 - smoothstep(band * 0.55, band, wDist)) * step(0.7, band)
                       * (broken ? 1.0 : 0.0);
            vec3 edgeCol = vec3(0.62, 0.90, 0.82) * (0.25 + 0.6 * lit + 0.9 * facing + 2.0 * spec);
            col = mix(col, edgeCol, edge * 0.75 * wAlpha);
            float rim = 1.0 - smoothstep(0.5 * k1080, 1.8 * k1080, wDist);
            col += mix(vec3(1.0), Energy.rgb, 0.45) * rim
                 * (0.06 + 0.75 * facing + 1.2 * spec + 0.25 * flood)
                 * wAlpha * (broken ? 1.0 : 0.0);
            col += vec3(1.0) * spec * 0.6 * wAlpha;
        }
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

    // nothing is left at the end but the live frame: blend the last ticks back
    // to an exact copy
    col = mix(live0.rgb, col, broken ? endFade : 1.0);
    fragColor = vec4(col, vel * endFade > 0.0 ? vel : 0.0);
}
