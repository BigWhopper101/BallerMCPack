#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>

uniform sampler2D Sampler0;

layout(location = 0) in vec4 vertexColor;
layout(location = 1) in vec2 texCoord0;

layout(location = 0) out vec4 fragColor;

// BMC rig: see work/vfx/gen_rig.py
layout(location = 2) flat in int rigQuad;
layout(location = 3) in float rigX;
layout(location = 4) flat in mat4 rigMat;

vec4 rigPixel() {
    if (rigQuad == 745) {
        return vec4(66.0, 77.0, 67.0, 255.0) / 255.0;
    }
    if (rigQuad != 744) {
        return vec4(1.0);
    }
    int px = int(floor(rigX));
    int i = px >> 1;
    uint b = floatBitsToUint(rigMat[i >> 2][i & 3]);
    uvec3 v = (px & 1) == 0 ? uvec3(b >> 24, (b >> 16) & 255u, (b >> 8) & 255u) : uvec3(b & 255u, 165u, uint(px));
    return vec4(vec3(v) / 255.0, 1.0);
}

void main() {
    if (rigQuad >= 0) {
        fragColor = rigPixel();
        return;
    }
    vec4 color = texture(Sampler0, texCoord0);
    if (color.a == 0.0) {
        discard;
    }
    fragColor = vec4(ColorModulator.rgb * vertexColor.rgb, ColorModulator.a);
}
