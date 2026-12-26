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
// It never runs together with LIGHT: they share cues 0..7.
uniform sampler2D LabSampler;
const ivec3 LAB_SIZE = ivec3(44, 11, 45);
const vec3 LAB_LO = vec3(-22.5, -10.5, -22.5);      // P of the picture's first corner
const int CRACKS = 3;
const vec3 RAY = vec3(1.0, 0.93, 0.98);             // pale: a lamp behind stone, not neon

float labOn() {
    vec2 a = cue(0), b = cue(1);
    if (a.x < 0.0) {
        return 0.0;
    }
    return b.x > 0.0 ? 1.0 - ease(b.x / max(b.y, 1.0)) : 1.0;
}
// the lamps stutter twice and are gone
float lampsLeft() {
    vec2 a = cue(0);
    float t = a.x, low = a.y / 100.0;
    float f = t < 3.0 ? 0.35 : t < 6.0 ? 0.9 : t < 8.0 ? 0.2 : t < 13.0 ? 0.7 : mix(0.45, 0.0, ease((t - 13.0) / 12.0));
    return mix(low, 1.0, t < 0.0 ? 1.0 : f);
}
float turned() { return cue(2).y / 512.0 * 6.2831853 - cue(3).y / 4.0 / 20.0 * 0.01745329 * cue(2).x; }

struct Crack { vec3 at; vec3 outward; vec3 along; float power; float seed; };
Crack crackAt(int i) {
    Crack c;
    vec2 q = cue(4 + i);
    // opening is a jerk: almost all at once, then it settles
    float x = max(q.x, 0.0);
    float open = q.x < 0.0 ? 0.0 : 1.0 - exp(-x / 2.2) * cos(x * 0.55);
    float a = (i == 0 ? 3.50 : i == 1 ? 1.15 : 5.35) + turned();
    float h = i == 0 ? -4.9 : i == 1 ? -3.6 : -6.0;
    // it broke loose, so it no longer turns dead straight: the cracks rise and sink once a turn
    h += 0.40 * sin(a + float(i) * 1.7);
    c.outward = vec3(cos(a), 0.0, sin(a));
    c.along = vec3(-sin(a), 0.0, cos(a));
    c.at = vec3(0.0, h, 0.0) + c.outward * 5.7;
    c.seed = float(i) * 7.0 + 3.0;
    c.power = open * q.y / 100.0 * (0.94 + 0.06 * sin(now() * 1.1 + c.seed) * sin(now() * 0.37));
    return c;
}
// the crack as you see it, painted on the stone: a jagged slit in big pixels,
// with a thinner one branching off. P = a point on the crystal
float slit(Crack c, vec3 P) {
    float r = length(P.xz);
    if (dot(P, c.outward) < 0.0) {
        return 0.0;
    }
    vec2 u = vec2(asin(clamp(dot(P, c.along) / max(r, 0.1), -1.0, 1.0)) * r, P.y - c.at.y);
    u = floor(u * 8.0) / 8.0 + 0.0625;
    float seg = floor(u.y * 1.6), f = u.y * 1.6 - seg;
    float line = mix(hash1(vec3(seg, c.seed, 7.0)), hash1(vec3(seg + 1.0, c.seed, 7.0)), f) - 0.5;
    float wide = 0.24 * (1.0 - abs(u.y) / 2.6) * (0.55 + 0.9 * hash1(vec3(u.y * 8.0, c.seed, 8.0)));
    float a = abs(u.y) < 2.6 && abs(u.x - line * 1.1) < wide ? 1.0 : 0.0;
    float side = c.seed > 9.0 ? 1.0 : -1.0, v = u.y - 0.5 + 0.7 * u.x * side;
    float b = u.x * side > 0.0 && u.x * side < 1.7 && abs(v + 0.35 * (hash1(vec3(floor(u.x * 3.0), c.seed, 9.0)) - 0.5)) < 0.13 - 0.05 * u.x * side ? 0.6 : 0.0;
    return max(a, b);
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
// how much light gets from p (relative to the anchor) to q through the blocks
float reach(vec3 p, vec3 q, int most) {
    vec3 ro = p - LAB_LO, d = q - p;
    float len = length(d);
    d /= len;
    vec3 inv = 1.0 / (abs(d) + 1e-7) * mix(vec3(-1.0), vec3(1.0), greaterThanEqual(d, vec3(0.0)));
    ivec3 c = ivec3(floor(ro)), st = ivec3(sign(inv));
    vec3 tm = (vec3(c) + max(vec3(st), 0.0) - ro) * inv, td = abs(inv);
    float t = 0.0, tr = 1.0;
    vec2 gone = cue(7);
    float broken = gone.x < 0.0 ? -1.0 : gone.x / max(gone.y * 4.0, 1.0) * 250.0;
    int axis = 1;
    for (int i = 0; i < most && t < len; i++) {
        if (all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, LAB_SIZE))) {
            ivec2 at = ivec2(c.y * LAB_SIZE.x + c.x, c.z);
            vec2 k = texelFetch(LabSampler, at, 0).rg * 255.0;
            if (k.r > 150.0 || k.r > 90.0 && k.g > broken) {
                vec3 f = ro + d * t - vec3(c);
                vec2 u = axis == 0 ? f.zy : axis == 1 ? f.xz : f.xy;
                vec2 e = min(u, 1.0 - u) * 16.0;
                bool rim = min(e.x, e.y) < 1.0;
                tr *= k.r > 150.0 ? (rim ? 0.45 : 0.85) : (rim ? 0.02 : 0.30);
            } else if (k.r > 30.0 && k.r < 90.0) {
                vec3 b = floor(texelFetch(LabSampler, at + ivec2(0, LAB_SIZE.z), 0).rgb * 255.0 + 0.5);
                vec3 lo = vec3(floor(b.r / 16.0), mod(b.r, 16.0), floor(b.g / 16.0)) / 15.0;
                vec3 hi = vec3(mod(b.g, 16.0), floor(b.b / 16.0), mod(b.b, 16.0)) / 15.0;
                vec3 x = (vec3(c) + lo - ro) * inv, y = (vec3(c) + hi - ro) * inv;
                vec3 mn = min(x, y), mx = max(x, y);
                float t0 = max(mn.x, max(mn.y, mn.z)), t1 = min(mx.x, min(mx.y, mx.z));
                if (t1 > max(t0, 0.0) + 1e-4 && t0 < len) {
                    return 0.0;
                }
            }
            if (tr < 0.01) {
                return 0.0;
            }
        }
        if (tm.x < tm.y && tm.x < tm.z) { c.x += st.x; t = tm.x; tm.x += td.x; axis = 0; }
        else if (tm.y < tm.z) { c.y += st.y; t = tm.y; tm.y += td.y; axis = 1; }
        else { c.z += st.z; t = tm.z; tm.z += td.z; axis = 2; }
    }
    return tr;
}
// inside the lab or the pit it stands around
float inLab(vec3 P) {
    vec3 lo = LAB_LO, hi = LAB_LO + vec3(LAB_SIZE);
    bool room = all(greaterThan(P, lo)) && all(lessThan(P, hi));
    return room || length(P.xz) < 10.6 && P.y > -30.0 && P.y < 9.0 ? 1.0 : 0.0;
}
#endif
