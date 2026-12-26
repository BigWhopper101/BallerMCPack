#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
uniform sampler2D RowSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// Last step of the game's glow outlines: a plain copy, unless the marker is
// there. Then its row goes in the corner and what the outline effect made of
// its pixels is wiped.
void main() {
    ivec2 p = ivec2(gl_FragCoord.xy);
    if (p.x < 64 && p.y < 30) {
        ivec3 m = ivec3(texelFetch(RowSampler, ivec2(32, 0), 0).rgb * 255.0 + 0.5);
        ivec3 a = ivec3(texelFetch(RowSampler, ivec2(1, 0), 0).rgb * 255.0 + 0.5);
        if (m == ivec3(66, 77, 67) && a.gb == ivec2(165, 1)) {
            fragColor = p.y == 0 ? vec4(texelFetch(RowSampler, ivec2(p.x, 0), 0).rgb, 1.0) : vec4(0.0);
            return;
        }
    }
    fragColor = texelFetch(InSampler, p, 0);
}
