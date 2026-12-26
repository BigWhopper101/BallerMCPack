#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
// the wide glow in one pass: 80 x 45 pixels, so 81 taps are cheap
void main() {
    vec3 s = vec3(0.0);
    float w = 0.0;
    for (int i = 0; i < 81; i++) {
        vec2 o = vec2(i % 9, i / 9) - 4.0;
        float k = exp(-dot(o, o) / 14.0);
        s += unpack(texture(HdrSampler, texCoord + o * 1.5 / OutSize)) * k;
        w += k;
    }
    fragColor = pack(s / w);
}
