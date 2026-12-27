#ifndef EVENT_TEST_LAB_GLSL
#define EVENT_TEST_LAB_GLSL
// LAB: the crystal is cracked and turns behind the black glass. Its light comes
// out of the cracks and throws the shadow of every pane and machine through the
// room. The blocks come from lab.png (gen_lab.py), so what is off the screen
// throws a shadow too.
// cue 0 = the lamps die (value: percent left), 1 = back to normal (value:
// ticks), 2 = where the crystal points (value: 512 = a full turn), 3 = how fast
// it turns (value: degrees a second * 4), 4 5 6 = a crack opens (value: how
// strong, 100), 7 = the glass gives way (value * 4 = ticks until all of it has).
// The vertex shader (lab.vsh) turns the cues into the values below.
// It never runs together with LIGHT: they share cues 0..7.
#include <event_test:crack_data.glsl>
layout(location = 5) flat in vec4 crackPos[3];
layout(location = 8) flat in vec4 labA;             // on, lamps left, angle, how much glass is gone
layout(location = 11) flat in vec3 opened;
uniform sampler2D LabSampler;
const ivec3 LAB_SIZE = ivec3(44, 11, 45);
const vec3 LAB_LO = vec3(-22.5, -10.5, -22.5);      // P of the picture's first corner
const vec3 RAY = vec3(1.0, 0.93, 0.98);             // pale: a lamp behind stone, not neon
const float MAP = 112.0, MAP_WIDE = 2.3;            // what a crack sees, as a picture for the dust: pixels, and half its width one block away

const vec2 SMALL = vec2(1280.0, 720.0), DUST = vec2(480.0, 270.0);     // the two parts of the picture lab_rays.fsh draws, dust on top

// how soft the shadows are: things in the room (a block of distance widens the edge by
// this much), the rim of the crack, the splinters in it (both on a plane one block away)
const float SOFT = 0.006, RIM = 0.045, SPLINTER = 0.025;

