#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:light.glsl>
#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:sample_lightmap.glsl>
#include <minecraft:globals.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
layout(location = 3) in ivec2 UV1;
layout(location = 4) in ivec2 UV2;
#ifdef GLINT_SPECIAL
layout(location = 5) in vec2 UV3;
#endif
layout(location = 6) in vec3 Normal;

#ifndef OIT_ALPHA_ONLY
uniform sampler2D Sampler1;
uniform sampler2D Sampler2;

layout(location = 0) out float sphericalVertexDistance;
layout(location = 1) out float cylindricalVertexDistance;
#endif
layout(location = 2) out vec4 vertexColor;
#ifndef OIT_ALPHA_ONLY
layout(location = 3) out vec4 lightMapColor;
layout(location = 4) out vec4 overlayColor;
#endif

layout(location = 5) out vec2 texCoord0;
#ifdef GLINT
layout(location = 6) out vec2 texCoordGlint;
#endif

// BMC rig: see work/vfx/gen_rig.py
uniform sampler2D Sampler0;
layout(location = 8) flat out int rigSlot;
layout(location = 9) flat out vec3 rigData;
layout(location = 10) out float rigX;
layout(location = 11) flat out mat4 rigMat;

void main() {
    rigSlot = -1;
    rigData = vec3(0.0);
    rigX = 0.0;
    rigMat = mat4(0.0);
    ivec3 rigTag = ivec3(texelFetch(Sampler0, ivec2(UV0 * vec2(textureSize(Sampler0, 0))), 0).rgb * 255.0 + 0.5);
    if (rigTag.g == 90 && rigTag.b == 195 && rigTag.r <= 32) {
        rigSlot = rigTag.r;
        rigData = Color.rgb;
        rigMat = ProjMat * ModelViewMat;
        int c = gl_VertexIndex & 3;
        vec2 q = vec2(c >> 1, (c == 0 || c == 3) ? 1.0 : 0.0);
        float x0 = rigSlot == 0 ? 0.0 : 31.0 + float(rigSlot);
        float w = rigSlot == 0 ? 32.0 : 1.0;
        rigX = q.x * w;
        gl_Position = vec4(vec2(x0 + q.x * w, q.y) / ScreenSize * 2.0 - 1.0, 1.0, 1.0);
        vertexColor = vec4(1.0);
        texCoord0 = UV0;
        #ifndef OIT_ALPHA_ONLY
        sphericalVertexDistance = 0.0;
        cylindricalVertexDistance = 0.0;
        lightMapColor = vec4(1.0);
        overlayColor = vec4(1.0);
        #endif
        #ifdef GLINT
        texCoordGlint = vec2(0.0);
        #endif
        return;
    }
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);

    #ifndef OIT_ALPHA_ONLY
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    #endif
    vertexColor = minecraft_mix_light(Light0_Direction, Light1_Direction, Normal, Color);
    #ifndef OIT_ALPHA_ONLY
    lightMapColor = sample_lightmap(Sampler2, UV2);
    overlayColor = texelFetch(Sampler1, UV1, 0);
    #endif

    texCoord0 = UV0;
    #ifdef GLINT
    #ifdef GLINT_SPECIAL
    texCoordGlint = (TextureMat * vec4(UV3, 0.0, 1.0)).xy;
    #else
    texCoordGlint = (TextureMat * vec4(UV0, 0.0, 1.0)).xy;
    #endif
    #endif
}
