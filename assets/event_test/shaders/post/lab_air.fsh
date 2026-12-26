#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:lab.glsl>
uniform sampler2D DepthSampler;
// the dust in the lab: beams stand in it where a pane is gone
void main() {
    fragColor = pack(vec3(0.0));
    if (cam.w < 0.5 || labOn() <= 0.0 || inLab(cam.xyz) < 0.5) {
        return;
    }
    vec3 rd = rayDir(texCoord), ro = cam.xyz;
    float far = min(length(surface(DepthSampler, texCoord)), 34.0);
    const int N = 18;
    float jit = dither(gl_FragCoord.xy + fract(now() * 0.7) * 50.0), st = far / float(N), t = st * jit;
    Crack c[CRACKS];
    for (int k = 0; k < CRACKS; k++) {
        c[k] = crackAt(k);
    }
    float sum = 0.0;
    for (int i = 0; i < N; i++, t += st) {
        vec3 P = ro + rd * t;
        float r = length(P.xz);
        if (r < 6.5) {
            continue;
        }
        float dust = 0.35 + 1.3 * noise(P * 0.45 - vec3(0.004, 0.010, 0.003) * now());
        for (int k = 0; k < CRACKS; k++) {
            if (c[k].power <= 0.0) {
                continue;
            }
            vec3 d = P - c[k].at;
            float l = length(d), g = gap(c[k], d / l, 0.02);
            if (g > 0.08) {
                sum += g * c[k].power * dust * reach(P, c[k].at, 26) * st / (1.0 + l * 0.12 + l * l * 0.006);
            }
        }
    }
    fragColor = pack(RAY * sum * 0.046 * labOn());
}
