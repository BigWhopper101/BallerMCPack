#ifndef EVENT_TEST_DROP_GLSL
#define EVENT_TEST_DROP_GLSL
// DROP: 2:08, the crystal breaks out of its clamps. One cue: 0 = the tick they
// let go. Everything else is counted from there (drop_data.glsl).
//
// The dust of the concrete, lit by the hall's own lamps: a puff where a clamp
// breaks, then the cloud out of the pit, which rolls over the edge and along the
// floor and sinks. The lights of the room, which give out before the drop, so that the
// crystal is what lights it. And the energy, on the drop only: it runs outwards through
// the whole room and lights single blocks, each as a whole and on its own tick.
// No shake in here (cinebars does that) and no cut of the picture (owner, 2026-12-30).
#include <event_test:drop_data.glsl>

const float COLLAR = 2.6, FOOT = -14.0;         // the clamps, blocks from the middle
const float RIM = 14.0;                         // the hall's floor: the hall above, the shaft below
const vec3 DUSTY = vec3(0.56, 0.52, 0.45);      // white concrete in the hall's light

// the intro has the same cue with another value, and this effect is loaded behind it
float hit() { return cue(0).y == 208.0 ? cue(0).x : NEVER; }

// the lamps: how much light is left
float lamps(float t) {
    float a = 1.0;
    for (int i = 0; i < DIM.length(); i++) {
        a = mix(a, DIM[i].y, smoothstep(0.0, 7.0, t - DIM[i].x));
    }
    return mix(a, 1.0, smoothstep(BACK.x, BACK.y, t));
}
// purple or red, so mana: that gives light, the lamps do nothing to it. By its hue, not
// by how bright it is: dust in a dark corner is dark too
float mana(vec3 c) {
    float top = max(c.r, max(c.g, c.b)) + 0.01;
    return smoothstep(0.02, 0.05, top) * max(smoothstep(0.08, 0.20, (min(c.r, c.b) - c.g) / top), smoothstep(0.40, 0.60, (c.r - max(c.g, c.b)) / top));
}
// the crystal as a lamp: what it gives, and how much of that lands on P
float power(float t) {
    float p = clamp((t - RISER) / -RISER, 0.0, 1.0);
    return t < 0.0 ? 0.55 + 1.15 * p * p : 1.0 + 1.6 * exp(-t / 9.0);
}
float shine(vec3 P, vec3 n) {
    vec3 v = vec3(P.x, P.y - clamp(P.y, -19.0, 17.0), P.z);
    float r = max(length(v), 0.01), d = max(r - 6.0, 0.0) / 6.5;
    return (0.30 + 0.70 * max(dot(n, -v / r), 0.0)) / (1.0 + d * d);
}
// its light in the air, along a ray that ends after far
float haze(vec3 o, vec3 rd, float far) {
    float s = clamp(-dot(o.xz, rd.xz) / max(dot(rd.xz, rd.xz), 1e-3), 0.0, far);
    vec3 q = o + rd * s;
    q.y -= clamp(q.y, -19.0, 17.0);
    return exp(-max(length(q) - 5.0, 0.0) / 4.0);
}

// x = how lit the block at P is, y = how fresh that is. n = the face one sees.
vec2 lit(vec3 P, vec3 n, float t) {
    vec3 c = floor(P - n * 0.02), m = c + 0.5, h = hash3(c + 71.0);
    vec2 best = vec2(0.0);
    for (int i = 0; i < WAVEN; i++) {
        float s = t - WAVE_AT[i].w, far = WAVE_BY[i].x, life = WAVE_BY[i].y;
        if (s < 0.0 || s > life * 1.6) {
            continue;
        }
        float d = length(m - WAVE_AT[i].xyz) / far;
        // near it every block, further out some are left out
        if (d >= 1.0 || h.y > 1.12 - 0.50 * d * d) {
            continue;
        }
        // fast at first, then it runs dry
        float due = -far * 0.62 * log(1.0 - 0.94 * d) + h.x * 2.0 - 0.5, age = s - due;
        if (age < 0.0) {
            continue;
        }
        float k = 1.0 - smoothstep(0.15, 1.0, age / (life * (0.35 + 0.65 * h.z) * (1.0 - 0.45 * d)));
        best = max(best, vec2(k, exp(-age / 1.8)));
    }
    return best;
}

// the riser: the crystal (and what touches it) fills up from the foot to the tip, block
// by block, and gets brighter until it lets go
vec2 charge(vec3 P, vec3 n, float t) {
    vec3 c = floor(P - n * 0.02), m = c + 0.5, h = hash3(c + 13.0);
    float r = length(m.xz), p = clamp((t - RISER) / -RISER, 0.0, 1.0);
    if (r > 7.9 || abs(m.y) > 22.0) {
        return vec2(0.0);
    }
    float at = 0.60 * (m.y + 21.0) / 42.0 + 0.32 * h.x + 0.25 * smoothstep(5.0, 8.0, r);
    float age = (pow(p, 1.1) * 1.05 - at) * 55.0;
    if (age < 0.0) {
        return vec2(0.0);
    }
    // each block swells and sinks by itself, all of them closer to full at the end
    float swell = 0.5 + 0.5 * sin(t * (0.25 + 0.5 * p) + h.z * 6.2832);
    return vec2(0.45 + 0.55 * p, max(exp(-age / 2.0), pow(p, 2.5) * mix(0.35 + 0.65 * swell, 1.0, p * p * p)));
}

// a block's own picture, in the energy's colours
vec3 energy(vec3 c, vec2 k) {
    // purple concrete to magenta glass, as the crystal is; white only on the tick it lights
    float l = luma(c), v = clamp(l * 1.25, 0.0, 1.0);
    vec3 hue = mix(vec3(0.25, 0.06, 0.40), vec3(0.74, 0.27, 0.92), v);
    return mix(c, hue * (0.80 + 0.6 * v), 0.90 * k.x) + vec3(0.72, 0.42, 0.78) * k.x * k.y * (0.25 + 0.9 * l);
}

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
        if (t < FIRST || P.y > COLLAR + 7.0) {
            return 0.0;
        }
        float n = fbm(P * 0.75 + vec3(0.0, t * 0.02, 0.0), oct);
        return smoothstep(0.38, 0.62, n) * (0.24 * puff(P, vec3(0.0, FOOT, 4.4), t - FIRST, n)
                                          + 0.24 * puff(P, vec3(4.2, COLLAR - 1.5, 4.2), t - SECOND, n));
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
      * (0.06 * smoothstep(0.0, 6.0, t) + 0.085 * smoothstep(8.0, 16.0, t) * exp(-max(t - 18.0, 0.0) / 10.0) + 0.012 * exp(-t / 50.0));
    // over the edge and along the floor
    float high = 1.2 + 2.6 * exp(-t / 45.0);
    if (P.y > RIM - 0.2 && P.y < RIM + high + 4.0) {
        float edge = 10.5 + open;
        d += smoothstep(high, 0.0, P.y - RIM - ragged * 0.35) * smoothstep(edge, edge - 4.0, r - ragged * 0.4) * smoothstep(8.5, 10.5, r)
           * smoothstep(14.0, 24.0, t) * 0.20 * exp(-max(t - 26.0, 0.0) / 30.0);
    }
    return d * smoothstep(0.38, 0.60, n);           // lumps with gaps between them, not fog
}
#endif
