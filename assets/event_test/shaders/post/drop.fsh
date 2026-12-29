#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D AirSampler;
// The picture with the dust in it, and black while the cameras change hands.
void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    px.y = px.y == 0 && px.x < 64 ? 1 : px.y;                   // the rig row is not for the eyes
    float t = hit();
    vec3 c, off = cam.w < 0.5 || t < -LEAD || t > END ? vec3(0.0) : shake(t);
    if (off.z > 0.0) {
        vec2 q = (gl_FragCoord.xy - 0.5 * OutSize) * (1.0 - 2.0 * off.z) + 0.5 * OutSize + off.xy * OutSize.y - 0.5;
        q = clamp(q, vec2(0.0, 1.0), OutSize - 1.001);
        ivec2 i = ivec2(q), hi = ivec2(OutSize) - 1;
        vec2 f = q - vec2(i);
        c = mix(mix(texelFetch(InSampler, i, 0).rgb, texelFetch(InSampler, min(i + ivec2(1, 0), hi), 0).rgb, f.x),
                mix(texelFetch(InSampler, min(i + ivec2(0, 1), hi), 0).rgb, texelFetch(InSampler, min(i + 1, hi), 0).rgb, f.x), f.y);
        px = ivec2(q + 0.5);
    } else {
        c = texelFetch(InSampler, px, 0).rgb;
    }
    if (cam.w < 0.5 || t < -LEAD - 20.0 || t > END + 40.0) {
        fragColor = vec4(c, 1.0);
        return;
    }
    // the dust is small: take it from the neighbours that are as far away as this
    // pixel, or there is a dark rim round everything that stands before it
    vec2 at = (vec2(px) + 0.5) / OutSize, o = 1.0 / vec2(textureSize(AirSampler, 0));
    float here = 1.0 / length(surface(DepthSampler, at)), sum = 0.0;
    vec3 a = vec3(0.0);
    for (int i = 0; i < 9; i++) {
        vec2 q = clamp(at + o * 1.3 * vec2(i % 3 - 1, i / 3 - 1), vec2(0.001), vec2(0.999));
        float w = (i == 4 ? 2.0 : 1.0) / (0.002 + abs(1.0 / length(surface(DepthSampler, q)) - here));
        a += texture(AirSampler, q).rgb * w;
        sum += w;
    }
    a /= sum;
    a *= a;
    float run = 1.0 - smoothstep(END, END + 1.0, t);            // it ends with the last shot
    c = mix(c, c * a.b + DUSTY * a.r, run);
    c += (dither(gl_FragCoord.xy) - 0.5) / 255.0;
    // closes in three ticks, opens on the hit; at the end the other way round
    float open = t < 0.0 ? smoothstep(0.0, 3.0, -LEAD - 6.0 - t) + smoothstep(-LEAD - 0.5, -LEAD + 1.0, t)
                         : 1.0 - smoothstep(END - 0.5, END, t) * (1.0 - smoothstep(END + 4.0, END + 10.0, t));
    fragColor = vec4(c * clamp(open, 0.0, 1.0), 1.0);
}
