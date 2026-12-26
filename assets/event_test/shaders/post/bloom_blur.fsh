#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
layout(std140) uniform Blur { vec4 Dir; };   // xy = direction in texels, z = sigma
void main() {
    vec3 s = vec3(0.0);
    float w = 0.0;
    for (int i = -10; i <= 10; i++) {
        float k = exp(-float(i * i) / (2.0 * Dir.z * Dir.z));
        s += unpack(texture(HdrSampler, texCoord + Dir.xy * float(i) / OutSize)) * k;
        w += k;
    }
    fragColor = pack(s / w);
}
