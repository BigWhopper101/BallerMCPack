#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 22
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
uniform sampler2D OldSampler;
// keeps the picture of the flash (cue 0), for as long as the effect stays on
void main() {
    float x = cue(0).x;
    fragColor = cam.w > 0.5 && x >= 4.0 && x < 7.0 ? texture(HdrSampler, texCoord) : x < 4.0 ? vec4(0.0) : texelFetch(OldSampler, ivec2(gl_FragCoord.xy), 0);
}
