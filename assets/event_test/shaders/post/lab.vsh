#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#include <event_test:rig_vert.glsl>
#include <event_test:crack_data.glsl>
// Everything about the cracks that is the same for the whole picture.
layout(location = 5) flat out vec4 crackPos[3];     // where the light stands, how strong
layout(location = 8) flat out vec4 labA;            // on, lamps left, angle, how much glass is gone (0..250, -1 = none)
layout(location = 11) flat out vec3 opened;         // how far each crack has run, 0..1

vec2 cue(int n) {
    ivec3 v = px(36 + n);
    int k = v.r * 65536 + v.g * 256 + v.b;
    return k == 0 ? vec2(-100000.0, 0.0) : vec2(mod(GameTime * 24000.0 - float(k >> 9) + 12000.0, 24000.0) - 12000.0, float(k & 511));
}
float ease(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }

void main() {
    rigRead();
    crackPos[0] = crackPos[1] = crackPos[2] = labA = vec4(0.0);
    opened = vec3(0.0);
    vec2 lamps = cue(0), off = cue(1), gone = cue(7);
    if (cam.w < 0.5 || lamps.x < 0.0) {
        return;
    }
    float t = lamps.x, low = lamps.y / 100.0, now = mod(GameTime * 24000.0, 6000.0);
    // the lamps stutter twice and are gone
    float f = t < 3.0 ? 0.35 : t < 6.0 ? 0.9 : t < 8.0 ? 0.2 : t < 13.0 ? 0.7 : mix(0.45, 0.0, ease((t - 13.0) / 12.0));
    float turned = cue(2).y / 512.0 * 6.2831853 - cue(3).y / 4.0 / 20.0 * 0.01745329 * cue(2).x;
    labA = vec4(off.x > 0.0 ? 1.0 - ease(off.x / max(off.y, 1.0)) : 1.0, mix(low, 1.0, f), turned,
                gone.x < 0.0 ? -1.0 : gone.x / max(gone.y * 4.0, 1.0) * 250.0);
    float ca = cos(turned), sa = sin(turned);
    for (int i = 0; i < CRACKS; i++) {
        vec2 q = cue(4 + i);
        if (q.x < 0.0) {
            continue;
        }
        vec3 a = CRACK_AT[i];
        a.xz *= 1.0 + 0.45 / length(a.xz);              // just in front of the stone
        // opening is a jerk: almost all at once, then it settles
        float open = 1.0 - exp(-q.x / 2.2) * cos(q.x * 0.55), seed = float(i) * 7.0 + 3.0;
        crackPos[i] = vec4(a.x * ca - a.z * sa, a.y, a.x * sa + a.z * ca,
                           open * q.y / 100.0 * (0.94 + 0.06 * sin(now * 1.1 + seed) * sin(now * 0.37)));
        float left = 1.0 - clamp(q.x / 7.0, 0.0, 1.0);
        opened[i] = 1.0 - left * left * left;
    }
}
