#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:globals.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;

layout(location = 0) out vec4 vertexColor;
layout(location = 1) out vec2 texCoord0;

// BMC rig: see work/vfx/gen_rig.py
uniform sampler2D Sampler0;
layout(location = 2) flat out int rigQuad;
layout(location = 3) out float rigX;
layout(location = 4) flat out mat4 rigMat;

void main() {
    rigQuad = -1;
    rigX = 0.0;
    rigMat = mat4(0.0);
    ivec4 tag = ivec4(texelFetch(Sampler0, ivec2(UV0 * vec2(textureSize(Sampler0, 0))), 0) * 255.0 + 0.5);
    if (tag.a == 253 && tag.b == 195 && (tag.g & 252) == 88) {
        rigQuad = tag.r + (tag.g & 3) * 256;
        rigMat = ProjMat * ModelViewMat;
        int c = gl_VertexIndex & 3;
        vec2 q = vec2(c >> 1, (c == 0 || c == 3) ? 1.0 : 0.0);
        vec2 at = rigQuad == 744 ? vec2(0.0) : rigQuad == 745 ? vec2(32.0, 0.0)
                : vec2(rigQuad / 24, 1 + rigQuad % 24);
        float w = rigQuad == 744 ? 32.0 : 1.0;
        rigX = q.x * w;
        gl_Position = vec4((at + q * vec2(w, 1.0)) / ScreenSize * 2.0 - 1.0, 0.5, 1.0);
        vertexColor = vec4(1.0);
        texCoord0 = UV0;
        return;
    }
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);

    vertexColor = Color;
    texCoord0 = UV0;
}
