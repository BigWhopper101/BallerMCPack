#ifndef SHATTER_CLOCK_GLSL
#define SHATTER_CLOCK_GLSL

// Shared by the three shatter passes: the baked-start clock and the 1x1
// "stamp" that carries the effect's state from one frame to the next.
//
// Needs <minecraft:globals.glsl> (GameTime) included first.
//
// CLOCK. Post shaders get no dynamic uniforms, so the start tick is baked into
// the effect id (one variant per tick of the window). GameTime is
// (world age mod 24000 + partialTick) / 24000 and the window divides 24000, so
// the elapsed time is a plain mod, wrapped to the nearest window edge: a
// client a tick or two behind reads "not started yet", never "already over".
//
// STAMP. A persistent 1x1 RGBA8 target. rgb = the day time of the frame that
// wrote it (24 bit fixed point, ~0.0014 tick steps), a = a state code:
//
//     code = state * 2 + capture
//     state 0 = never written (fresh target: clear colour 0)
//           1 = live: before the impact, the frame is captured every frame
//           2 = holding: after the impact, the captured frame is the glass
//           3 = done: the animation finished, plain pass-through
//     capture = 1 when the freeze pass must copy this frame into the glass
//
// "Running" means the stamp was written within the last few ticks, i.e. this
// effect was on screen last frame. A stamp that is not running belongs to an
// earlier use of the same id (or none), so the frame in the persistent glass
// target is stale and must not be shown: the state machine re-captures.

const float SH_DAY = 24000.0;
const float SH_RUN_GAP = 4.0;          // ticks between frames that still count as running

float sh_now() {
    return GameTime * SH_DAY;
}

float sh_elapsed(float start, float window) {
    float W = max(window, 1.0);
    return mod(sh_now() - start + 0.5 * W, W) - 0.5 * W;
}

vec4 sh_encode(float t, float code) {
    float n = clamp(floor(t / SH_DAY * 16777216.0), 0.0, 16777215.0);
    float r = floor(n / 65536.0);
    float g = floor((n - r * 65536.0) / 256.0);
    float b = n - r * 65536.0 - g * 256.0;
    return vec4(r, g, b, code) / 255.0;
}

float sh_stamp_time(vec4 s) {
    vec3 by = floor(s.rgb * 255.0 + 0.5);
    return (by.r * 65536.0 + by.g * 256.0 + by.b) / 16777216.0 * SH_DAY;
}

float sh_stamp_code(vec4 s) {
    return floor(s.a * 255.0 + 0.5);
}

float sh_stamp_state(vec4 s) {
    return floor(sh_stamp_code(s) / 2.0);
}

bool sh_stamp_capture(vec4 s) {
    return mod(sh_stamp_code(s), 2.0) > 0.5;
}

#endif
