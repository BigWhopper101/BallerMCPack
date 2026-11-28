#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter, pass 1 of 3: the state machine. Runs on a 1x1 target.
//
// Reads last frame's stamp (persistent), decides this frame's state and
// whether the freeze pass must capture, and writes the new stamp. The chain
// copies it back into the persistent target afterwards. See
// shatter_clock.glsl for the encoding.

#include <minecraft:globals.glsl>
#include <event_test:shatter_clock.glsl>

uniform sampler2D StampSampler;

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 StampSize;
};

layout(std140) uniform ShatterClock {
    // x = baked start tick within the window, y = window (ticks),
    // z = end tick (after it the effect is plain pass-through), w = unused
    vec4 Clock;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    vec4 old = texture(StampSampler, vec2(0.5));
    float now = sh_now();
    float st = sh_stamp_state(old);
    float gap = mod(now - sh_stamp_time(old) + SH_DAY, SH_DAY);
    bool running = st > 0.5 && gap < SH_RUN_GAP;
    float d = sh_elapsed(Clock.x, Clock.y);

    float ns;
    float cap;
    if (running) {
        if (st > 2.5 || d >= Clock.z) {
            ns = 3.0; cap = 0.0;        // done stays done until the id is removed
        } else if (d >= 0.0) {
            ns = 2.0; cap = 0.0;        // hold the last frame captured before the impact
        } else {
            ns = 1.0; cap = 1.0;        // pre-roll: keep capturing
        }
    } else {
        if (d < 0.0) {
            ns = 1.0; cap = 1.0;
        } else if (d < Clock.z) {
            ns = 2.0; cap = 1.0;        // added late: freeze the frame we have now
        } else {
            ns = 3.0; cap = 0.0;        // added after the end: never replay
        }
    }
    fragColor = sh_encode(now, ns * 2.0 + cap);
}
