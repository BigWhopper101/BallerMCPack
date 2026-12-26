#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 8
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>

// SCAN: the power is out. The only light is the crystal's pulse, and the pulse
// is what draws the building: a cloud of measured points and bare outlines.
// cue 0 = lights out (value: ticks to fade), 1..4 = pulses, 5 = lights back.
float dots(vec2 q, float id, float n, float px) {
    q *= n;
    vec2 c = floor(q);
    float s = 0.0, r = max(px * n * 0.70, 0.11);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 k = c + vec2(x, y);
            vec3 h = hash3(vec3(k, id + n * 7.0));
            s += smoothstep(r, r * 0.3, length(q - k - 0.1 - 0.8 * h.xy)) * (0.25 + 1.5 * h.z * h.z);
        }
    }
    return min(s, 1.6);
}

void main() {
    vec3 scene = texelFetch(InSampler, ivec2(texCoord * OutSize), 0).rgb;
    vec2 off = cue(0);
    if (cam.w < 0.5 || off.x < 0.0) {
        fragColor = pack(scene);
        return;
    }
    Surf s = surfAt(texCoord);
    float d = axisDist(s.P);
    vec3 rd = s.rel / s.dist;

    // the lights stutter, then go
    float k = clamp(off.x / max(off.y, 1.0), 0.0, 1.0);
    float lamps = (1.0 - k) * step(0.35, hash1(vec3(floor(off.x * 0.7), 3.0, 1.0))) + step(off.x, 1.0);
    vec2 back = cue(5);
    if (back.x > 0.0) {
        lamps = max(lamps, ease(back.x / max(back.y, 1.0)));
    }
    lamps = clamp(lamps, 0.0, 1.0);

    float slope = max(abs(dot(s.n, rd)), 0.12);
    float fp = s.px / slope;
    float lod = clamp(log2(1.0 / max(fp * 2.6, 0.001)), 1.0, 5.99);
    float n = exp2(clamp(floor(lod), 1.0, 5.0));
    vec2 q = faceUV(s.P + 100.0, s.n);
    float id = faceId(s.P, s.n);
    float cloud = mix(dots(q, id, n, fp), dots(q, id, n * 2.0, fp), clamp(lod - floor(lod), 0.0, 1.0));
    float line = s.edge * smoothstep(70.0, 12.0, s.dist);
    // the light comes from the crystal: faces turned to it catch more
    vec3 toCore = normalize(vec3(0.0, clamp(s.P.y, -17.0, 17.0), 0.0) - s.P);
    float face = 0.12 + 0.88 * max(dot(s.n, toCore), 0.0);

    vec3 light = vec3(0.0);
    float beat = 0.0;
    for (int i = 1; i <= 4; i++) {
        vec2 c = cue(i);
        if (c.x < 0.0 || c.x > 260.0) {
            continue;
        }
        float r = c.x * 0.95 + 3.0, lead = r - d, amp = c.y / 511.0;
        float rough = (noise(s.P * 0.45) - 0.5) * 1.6;
        lead += rough;
        float front = lead > 0.0 ? exp(-lead * 0.30) : exp(lead * 6.0);
        float tail = lead > 0.0 ? exp(-lead * 0.028) * exp(-c.x / 95.0) : 0.0;
        beat = max(beat, exp(-c.x / 16.0) * amp);
        // the front is pale and hot, what it leaves behind cools down
        vec3 pale = mix(vec3(0.95, 0.80, 0.92), vec3(1.0, 0.97, 0.94), front);
        vec3 cool = mix(vec3(0.20, 0.17, 0.42), vec3(0.72, 0.58, 0.80), tail);
        light += amp * pale * front * (cloud * (0.8 + 3.6 * face) + line * 0.7 + 0.16 * face);
        light += amp * cool * tail * (cloud * (0.5 + 2.6 * face) + line * 0.30 + 0.05 * face);
        // the shell itself, where it crosses open air
        float b = dot(cam.xz, normalize(vec2(-rd.z, rd.x))), v = length(rd.xz), h2 = r * r - b * b;
        if (h2 > 0.0) {
            float m = -dot(cam.xz, rd.xz) / (v * v), w = sqrt(h2) / v;
            for (int e = -1; e <= 1; e += 2) {
                float t = m + float(e) * w;
                float y = cam.y + rd.y * t;
                if (t > 0.3 && t < s.dist && abs(y) < 40.0) {
                    light += amp * vec3(0.5, 0.36, 0.62) * 0.02 * min(r / sqrt(h2), 5.0) * smoothstep(0.15, 0.6, v) * exp(-c.x / 40.0)
                             * (0.4 + noise(vec3(cam + vec4(rd * t, 0.0)) * 0.8)) * smoothstep(40.0, 24.0, abs(y));
                }
            }
        }
    }
    // the crystal: dark glass that lights from inside on every beat
    float body = inCrystal(s.P);
    float vein = fbm(s.P * vec3(0.5, 0.22, 0.5) + vec3(0.0, -now() * 0.012, 0.0), 4);
    vein = smoothstep(0.42, 0.75, vein);
    float tex = 0.45 + luma(scene) * 3.0;
    vec3 core = mana(0.22 + 0.5 * beat + 0.3 * vein * (0.4 + beat)) * (0.05 + beat * 1.1) * (0.35 + 1.1 * vein) * tex * (0.55 + 0.45 * abs(dot(s.n, rd)));
    core += vec3(0.75, 0.45, 0.85) * line * (0.10 + 0.45 * beat);
    light = mix(light, core, body);

    fragColor = pack(mix(light, scene, lamps));
}
