#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
// light above the knee, 4 x 4 taps over one pixel of the small target
void main() {
    vec3 s = vec3(0.0);
    for (int i = 0; i < 16; i++) {
        vec2 o = (vec2(i & 3, i >> 2) - 1.5) * 0.25;
        vec3 c = unpack(texture(HdrSampler, texCoord + o / OutSize));
        s += c * smoothstep(0.8, 1.7, max(c.r, max(c.g, c.b)));
    }
    fragColor = pack(s / 16.0);
}
