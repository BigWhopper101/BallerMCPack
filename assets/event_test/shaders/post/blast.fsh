#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 22
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:blast.glsl>
uniform sampler2D VolSampler;
uniform sampler2D BurnSampler;
// What the explosion does to everything else: light with real shadows, the
// shock front bending the air, the pull before it, white, and what stays in
// your eyes afterwards.
vec4 volume(vec2 uv, float dist) {
    // four coarse pixels, only those at a like distance
    vec2 sz = vec2(textureSize(VolSampler, 0)), p = uv * sz - 0.5, f = fract(p);
    ivec2 i = ivec2(floor(p));
    vec4 s = vec4(0.0);
    float w = 0.0;
    for (int k = 0; k < 4; k++) {
        ivec2 o = ivec2(k & 1, k >> 1), c = clamp(i + o, ivec2(0), ivec2(sz) - 1);
        float dz = length(surface(DepthSampler, (vec2(c) + 0.5) / sz));
        float g = (o.x == 0 ? 1.0 - f.x : f.x) * (o.y == 0 ? 1.0 - f.y : f.y) + 0.002;
        g /= 0.02 + abs(dz - dist) / max(dist, 1.0);
        vec4 v = texelFetch(VolSampler, c, 0);
        s += vec4(v.rgb * v.rgb * 8.0, v.a) * g;
        w += g;
    }
    return s / w;
}
// is there something between this point and the light? walks the depth buffer
float shadow(vec3 rel, vec3 L, float len, float jit) {
    float sh = 1.0;
    for (int i = 0; i < 18; i++) {
        float t = len * pow((float(i) + jit) / 18.0, 2.0) + 0.12;
        vec3 q = rel + L * t, s = toScreen(q);
        if (s.z < 0.05 || any(lessThan(s.xy, vec2(0.0))) || any(greaterThan(s.xy, vec2(1.0)))) {
            break;
        }
        float d = length(surface(DepthSampler, s.xy)), z = length(q);
        float gap = z - d;
        if (gap > 0.06 + z * 0.004 && gap < 1.5 + t * 0.5) {
            sh = min(sh, 0.06);
        }
    }
    return sh;
}
void main() {
    vec2 uv = texCoord;
    vec3 raw = texelFetch(InSampler, ivec2(uv * OutSize), 0).rgb;
    if (cam.w < 0.5) {
        fragColor = pack(raw);
        return;
    }
    Blast b = blast();
    vec2 pull = cue(1), wh = cue(2);
    bool over = wh.x > 1.0;                 // full white: what follows has no blast in it
    vec3 rd0 = rayDir(uv);
    vec3 toC = b.C - cam.xyz;
    float dc = length(toC);

    // before: the picture is drawn towards the point, light goes with it
    float suck = 0.0;
    if (pull.x > 0.0 && b.t < 0.0) {
        suck = clamp(pull.x / max(pull.y, 1.0), 0.0, 1.0);
    }
    vec3 cs = toScreen(toC);
    if (suck > 0.0 && cs.z > 0.0) {
        vec2 v = (uv - cs.xy) * vec2(OutSize.x / OutSize.y, 1.0);
        float r = length(v);
        uv = cs.xy + (uv - cs.xy) * (1.0 + 0.5 * suck * suck * exp(-r * 2.4) + 0.10 * suck * suck * sin(r * 34.0 + pull.x * 0.9) * exp(-r * 3.0));
    }
    // after: a shell of squeezed air
    float ring = 0.0;
    if (!over && b.t >= 0.0 && b.t < 9.0) {
        float along = dot(toC, rd0), miss = sqrt(max(dc * dc - along * along, 0.0));
        float w = b.S * 0.030 + b.shock * 0.035;
        float x = (miss - b.shock) / w;
        float seen = length(surface(DepthSampler, uv));
        if (along > 0.0 && seen > along * 0.75 && dc > b.shock * 0.8) {
            ring = exp(-x * x) * exp(-b.t * 0.45);
            if (cs.z > 0.0) {
                uv += normalize(uv - cs.xy + 1e-5) * x * ring * 0.035;
            }
        }
    }
    uv = clamp(uv, vec2(0.5, 1.5) / OutSize, 1.0 - 0.5 / OutSize);      // never the rig row
    vec3 scene = texelFetch(InSampler, ivec2(uv * OutSize), 0).rgb;
    Surf s = surfAt(uv);
    bool sky = s.dist > 2000.0;
    float jit = dither(gl_FragCoord.xy);
    vec3 c = scene;

    if (suck > 0.0) {
        float dim = suck * suck;
        c *= mix(1.0, 0.06, dim);
        // the last light runs over the ground towards the middle
        float r = length(s.P), k = r * 0.10 + suck * suck * 26.0;
        float run = pow(0.5 + 0.5 * sin(k * 6.2832), 24.0) * exp(-r * 0.018);
        c += sky ? vec3(0.0) : (luma(scene) + 0.04) * vec3(1.0, 0.62, 0.78) * run * dim * 1.6;
        float miss = length(cross(toC, rd0));
        c += vec3(1.0, 0.86, 0.90) * dim * 0.9 / (1.0 + pow(miss / (0.4 + dc * 0.004), 2.0)) * step(dot(toC, rd0), s.dist);
    }
    if (!over && b.t >= 0.0 && b.t < 26.0) {
        float grey = luma(scene);
        vec3 hue = mix(vec3(1.0, 0.95, 0.93), vec3(1.0, 0.50, 0.42), ease(b.t * 0.5));
        if (sky) {
            // air lit from inside the blast
            float a = max(dot(rd0, normalize(toC)), 0.0);
            c = c * (1.0 + b.light * 0.05) + hue * b.light * (0.010 + 0.075 * pow(a, 6.0));
        } else {
            vec3 lp = b.C + vec3(0.0, b.R * 0.35, 0.0) - s.P;
            float ld = length(lp);
            vec3 L = lp / ld;
            float fall = 1.0 / (1.0 + ld * ld / (b.S * b.S * 0.09));
            float lam = max(dot(s.n, L), 0.0) * 0.85 + 0.15;
            float sh = shadow(s.rel + s.n * (0.03 + s.dist * 0.002), L, min(ld * 0.6, 26.0), jit);
            // texture of the ground, freed from the light it had
            vec3 albedo = scene / max(grey, 0.03) * mix(0.10, 0.42, clamp(grey * 2.2, 0.0, 1.0));
            c += albedo * hue * b.light * fall * lam * sh * 1.15;
            // the front passes over the ground
            float x = length(s.P) - b.shock;
            float skin = (x < 0.0 ? exp(x / (b.S * 0.05)) : exp(-x / (b.S * 0.006))) * exp(-b.t * 0.7);
            c += albedo * vec3(1.0, 0.80, 0.80) * skin * 2.4;
            // burnt black close by
            c *= 1.0 - 0.85 * smoothstep(b.R * 1.15, b.R * 0.5, length(s.P.xz)) * ease(b.t * 2.0);
        }
        c += vec3(0.9, 0.85, 0.88) * ring * ring * 0.16 * (sky ? 1.0 : 0.6);
        vec4 v = volume(uv, s.dist);
        // eyes adjust once you are in the fire, or it would be a white wall
        float in_ = smoothstep(1.25, 0.75, dc / b.R) * smoothstep(0.1, 0.4, b.t);
        v.rgb *= mix(1.0, 0.30, in_);
        c = c * (1.0 - v.a) + v.rgb;
        // the flash itself
        float miss = length(cross(toC, rd0)) / dc;
        c += vec3(1.0, 0.93, 0.92) * (7.0 * exp(-b.real * 16.0) + 1.5 * exp(-b.real * 3.0) / (1.0 + miss * miss * 30.0) * (dot(toC, rd0) > 0.0 ? 1.0 : 0.0));
    }
    if (wh.x > -8.0) {
        float up = ease((wh.x + 8.0) / 8.0), down = 1.0 - ease((wh.x - wh.y) / 60.0);
        float k = up * down;
        c = mix(c, vec3(2.6, 2.5, 2.5), k * k);
    }
    // what the flash burnt into the eye, in the colours that are missing
    float since = over ? (wh.x - wh.y) / 20.0 : b.real;
    if (b.t > 0.0 && since > 1.0) {
        float e = clamp(luma(unpack(texture(BurnSampler, texCoord))) * 0.35, 0.0, 1.0);
        e *= smoothstep(1.0, 2.6, since) * exp(-max(since - 2.6, 0.0) * 0.30);
        c = c * (1.0 - e * vec3(0.12, 0.40, 0.26)) + e * vec3(0.035, 0.004, 0.020);
    }
    fragColor = pack(c);
}
