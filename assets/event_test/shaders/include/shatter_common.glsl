#ifndef SHATTER_COMMON_GLSL
#define SHATTER_COMMON_GLSL

// Shared by shatter_lattice (which moves the pieces) and shatter (which draws
// them): the lattice, the crack rules, the motion curves and the RGBA8 packing
// that carries one pass's numbers to the other.

const float TAU = 6.28318530718;
const float R0 = 0.022;        // innermost ring radius (screen heights): the crater
const float REACH = 1.30;      // the crack fronts stop past the frame corner
const float CRACK1 = 3.6;      // ticks the radial cracks take to cross the frame
const float CRACK2 = 3.0;      // ticks the ring cracks take (from beat 2)
const float LURCH_PX = 4.0;    // per-piece slip at beat 2 (px at 1080p)
const float POP = 0.9;         // extra ticks of travel in the first instant of the break
const float RING_P = 0.5;      // share of ring cracks (outside the crater) that open

// The lattice texture (written by shatter_lattice, read by shatter): one slot
// of LAT_SLOT texels per cell, x = sector. Rows are ring + LAT_RINGS * sample:
// the pieces are worked out at LAT_TIMES moments across the shutter, for the
// motion blur. Rings 9+ start beyond the frame corner and are never drawn
// (ring 9 is still there as the neighbour that closes ring 8).
//
//   k = 0  the cell's seed (static, pane units)              [-6, 6]
//   k = 1  the seed point's 3D displacement x, y (world)     [-8, 8]
//   k = 2  displacement z (16 bit) | frozen picture left (8) | reach (8):
//          how far the piece extends from this point, world units / 2,
//          rounded up; 0 = gone (past the lens, off the map)
//   k = 3  orientation quaternion x, y
//   k = 4  orientation quaternion z, w
const int LAT_SLOT = 5;
const int LAT_RINGS = 10;
const int LAT_TIMES = 3;
const int LAT_SECTORS = 32;
const float SEED_RANGE = 6.0;  // seeds are packed in [-6, 6] (16 bit: ~0.2 px)
const float PC_RANGE = 6.0;
const float D_RANGE = 8.0;
const float DZ_RANGE = 4.0;

// The pane sits at depth 1 in front of a pinhole camera and fills the frame
// exactly: a point (X, Y, Z) lands at K_PROJ * (X, Y) / Z screen heights from
// the centre. 0.5 / tan(35 deg): a 70 degree vertical field of view, the
// game's default.
const float K_PROJ = 0.7142857;

// Shutter samples for the motion blur: offsets in units of the shutter length.
float sampleOffset(int s) {
    return (s == 1) ? 0.5 : ((s == 2) ? -0.5 : 0.0);
}

float sectors;                 // set by each pass's main()
float logG;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec4 hash42(vec2 p) {
    vec4 p4 = fract(vec4(p.xyxy) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
    p4 += dot(p4, p4.wzxy + 33.33);
    return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

// Seed of lattice cell (ring j, sector ii), relative to the impact point, in
// aspect-corrected screen-height units. ii must already be wrapped to [0, N).
// The sector jitter `hs` is shared by every ring, which keeps the radial
// cracks running as long, nearly straight lines out from the impact.
vec2 seedAt(float j, float ii) {
    float hs = hash11(ii * 7.31 + 1.7);
    vec2 h = hash22(vec2(j * 3.17 + 5.3, ii * 1.91 + 2.1));
    float ang = (ii + 0.5 + 0.34 * (hs - 0.5) + 0.30 * (h.x - 0.5)) * TAU / sectors;
    float rad = R0 * exp((j + 0.5 + 0.85 * (h.y - 0.5)) * logG);
    return rad * vec2(cos(ang), sin(ang));
}

// Does the ring crack between rings m-1 and m of wedge ii open? The crater's
// rings always do (at beat 1), every 4th ring does (that caps a piece at four
// cells), and about half of the rest do (at beat 2).
bool ringCracks(float m, float ii) {
    if (m <= 2.0 || mod(m, 4.0) < 0.5) return true;
    return hash12(vec2(m * 2.0 - 0.7, ii * 2.0 + 0.7)) < RING_P;
}

// Crack fronts: fast out of the impact, easing as they reach the edges.
float frontAt(float x, float dur) {
    float u = clamp(x / dur, 0.0, 1.0);
    return REACH * (1.0 - (1.0 - u) * (1.0 - u));
}

// The tick at which a front reaches radius r (inverse of frontAt).
float frontTime(float r, float dur) {
    return dur * (1.0 - sqrt(max(1.0 - r / REACH, 0.0)));
}

// A damped spring from 0 to 1: the slip overshoots and settles (a clunk).
float spring(float x) {
    return (x <= 0.0) ? 0.0 : 1.0 - exp(-x / 0.9) * cos(x * 2.4);
}

// ---- RGBA8 packing: two 16-bit numbers per texel -----------------------------
vec2 pack16(float v) {
    float n = floor(clamp(v, 0.0, 1.0) * 65535.0 + 0.5);
    float hi = floor(n / 256.0);
    return vec2(hi, n - hi * 256.0) / 255.0;
}

float unpack16(vec2 b) {
    vec2 by = floor(b * 255.0 + 0.5);
    return (by.x * 256.0 + by.y) / 65535.0;
}

vec4 packPair(vec2 v, float range) {
    vec2 u = v / (2.0 * range) + 0.5;
    return vec4(pack16(u.x), pack16(u.y));
}

vec2 unpackPair(vec4 t, float range) {
    return (vec2(unpack16(t.rg), unpack16(t.ba)) - 0.5) * 2.0 * range;
}

// Signed 16-bit, exact at zero: a piece at rest must map a pixel back onto
// itself exactly, or the unbroken pane would shimmer at the cracks.
vec2 packS16(float v, float range) {
    float n = clamp(floor(v / range * 32767.0 + 0.5), -32767.0, 32767.0) + 32767.0;
    float hi = floor(n / 256.0);
    return vec2(hi, n - hi * 256.0) / 255.0;
}

float unpackS16(vec2 b, float range) {
    vec2 by = floor(b * 255.0 + 0.5);
    return (by.x * 256.0 + by.y - 32767.0) / 32767.0 * range;
}

vec4 packS2(vec2 v, float range) {
    return vec4(packS16(v.x, range), packS16(v.y, range));
}

vec2 unpackS2(vec4 t, float range) {
    return vec2(unpackS16(t.rg, range), unpackS16(t.ba, range));
}

// ---- quaternions ---------------------------------------------------------------
vec4 quatAxisAngle(vec3 axis, float a) {
    return vec4(axis * sin(0.5 * a), cos(0.5 * a));
}

vec4 quatMul(vec4 a, vec4 b) {
    return vec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}

vec3 quatRot(vec4 q, vec3 v) {
    vec3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

#endif
