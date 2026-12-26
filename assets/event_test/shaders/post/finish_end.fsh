#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
uniform sampler2D HdrSampler;
uniform sampler2D NearSampler;
uniform sampler2D WideSampler;
layout(std140) uniform Finish { vec4 Bloom; };   // x = near, y = wide, z = grain, w = vignette
// finish_fx for an effect that is alone on screen (alone() in gen_fx.py): writes
// straight over the game's picture and paints the rig row over, so it needs no
// copy and no vfx_end. Rig is the 'hdr' picture here, which carries the row along.
void main() {
    if (cam.w < 0.5) {
        discard;
    }
    ivec2 p = ivec2(gl_FragCoord.xy);
    p.y = p.y == 0 && p.x < 64 ? 1 : p.y;
    vec3 c = unpack(texelFetch(HdrSampler, p, 0));
    vec2 a = 1.0 / vec2(textureSize(NearSampler, 0));
    vec3 near = unpack(texture(NearSampler, texCoord + a * vec2(0.4, 1.0))) + unpack(texture(NearSampler, texCoord + a * vec2(-1.0, 0.4)))
              + unpack(texture(NearSampler, texCoord + a * vec2(-0.4, -1.0))) + unpack(texture(NearSampler, texCoord + a * vec2(1.0, -0.4)));
    vec3 b = near * 0.25 * Bloom.x + unpack(texture(WideSampler, texCoord)) * Bloom.y;
    vec3 x = c + b;
    float hot = clamp(max(x.r, max(x.g, x.b)) - 0.85, 0.0, 1.0);
    vec3 s = 0.8 + 0.2 * (1.0 - exp(-(x - 0.8) / 0.35));
    x = mix(x, mix(x, s, step(0.8, x)), smoothstep(0.0, 0.3, hot));
    float over = max(0.0, max(c.r, max(c.g, c.b)) - 1.5);
    x = mix(x, vec3(1.0), 1.0 - exp(-over * 0.35));      // very hot light burns out to white
    vec2 q = texCoord - 0.5;
    x *= 1.0 - Bloom.w * smoothstep(0.15, 0.75, dot(q, q) * 2.0) * (1.0 - smoothstep(0.6, 1.0, luma(x)));   // white stays white
    x += (dither(texCoord * OutSize + fract(now()) * 61.0) - 0.5) * (Bloom.z + 1.0 / 255.0);
    fragColor = vec4(x, 1.0);
}
