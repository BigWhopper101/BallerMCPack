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
const float MAP = 112.0, MAP_WIDE = 2.3;            // shadow picture of a crack: pixels, and half its width one block away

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
// what the edges of the crack let through towards a direction: a jagged gap
// with splinters of stone standing in it. w = softness of an edge
float gap(Crack c, vec3 d, float w) {
    float o = dot(d, c.outward);
    if (o < 0.05) {
        return 0.0;
    }
    vec2 q = vec2(dot(d, c.along), d.y) / o;             // on a plane one block in front of the crack
    float step1 = floor(q.y * 5.0 + c.seed);
    float left = 1.55 + 0.9 * (hash1(vec3(step1, c.seed, 1.0)) - 0.5), right = 1.45 + 0.9 * (hash1(vec3(step1, c.seed, 2.0)) - 0.5);
    float m = smoothstep(-w, w, q.x + left) * smoothstep(-w, w, right - q.x);
    for (int i = 0; i < 3; i++) {
        vec3 h = hash3(vec3(float(i), c.seed, 4.0));
        float lean = (h.x - 0.5) * 1.1, mid = (float(i) - 1.0) * 0.85 + (h.y - 0.5) * 0.4;
        float wide = 0.05 + 0.11 * h.z + 0.05 * (hash1(vec3(floor(q.y * 3.0), float(i), c.seed)) - 0.5);
        m *= smoothstep(-w, w, abs(q.x - mid - lean * q.y) - wide) * 0.93 + 0.07;
    }
    return m;
}
// Light from p towards d through the blocks: what is left of it after len, and
// where something solid stopped it. Empty space is crossed in jumps: every
// empty block knows how far the next thing is.
float trace(vec3 p, vec3 d, float len, int most, out float stop) {
    vec3 ro = p - LAB_LO;
    vec3 inv = 1.0 / (abs(d) + 1e-7) * mix(vec3(-1.0), vec3(1.0), greaterThanEqual(d, vec3(0.0)));
    ivec3 c = ivec3(floor(ro)), st = ivec3(sign(inv));
    vec3 up = max(vec3(st), 0.0);
    float t = 0.0, tr = 1.0;
    int axis = 1;
    stop = len;
    for (int i = 0; i < most && t < len; i++) {
        int jump = 1;
        if (all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, LAB_SIZE))) {
            ivec2 at = ivec2(c.y * LAB_SIZE.x + c.x, c.z);
            vec3 k = texelFetch(LabSampler, at, 0).rgb * 255.0;
            if (k.r < 30.0) {
                jump = int(k.b + 0.5);
            } else if (k.r < 90.0) {
                vec3 b = floor(texelFetch(LabSampler, at + ivec2(0, LAB_SIZE.z), 0).rgb * 255.0 + 0.5);
                vec3 lo = vec3(floor(b.r / 16.0), mod(b.r, 16.0), floor(b.g / 16.0)) / 15.0;
                vec3 hi = vec3(mod(b.g, 16.0), floor(b.b / 16.0), mod(b.b, 16.0)) / 15.0;
                vec3 x = (vec3(c) + lo - ro) * inv, y = (vec3(c) + hi - ro) * inv;
                vec3 mn = min(x, y), mx = max(x, y);
                float t0 = max(mn.x, max(mn.y, mn.z)), t1 = min(mx.x, min(mx.y, mx.z));
                if (t1 > max(t0, 0.0) + 1e-4 && t0 < len) {
                    stop = max(t0, 0.0);
                    return tr;
                }
            } else if (k.r > 150.0 || k.g > labA.w) {
                vec3 f = ro + d * t - vec3(c);
                vec2 u = axis == 0 ? f.zy : axis == 1 ? f.xz : f.xy;
                vec2 e = min(u, 1.0 - u) * 16.0;
                bool rim = min(e.x, e.y) < 1.0;
                tr *= k.r > 150.0 ? (rim ? 0.45 : 0.85) : (rim ? 0.02 : 0.30);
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
    return tr;
}
float reach(vec3 p, vec3 q, int most) {
    float len = length(q - p), stop;
    float tr = trace(p, (q - p) / len, len, most, stop);
    return stop < len ? 0.0 : tr;
}
// a distance as a colour value: 2.5 % a step
float farOf(float dist) { return clamp(log2(max(dist, 0.1) * 10.0) / 9.5, 0.0, 1.0); }
// inside the lab or the pit it stands around
float inLab(vec3 P) {
    vec3 lo = LAB_LO, hi = LAB_LO + vec3(LAB_SIZE);
    bool room = all(greaterThan(P, lo)) && all(lessThan(P, hi));
    return room || length(P.xz) < 10.6 && P.y > -30.0 && P.y < 9.0 ? 1.0 : 0.0;
}
#endif
