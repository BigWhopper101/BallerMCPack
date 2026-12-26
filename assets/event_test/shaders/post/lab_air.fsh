#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#include <event_test:fx.glsl>
#include <event_test:lab.glsl>
uniform sampler2D DepthSampler;
uniform sampler2D MapSampler;
// the dust in the lab: beams stand in it where a pane is gone
void main() {
    fragColor = pack(vec3(0.0));
    if (labA.x <= 0.0 || inLab(cam.xyz) < 0.5) {
        return;
    }
    vec3 rd = rayDir(texCoord), ro = cam.xyz;
    float far = min(length(surface(DepthSampler, texCoord)), 34.0);
    const int N = 13;
    float jit = dither(gl_FragCoord.xy + fract(now() * 0.7) * 50.0), st = far / float(N), t = st * jit;
    Crack c[CRACKS];
    for (int k = 0; k < CRACKS; k++) {
        c[k] = crackAt(k);
    }
    float sum = 0.0;
    for (int i = 0; i < N; i++, t += st) {
        vec3 P = ro + rd * t;
        float r = length(P.xz), s = 0.0;
        if (r < 6.5) {
            continue;
        }
        for (int k = 0; k < CRACKS; k++) {
            vec3 d = P - c[k].at;
            float o = dot(d, c[k].outward);
            vec2 q = vec2(dot(d, c[k].along), d.y) / o;
            if (c[k].power <= 0.0 || o < 0.2 || max(abs(q.x), abs(q.y)) >= MAP_WIDE) {
                continue;
            }
            vec3 m = texelFetch(MapSampler, ivec2((q / MAP_WIDE * 0.5 + 0.5) * MAP) + ivec2(k * int(MAP), 0), 0).rgb;
            float l = length(d);
            if (l < m.b * 40.0) {
                s += m.r * c[k].power * (r > 10.3 ? m.g : 1.0) / (1.0 + l * 0.12 + l * l * 0.006);
            }
        }
        if (s > 0.0) {
            sum += s * (0.35 + 1.3 * noise(P * 0.45 - vec3(0.004, 0.010, 0.003) * now())) * st;
        }
    }
    fragColor = pack(RAY * sum * 0.046 * labA.x);
}
