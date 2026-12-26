#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:lamps.glsl>
uniform sampler2D AirSampler;
uniform sampler2D MirrorSampler;
float blocked(vec3 rel, vec3 L, float len, float jit) {
    for (int i = 0; i < 12; i++) {
        float t = 0.10 + len * pow((float(i) + jit) / 12.0, 1.7);
        vec3 q = rel + L * t, p = toScreen(q);
        if (p.z < 0.05 || any(lessThan(p.xy, vec2(0.0))) || any(greaterThan(p.xy, vec2(1.0)))) {
            return 1.0;
        }
        float gap = length(q) - length(surface(DepthSampler, p.xy));
        if (gap > 0.05 + t * 0.03 && gap < 0.8 + t * 0.35) {
            return 0.10;
        }
    }
    return 1.0;
}
void main() {
    vec3 scene = texelFetch(InSampler, ivec2(texCoord * OutSize), 0).rgb;
    vec2 on = cue(0);
    if (cam.w < 0.5 || on.x < 0.0) {
        fragColor = pack(scene);
        return;
    }
    Surf s = surfAt(texCoord);
    float su = surge(), la = lampOn(), jit = dither(gl_FragCoord.xy + fract(now() * 0.7) * 30.0);
    float k = ease(on.x / 40.0) * (cue(1).x > 0.0 ? 1.0 - ease(cue(1).x / max(cue(1).y, 1.0)) : 1.0);
    vec3 c = scene;
    if (s.dist < 300.0) {
        // corners are darker than Minecraft draws them
        float ao = 0.0;
        for (int i = 0; i < 8; i++) {
            float a = (float(i) + jit) * 2.39996, r = (0.12 + 0.88 * float(i) / 8.0) * 0.9;
            vec2 o = vec2(cos(a), sin(a)) * r / max(s.dist, 0.6) * vec2(OutSize.y / OutSize.x, 1.0) * 0.8;
            vec3 v = surface(DepthSampler, clamp(texCoord + o, 0.0, 1.0)) - s.rel;
            float l = length(v);
            ao += max(dot(v / max(l, 1e-3), s.n) - 0.08, 0.0) * smoothstep(2.2, 0.4, l);
        }
        float dim = cue(7).x > 0.0 ? mix(1.0, cue(7).y / 100.0, ease(cue(7).x / 30.0)) : 1.0;
        c = scene * mix(1.0, (1.0 - 0.75 * ao / 8.0 * 1.6) * dim, k);

        vec3 albedo = scene / max(luma(scene), 0.05) * mix(0.09, 0.38, clamp(luma(scene) * 2.0, 0.0, 1.0));
        float stone = inCrystal(s.P);
        vec3 to = vec3(0.0, clamp(s.P.y, -17.0, 19.0), 0.0) - s.P;
        float d = length(to);
        vec3 L = to / d;
        if (stone < 0.5) {
            float lam = max(dot(s.n, L), 0.0) * 0.9 + 0.06;
            float sh = blocked(s.rel + s.n * (0.02 + s.dist * 0.0015), L, min(max(d - 6.5, 0.3), 9.0), jit);
            float x = max(d - 6.0, 0.0);
            c += albedo * STONE * su * lam * sh * 3.1 / (1.0 + x * 0.22 + x * x * 0.030);
        } else {
            // the crystal itself: light from the inside, stronger at its edges
            float rim = pow(1.0 - abs(dot(s.n, s.rel / s.dist)), 2.0);
            float vein = fbm(s.P * vec3(0.35, 0.16, 0.35) + vec3(0.0, now() * 0.01, 0.0), 4);
            c += stone * scene * su * (0.9 + 3.6 * vein * vein) + stone * STONE * su * (0.05 + 0.22 * rim) * vein;
        }
        for (int i = 0; i < LAMPS && la > 0.0; i++) {
            vec3 q = s.P - lampAt(i);
            float r = length(q), a = dot(q / r, lampDir(i));
            float beam = smoothstep(0.955, 0.992, a);
            float lam = max(dot(s.n, -q / r), 0.0);
            c += albedo * RED * la * lam * (beam * 6.5 + 0.05) / (1.0 + r * 0.08 + r * r * 0.010);
        }
        vec4 m = texture(MirrorSampler, texCoord);
        vec3 mir = m.rgb * m.rgb * 2.0;
        c = c * (1.0 - min(m.a * 1.4, 0.75)) + mir * m.a;
    }
    c += unpack(texture(AirSampler, texCoord)) * k;
    fragColor = pack(c);
}
