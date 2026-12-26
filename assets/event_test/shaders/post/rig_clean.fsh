#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D InSampler;
// last in the stack: paints the rig row over with the picture just above it
void main() {
    ivec2 p = ivec2(texCoord * OutSize);
    ivec3 m = ivec3(texelFetch(InSampler, ivec2(32, 0), 0).rgb * 255.0 + 0.5);
    if (p.y == 0 && p.x < 64 && m == ivec3(66, 77, 67)) {
        p.y = 1;
    }
    fragColor = vec4(texelFetch(InSampler, p, 0).rgb, 1.0);
}
