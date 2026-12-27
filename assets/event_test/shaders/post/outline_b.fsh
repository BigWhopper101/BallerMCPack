#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// Glow outlines, second of two steps: blur upwards, and back into the game's
// outline picture. The row of 64 (outline_a.fsh) goes through untouched, the rest
// of its corner stays empty.
void main() {
    ivec2 p = ivec2(gl_FragCoord.xy);
    if (p.x < 64 && p.y < 30) {
        ivec3 m = ivec3(texelFetch(InSampler, ivec2(32, 0), 0).rgb * 255.0 + 0.5);
        ivec3 a = ivec3(texelFetch(InSampler, ivec2(1, 0), 0).rgb * 255.0 + 0.5);
        if (m == ivec3(66, 77, 67) && a.gb == ivec2(165, 1)) {
            fragColor = p.y == 0 ? vec4(texelFetch(InSampler, p, 0).rgb, 1.0) : vec4(0.0);
            return;
        }
    }
    float one = 1.0 / float(textureSize(InSampler, 0).y);
    vec4 v = texture(InSampler, texCoord - vec2(0.0, 1.5 * one)) + texture(InSampler, texCoord + vec2(0.0, 0.5 * one))
           + texture(InSampler, texCoord + vec2(0.0, 2.0 * one)) * 0.5;
    fragColor = vec4(v.rgb / 2.5, v.a);
}
