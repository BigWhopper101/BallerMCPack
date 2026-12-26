#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
// light above the knee, averaged down to the small target
void main() {
    vec2 t = 0.5 / OutSize;
    vec3 s = vec3(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec3 c = unpack(textureLod(HdrSampler, texCoord + vec2(x, y) * t, 0.0));
            float l = max(c.r, max(c.g, c.b));
            s += c * smoothstep(0.8, 1.7, l);
        }
    }
    fragColor = pack(s / 9.0);
}
