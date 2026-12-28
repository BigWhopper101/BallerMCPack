#ifndef EVENT_TEST_DROP_GLSL
#define EVENT_TEST_DROP_GLSL
// DROP: 2:08, the crystal breaks out of its clamps. One cue: 0 = the tick they
// let go. Everything else is counted from there (drop_data.glsl).
//
// Only the dust of the concrete, lit by the hall's own lamps: a puff where an
// arm breaks, then the cloud out of the pit, which rolls over the edge and
// along the floor and sinks. And one knock on the camera, up and down, when they
// go. No flash, no wave, no colour.
#include <event_test:drop_data.glsl>

const float COLLAR = 2.6, FOOT = -14.0;         // the clamps, blocks from the middle
const float RIM = 14.0;                         // the hall's floor: the hall above, the shaft below
const vec3 DUSTY = vec3(0.56, 0.52, 0.45);      // white concrete in the hall's light

float hit() { return cue(0).x; }

// dust knocked off at one place: opens fast, hangs, sinks
float puff(vec3 P, vec3 at, float s, float n) {
    if (s <= 0.0) {
        return 0.0;
    }
    float r = 1.2 + 3.2 * (1.0 - exp(-s / 7.0));
    vec3 q = P - at - vec3(0.0, -0.045 * s, 0.0);
    q.y *= 1.25;
    return smoothstep(r, r * 0.25, length(q) + (n - 0.5) * 5.0) * smoothstep(0.0, 1.5, s) * exp(-s / 20.0);
}

float density(vec3 P, float t, int oct) {
    float r = length(P.xz);
    if (t < 0.0) {
        if (t < FIRST || P.y > FOOT + 8.0) {
            return 0.0;
        }
        float n = fbm(P * 0.75 + vec3(0.0, t * 0.02, 0.0), oct);
        return smoothstep(0.38, 0.62, n) * (0.24 * puff(P, vec3(0.0, FOOT, 3.6), t - FIRST, n)
                                          + 0.24 * puff(P, vec3(-3.8, FOOT, 0.0), t - SECOND, n));
    }
    // the cloud: dragged round by the crystal, carried up, slowing down
    float a = 0.35 * (1.0 - exp(-t / 30.0)) + 0.004 * t, rise = 6.0 * (1.0 - exp(-t / 12.0)) + 0.02 * t;
    vec3 q = vec3(P.x * cos(a) + P.z * sin(a), P.y - rise, P.z * cos(a) - P.x * sin(a));
    float open = 12.0 * (1.0 - exp(-max(t - 9.0, 0.0) / 26.0));         // how far it has rolled over the floor
    float n = fbm(P.y > RIM ? q * 0.34 * vec3(1.0, 1.25, 1.0) - vec3(P.x, 0.0, P.z) / max(r, 1.0) * open * 0.18 : q * 0.34, oct);
    float ragged = (n - 0.45) * 9.0, d = 0.0;
    // in the shaft and straight up out of it: it starts at the clamps, so the
    // break itself is seen before the dust is over it
    float near = min(length(vec2(r * 0.6, P.y - COLLAR)), length(vec2(r * 0.6, P.y - FOOT)));
    float out1 = smoothstep(1.1 * t + 0.5, 1.1 * t - 3.5, near);
    float top = 2.0 + 21.0 * (1.0 - exp(-t / 10.0)) - 0.10 * max(t - 34.0, 0.0);
    float wide = P.y < RIM ? 10.4 : 9.2 + (P.y - RIM) * 0.45;
    d = smoothstep(top, top - 7.0, P.y - ragged) * smoothstep(wide, wide - 2.5, r - ragged * 0.35 * step(RIM, P.y)) * out1
      * (0.10 * smoothstep(0.0, 6.0, t) + 0.34 * smoothstep(6.0, 10.0, t) * exp(-max(t - 16.0, 0.0) / 17.0) + 0.030 * exp(-t / 70.0));
    // over the edge and along the floor
    float high = 1.2 + 2.6 * exp(-t / 45.0);
    if (P.y > RIM - 0.2 && P.y < RIM + high + 4.0) {
        float edge = 10.5 + open;
        d += smoothstep(high, 0.0, P.y - RIM - ragged * 0.35) * smoothstep(edge, edge - 4.0, r - ragged * 0.4) * smoothstep(8.5, 10.5, r)
           * smoothstep(9.0, 16.0, t) * 0.42 * exp(-max(t - 24.0, 0.0) / 62.0);
    }
    return d * smoothstep(0.38, 0.60, n);           // lumps with gaps between them, not fog
}
#endif
