#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:lamps.glsl>
uniform sampler2D DepthSampler;
// light caught by the steam: the crystal's glow and the turning beams
void main() {
    float su = surge(), la = lampOn();
    if (cam.w < 0.5 || cue(0).x < 0.0) {
        fragColor = pack(vec3(0.0));
        return;
    }
    vec3 rd = rayDir(texCoord), ro = cam.xyz;
    float far = min(length(surface(DepthSampler, texCoord)), 60.0);
    float jit = dither(gl_FragCoord.xy + fract(now() * 0.7) * 50.0);
    vec2 sc = cue(6);
    float thick = sc.x > NEVER ? sc.y / 100.0 * ease(sc.x / 60.0) : 0.35;
    const int N = 26;
    float st = far / float(N), t = st * jit, tr = 1.0;
    vec3 col = vec3(0.0), drift = vec3(0.004, 0.022, 0.003) * now();
    for (int i = 0; i < N; i++, t += st) {
        vec3 P = ro + rd * t;
        float fog = fbm(P * 0.16 - drift, 3);
        fog = (0.25 + 1.9 * fog * fog * 1.8) * exp(-abs(P.y - 21.0) * 0.04) * thick;
        vec3 l = vec3(0.0);
        // the crystal is a tall light
        float d = length(P - vec3(0.0, clamp(P.y, -17.0, 19.0), 0.0));
        l += STONE * su * 0.95 / (1.0 + max(d - 6.0, 0.0) * 0.30 + pow(max(d - 6.0, 0.0), 2.0) * 0.035);
        for (int k = 0; k < LAMPS && la > 0.0; k++) {
            vec3 q = P - lampAt(k);
            float r = length(q);
            float c = dot(q / r, lampDir(k));
            l += RED * la * (smoothstep(0.970, 0.998, c) * 2.2 + smoothstep(0.80, 0.98, c) * 0.10) / (1.0 + r * 0.13);
            l += RED * la * 0.16 / (0.03 + r * r * 3.0);
        }
        float k2 = fog * 0.032 * st;
        col += tr * l * k2;
        tr *= exp(-k2 * 0.7);
    }
    fragColor = pack(col + (jit - 0.5) * 0.004);
}
