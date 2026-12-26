#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// The marker's block of pixels (work/vfx/gen_rig.py) -> the row of 64 the
// effects read: 0..31 matrix, 32 magic, 33..35 anchor, 36.. cues.
void main() {
    int x = int(texCoord.x * 64.0);
    if (x < 33) {
        fragColor = texelFetch(InSampler, ivec2(x, 0), 0);
        return;
    }
    int v = 0;
    for (int b = 0; b < 24; b++) {
        vec4 c = texelFetch(InSampler, ivec2(x - 33, 1 + b), 0);
        v |= (c.a > 0.5 && c.r > 0.5 ? 1 : 0) << b;
    }
    fragColor = vec4(vec3((v >> 16) & 255, (v >> 8) & 255, v & 255) / 255.0, 1.0);
}
