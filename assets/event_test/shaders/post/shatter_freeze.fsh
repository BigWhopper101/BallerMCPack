#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter, pass 2 of 3: the glass. While the stamp says "capture" this copies
// the live frame; otherwise it keeps what the persistent target already holds.
// The result ("held") is copied back into the persistent target and is what
// the shatter pass breaks.

#include <minecraft:globals.glsl>
#include <event_test:shatter_clock.glsl>

uniform sampler2D InSampler;
uniform sampler2D PrevSampler;
uniform sampler2D StampSampler;

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
    vec2 PrevSize;
    vec2 StampSize;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    // pixel centre: the copy has to be exact, not a half-texel blend
    vec2 uv = (floor(texCoord * OutSize) + 0.5) / OutSize;
    bool cap = sh_stamp_capture(texture(StampSampler, vec2(0.5)));
    vec4 c = cap ? texture(InSampler, uv) : texture(PrevSampler, uv);
    fragColor = vec4(c.rgb, 1.0);
}
