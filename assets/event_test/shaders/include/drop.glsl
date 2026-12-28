#ifndef EVENT_TEST_DROP_GLSL
#define EVENT_TEST_DROP_GLSL
// DROP: 2:08, the crystal tears itself out of the clamps. One cue: 0 = the tick
// the clamps go. Everything else is counted from there (drop_data.glsl).
//
// What is on the picture and why: the hall's lamps sag every time the crystal
// jerks; when the clamps go there is a flash out of the cracks, a pressure wave
// that runs through the shaft (it bends what is behind it and shoves the camera
// when it gets there), and the dust of 170 blocks of concrete, which hides the
// crystal and then lets it out again, turning.
#include <event_test:drop_data.glsl>

const vec3 HEART = vec3(0.0, -6.0, 0.0);        // where the wave starts: between the two clamps
const float COLLAR = 2.6, FOOT = -14.0;         // the clamps, blocks from the middle
const float RIM = 14.0;                         // the pit's edge: the hall above, the shaft below
const vec3 DUSTY = vec3(0.78, 0.72, 0.63);      // the hall's concrete in the hall's light
const vec3 PALE = vec3(1.0, 0.90, 0.96);        // what comes out of the cracks

float hit() { return cue(0).x; }

// smooth noise over time, -1..1
float wob(float x, float k) {
    float i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(hash1(vec3(i, k, 7.0)), hash1(vec3(i + 1.0, k, 7.0)), f) * 2.0 - 1.0;
}

// a snap: 1 on its tick, gone in about `fade` ticks
float snaps(float t, float fade) {
    float s = 0.0;
    for (int i = 0; i < SNAPS; i++) {
        float d = t - SNAP[i].x;
        s += d > 0.0 ? (0.35 + 0.65 * SNAP[i].y) * exp(-d / fade) * smoothstep(0.0, 1.0, d) : 0.0;
    }
    return s;
}

// how far the pressure wave has come, and how long ago it reached the camera
float waveR(float t) { return length(cam.xyz - HEART) / WAVE_AT * t; }

// ---- the camera is shoved about: where a pixel really looks
// y of the result: the blur that goes with it
vec2 shaken(vec2 uv, float t, out vec2 blur) {
    float build = smoothstep(-LEAD, BREATH, t) * (1.0 - smoothstep(BREATH - 3.0, BREATH + 2.0, t));
    float a = 0.0007 + 0.0022 * build + 0.0060 * snaps(t, 4.0);
    float after = t - WAVE_AT;
    if (t > 0.0) {
        a = 0.0008 + 0.013 * exp(-t / 5.0) + (after > 0.0 ? 0.030 * exp(-after / 7.0) + 0.006 * exp(-after / 26.0) : 0.0);
    }
    float s = t * 0.62;
    vec2 go = vec2(wob(s, 1.0) * 0.7, wob(s + 40.0, 2.0)) * a;
    float roll = wob(s * 0.8, 3.0) * a * 0.9;
    // the wave pushes the camera back once: in, then slowly home
    float kick = after > 0.0 ? 0.075 * smoothstep(0.0, 1.5, after) * exp(-after / 6.0) : 0.0;
    vec2 q = uv - 0.5;
    float aspect = OutSize.x / OutSize.y;
    q.x *= aspect;
    q = vec2(q.x * cos(roll) - q.y * sin(roll), q.x * sin(roll) + q.y * cos(roll));
    q *= 1.0 - 2.4 * a - kick;
    q.x /= aspect;
    blur = q * kick * 0.9 + vec2(wob(s + 0.5, 1.0) - wob(s, 1.0), wob(s + 40.5, 2.0) - wob(s + 40.0, 2.0)) * a * 0.35;
    return clamp(q + 0.5 + go, 0.0005, 0.9995);
}

// ---- light
// what is left of the lamps
float lamps(float t) {
    float s = 1.0 - 0.10 * smoothstep(-LEAD, -20.0, t);
    s *= 1.0 - clamp(snaps(t, 5.0), 0.0, 1.0) * (0.34 + 0.22 * wob(t * 1.3, 9.0));
    s *= mix(1.0, 0.36, smoothstep(BREATH, -1.0, t) * (1.0 - smoothstep(0.0, 1.0, t)));
    if (t > 0.0) {
        s = mix(1.0, 0.66, exp(-t / 22.0)) * (1.0 - 0.25 * exp(-t / 14.0) * max(0.0, wob(t * 0.9, 9.0)));
    }
    return s;
}
// what the cracks give off: a bit more with every snap, nothing in the breath
float glow(float t) {
    if (t < 0.0) {
        return (0.35 + 0.35 * smoothstep(-LEAD, -12.0, t) + 1.3 * snaps(t, 4.5)) * (1.0 - 0.85 * smoothstep(BREATH, -2.0, t));
    }
    return 0.80 + 2.2 * exp(-t / 12.0);
}
float flash(float t) { return t < 0.0 ? 0.0 : smoothstep(0.0, 0.5, t) * exp(-t / 2.6); }

// ---- dust
float density(vec3 P, float t, int oct) {
    float r = length(P.xz);
    float d = 0.0;
    if (t > 0.0) {
        float up = 5.0 + 19.0 * (1.0 - exp(-t / 15.0));                // the top of the cloud climbs out of the pit
        float wide = P.y < RIM ? 10.6 : 8.6 + (P.y - RIM) * 0.55 + 7.0 * (1.0 - exp(-t / 40.0));
        float s = 0.020 * t;                                            // it is dragged round by the crystal
        vec3 q = vec3(P.x * cos(s) + P.z * sin(s), P.y - 5.5 * (1.0 - exp(-t / 12.0)) - t * 0.035, P.z * cos(s) - P.x * sin(s));
        float n = fbm(q * 0.36 + vec3(0.0, t * 0.006, 3.0), oct);
        float ragged = (n - 0.45) * 9.0;
        float body = smoothstep(up, up - 6.0, P.y - ragged) * smoothstep(wide, wide - 2.5, r - ragged * 0.35 * step(RIM, P.y));
        // it bursts out of the clamps, not everywhere at once
        float near = min(length(vec2(r * 0.5, P.y - COLLAR)), length(vec2(r * 0.5, P.y - FOOT)));
        body *= smoothstep(1.7 * t + 1.0, 1.7 * t - 3.0, near);
        float much = 0.40 * exp(-max(t - 5.0, 0.0) / 13.0) + 0.045 * exp(-t / 90.0);
        d = body * much * smoothstep(0.43, 0.60, n);          // lumps with gaps between them, not fog
    } else {
        // what trickles out of the joints
        float under = smoothstep(COLLAR + 0.5, COLLAR - 1.5, P.y) * smoothstep(COLLAR - 15.0, COLLAR - 2.0, P.y)
                    + smoothstep(FOOT + 0.5, FOOT - 1.0, P.y);
        float n = noise(vec3(P.x * 0.9, P.y * 0.16 + t * 0.10, P.z * 0.9));
        d = under * smoothstep(0.52, 0.85, n) * smoothstep(10.2, 8.5, r) * smoothstep(3.5, 6.0, r)
          * (0.010 + 0.075 * clamp(snaps(t, 16.0), 0.0, 1.2));
    }
    return d;
}
#endif
