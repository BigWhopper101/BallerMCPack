#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:lamps.glsl>
// what a wet floor mirrors: rgb = colour, a = how much of it
float wet(vec3 P, vec3 n) {
    vec2 w = cue(5);
    if (w.x < 0.0 || n.y < 0.9) {
        return 0.0;
    }
    float have = w.y / 100.0 * ease(w.x / 160.0);
    float f = fbm(vec3(P.x, floor(P.y * 2.0 + 0.5), P.z) * vec3(0.17, 1.0, 0.17), 4);
    return smoothstep(0.62, 0.70, f + have * 0.36) * 0.95 + 0.05 * have;
}
void main() {
    Surf s = surfAt(texCoord);
    float w = cam.w < 0.5 || s.dist > 90.0 ? 0.0 : wet(s.P, s.n);
    if (w < 0.02) {
        fragColor = vec4(0.0);
        return;
    }
    // ripples, very small
    vec3 r = vec3(noise(vec3(s.P.xz * 3.0, now() * 0.05)), 0.0, noise(vec3(s.P.zx * 3.0, now() * 0.05 + 9.0))) - vec3(0.5, 0.0, 0.5);
    vec3 n = normalize(vec3(0.0, 1.0, 0.0) + r * 0.016);
    vec3 rd = s.rel / s.dist, d = reflect(rd, n);
    float fr = 0.10 + 0.90 * pow(1.0 - max(dot(-rd, n), 0.0), 4.0);
    float jit = dither(gl_FragCoord.xy), t0 = 0.05, t = 0.0;
    vec3 col = vec3(0.0);
    float hit = 0.0;
    for (int i = 0; i < 34; i++) {
        t = 0.08 + 46.0 * pow((float(i) + jit) / 34.0, 1.9);
        vec3 q = s.rel + d * t, p = toScreen(q);
        if (p.z < 0.05 || any(lessThan(p.xy, vec2(0.0))) || any(greaterThan(p.xy, vec2(1.0)))) {
            break;
        }
        float gap = length(q) - length(surface(DepthSampler, p.xy));
        if (gap > 0.0 && gap < 0.4 + (t - t0) * 2.5) {
            for (int k = 0; k < 5; k++) {           // close in on it
                float m = (t0 + t) * 0.5;
                p = toScreen(s.rel + d * m);
                if (length(s.rel + d * m) > length(surface(DepthSampler, p.xy))) {
                    t = m;
                } else {
                    t0 = m;
                }
            }
            vec2 e = min(p.xy, 1.0 - p.xy);
            hit = smoothstep(0.0, 0.10, min(e.x, e.y));
            col = textureLod(InSampler, p.xy, 0.0).rgb;
            float q2 = axisDist(s.P + d * t);
            col += col * STONE * surge() * 2.0 / (1.0 + max(q2 - 6.0, 0.0) * 0.3);
            break;
        }
        t0 = t;
    }
    col = mix(vec3(0.012, 0.010, 0.012), col, hit);
    fragColor = vec4(sqrt(clamp(col * 0.5, 0.0, 1.0)), w * fr);
}