struct Crack { vec3 at; vec3 outward; vec3 along; float power; float seed; };
Crack crackAt(int i) {
    Crack c;
    c.at = crackPos[i].xyz;
    c.power = crackPos[i].w;
    c.outward = normalize(vec3(c.at.x, 0.0, c.at.z));
    c.along = vec3(-c.outward.z, 0.0, c.outward.x);
    c.seed = float(i) * 7.0 + 3.0;
    return c;
}
// a number 0..1 that wanders with x, without steps
float wander(float x, float a, float b) {
    float i = floor(x), f = x - i;
    return mix(hash1(vec3(i, a, b)), hash1(vec3(i + 1.0, a, b)), f * f * (3.0 - 2.0 * f));
}
// what the edges of the crack let through towards a direction: a jagged gap
// with splinters of stone standing in it. They are right at the light, so what
// they throw has the softest edges of all. least = never sharper than this (a pixel)
float gap(Crack c, vec3 d, float least) {
    float o = dot(d, c.outward);
    if (o < 0.05) {
        return 0.0;
    }
    vec2 q = vec2(dot(d, c.along), d.y) / o;             // on a plane one block in front of the crack
    float left = 1.55 + 0.9 * (wander(q.y * 5.0 + c.seed, c.seed, 1.0) - 0.5), right = 1.45 + 0.9 * (wander(q.y * 5.0 + c.seed, c.seed, 2.0) - 0.5);
    float rim = max(RIM, least), thin = max(SPLINTER, least);
    float m = smoothstep(-rim, rim, q.x + left) * smoothstep(-rim, rim, right - q.x);
    for (int i = 0; i < 3; i++) {
        vec3 h = hash3(vec3(float(i), c.seed, 4.0));
        float lean = (h.x - 0.5) * 1.1, mid = (float(i) - 1.0) * 0.85 + (h.y - 0.5) * 0.4;
        float wide = 0.05 + 0.11 * h.z + 0.05 * (wander(q.y * 3.0, float(i), c.seed) - 0.5);
        m *= smoothstep(-thin, thin, abs(q.x - mid - lean * q.y) - wide) * 0.93 + 0.07;
    }
    return m;
}
// a pane or a wall that is there now
bool stands(ivec3 c) {
    vec2 k = texelFetch(LabSampler, ivec2(c.y * LAB_SIZE.x + c.x, c.z), 0).rg * 255.0;
    return k.r > 30.0 && (k.r < 90.0 || k.r > 150.0 || k.g > labA.w);
}
// Light from p towards d through the blocks: what is left of it after len, and
// where something solid stopped it. Empty space is crossed in jumps: every
// empty block knows how far a ray in this direction can go at once.
// soft > 0: a block takes all the light only from rays that pass deep enough
// under its edge: near + soft * (distance from p). Sharp where a thing stands on
// the floor, wider further off, and never a staircase. The edges between two
// blocks of one wall do not count (gen_lab.py marks the free ones).
float trace(vec3 p, vec3 d, float len, int most, float near, float soft, out float stop) {
    vec3 ro = p - LAB_LO;
    vec3 inv = 1.0 / (abs(d) + 1e-7) * mix(vec3(-1.0), vec3(1.0), greaterThanEqual(d, vec3(0.0)));
    ivec3 c = ivec3(floor(ro)), st = ivec3(sign(inv));
    vec3 up = max(vec3(st), 0.0), ad = abs(d);
    // seen along the ray a box has two outer edges along each axis: their bits, and how far the axis is foreshortened
    ivec3 s1 = ivec3(up);
    ivec3 bitA = ivec3(0, 4, 8) + s1.zxy + 2 * (1 - s1.yzx), bitB = ivec3(0, 4, 8) + (1 - s1.zxy) + 2 * s1.yzx;
    int upRow = st.y > 0 ? 2 * LAB_SIZE.z : 0;
    vec3 side = 1.0 / sqrt(max(1.0 - d * d, 1e-6));
    float t = 0.0, tr = 1.0, dark = 0.0;
    int axis = 1;
    stop = len;
    for (int i = 0; i < most && t < len; i++) {
        int jump = 1;
        if (all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, LAB_SIZE))) {
            ivec2 at = ivec2(c.y * LAB_SIZE.x + c.x, c.z);
            vec3 k = texelFetch(LabSampler, at + ivec2(0, upRow), 0).rgb * 255.0;
            if (k.r < 30.0) {
                int j = int((st.z > 0 ? k.b : k.g) + 0.5);
                jump = st.x > 0 ? j >> 4 : j & 15;
            } else if (k.r < 90.0) {
                vec3 b = floor(texelFetch(LabSampler, at + ivec2(0, LAB_SIZE.z), 0).rgb * 255.0 + 0.5);
                vec3 lo = vec3(floor(b.r / 16.0), mod(b.r, 16.0), floor(b.g / 16.0)) / 15.0;
                vec3 hi = vec3(mod(b.g, 16.0), floor(b.b / 16.0), mod(b.b, 16.0)) / 15.0;
                vec3 o = ro - vec3(c), x = (lo - o) * inv, y = (hi - o) * inv;
                vec3 mn = min(x, y), mx = max(x, y);
                float t0 = max(mn.x, max(mn.y, mn.z)), t1 = min(mx.x, min(mx.y, mx.z));
                if (t1 > max(t0, 0.0) + 1e-4 && t0 < len) {
                    if (soft <= 0.0) {
                        stop = max(t0, 0.0);
                        return tr;
                    }
                    int free = int(k.g + 0.5) + int(k.b + 0.5) * 256;
                    vec3 h = (hi - lo) * 0.5, m = cross(o - (lo + hi) * 0.5, d), a = h.yzx * ad.zxy + h.zxy * ad.yzx;
                    vec3 e = min((a - m) * side + vec3(((ivec3(free) >> bitA) & 1) ^ 1) * 9.0,
                                 (a + m) * side + vec3(((ivec3(free) >> bitB) & 1) ^ 1) * 9.0);
                    dark += clamp(min(e.x, min(e.y, e.z)) / (near + soft * max(t0, 0.0)), 0.0, 1.0);
                    if (dark > 0.99) {
                        stop = max(t0, 0.0);
                        return 0.0;
                    }
                }
            } else if (k.r > 150.0 || k.g > labA.w) {
                vec3 f = ro + d * t - vec3(c);
                vec2 u = axis == 0 ? f.zy : axis == 1 ? f.xz : f.xy;
                vec2 e = min(u, 1.0 - u) * 16.0;
                float w = clamp((near + soft * t) * 8.0, 0.02, 8.0), rim = (1.0 - smoothstep(1.0 - w, 1.0 + w, min(e.x, e.y))) * min(1.0, 1.2 / w);
                float left = k.r > 150.0 ? mix(0.85, 0.45, rim) : mix(0.30, 0.02, rim);
                if (soft > 0.0) {
                    // the outer edges of a pane, where the neighbours round them are gone
                    vec3 m = cross(ro - vec3(c) - 0.5, d), a = 0.5 * (ad.zxy + ad.yzx), eA = (a - m) * side, eB = (a + m) * side;
                    float wide = near + soft * t, part = 1.0;
                    for (int n = 0; n < 6; n++) {
                        int n0 = n % 3, n1 = (n0 + 1) % 3, n2 = (n0 + 2) % 3, way = n < 3 ? 1 : -1;
                        float e1 = max(n < 3 ? eA[n0] : eB[n0], 0.0) / wide;
                        if (e1 < part) {
                            ivec3 q1 = c, q2 = c;
                            q1[n1] += st[n2] * way;
                            q2[n2] -= st[n1] * way;
                            if (!stands(q1) && !stands(q2) && !stands(q1 + q2 - c)) {
                                part = e1;
                            }
                        }
                    }
                    left = mix(1.0, left, part);
                }
                tr *= left;
                if (tr < 0.01) {
                    stop = t;
                    return 0.0;
                }
            }
        }
        // out of the cube of empty blocks around this one
        vec3 out3 = (vec3(c) + up + vec3(st * (jump - 1)) - ro) * inv;
        axis = out3.x < out3.y && out3.x < out3.z ? 0 : out3.y < out3.z ? 1 : 2;
        t = out3[axis];
        ivec3 n = ivec3(floor(ro + d * t));
        n[axis] = c[axis] + st[axis] * jump;
        c = jump == 1 ? c + ivec3(axis == 0, axis == 1, axis == 2) * st : n;
    }
    return tr * (1.0 - dark);
}
// px = how wide a pixel is where p is
float reach(vec3 p, vec3 q, int most, float px) {
    float len = length(q - p), stop;
    return trace(p, (q - p) / len, len, most, px, SOFT, stop);
}
// which plane a small pixel lies on (lab_rays.fsh): where it cuts its axis, 4 blocks
// are the whole range, 1/2048 block a step
vec3 planeOf(vec3 P) { return fract(P / 4.0 + 8.0) * 8192.0; }
// inside the lab or the pit it stands around
float inLab(vec3 P) {
    vec3 lo = LAB_LO, hi = LAB_LO + vec3(LAB_SIZE);
    bool room = all(greaterThan(P, lo)) && all(lessThan(P, hi));
    return room || length(P.xz) < 10.6 && P.y > -30.0 && P.y < 9.0 ? 1.0 : 0.0;
}
#endif
