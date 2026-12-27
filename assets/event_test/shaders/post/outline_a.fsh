#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// Glow outlines, first of two steps (work/vfx/gen_rig.py). The game does it in
// four full-screen steps: find the edges, blur sideways, blur upwards, copy. A step
// costs the same however little it draws, so this one finds the edges and blurs
// sideways, outline_b.fsh does the rest. Same numbers as the game's own.
// It also packs the marker's block of pixels in the corner into the row of 64 the
// effects read: 0..31 matrix, 32 magic, 33..35 anchor, 36.. cues.
vec4 raw(ivec2 p) { return texelFetch(InSampler, clamp(p, ivec2(0), textureSize(InSampler, 0) - 1), 0); }

vec4 edges(ivec2 p) {                       // post/entity_sobel
    p = clamp(p, ivec2(0), textureSize(InSampler, 0) - 1);
    vec4 c = raw(p), l = raw(p - ivec2(1, 0)), r = raw(p + ivec2(1, 0)), u = raw(p - ivec2(0, 1)), d = raw(p + ivec2(0, 1));
    float a = clamp(abs(c.a - l.a) + abs(c.a - r.a) + abs(c.a - u.a) + abs(c.a - d.a), 0.0, 1.0);
    vec4 v = vec4((c.rgb * c.a + l.rgb * l.a + r.rgb * r.a + u.rgb * u.a + d.rgb * d.a) * 0.2, a);
    return floor(clamp(v, 0.0, 1.0) * 255.0 + 0.5) / 255.0;     // it went through a picture there
}

void main() {
    ivec2 p = ivec2(gl_FragCoord.xy);
    if (p.x < 64 && p.y < 30) {
        ivec3 m = ivec3(texelFetch(InSampler, ivec2(32, 0), 0).rgb * 255.0 + 0.5);
        ivec3 a = ivec3(texelFetch(InSampler, ivec2(1, 0), 0).rgb * 255.0 + 0.5);
        if (m == ivec3(66, 77, 67) && a.gb == ivec2(165, 1)) {
            if (p.y > 0) {
                fragColor = vec4(0.0);
            } else if (p.x < 33) {
                fragColor = texelFetch(InSampler, p, 0);
            } else {
                int v = 0;
                for (int b = 0; b < 24; b++) {
                    vec4 c = texelFetch(InSampler, ivec2(p.x - 33, 1 + b), 0);
                    v |= (c.a > 0.5 && c.r > 0.5 ? 1 : 0) << b;
                }
                fragColor = vec4(vec3((v >> 16) & 255, (v >> 8) & 255, v & 255) / 255.0, 1.0);
            }
            return;
        }
    }
    // nothing glows within reach of this pixel: one filtered read = four pixels
    vec2 one = 1.0 / vec2(textureSize(InSampler, 0));
    float any = 0.0;
    for (int i = 0; i < 8; i++) {
        any += texture(InSampler, (vec2(p + ivec2(-3 + 2 * (i & 3), -1 + 2 * (i >> 2))) + 1.0) * one).a;
    }
    fragColor = vec4(0.0);
    if (any > 0.0) {
        for (int i = -2; i <= 2; i++) {
            fragColor += edges(p + ivec2(i, 0)) * vec4(0.2, 0.2, 0.2, 0.5);     // the game does not thin the alpha out
        }
    }
}
