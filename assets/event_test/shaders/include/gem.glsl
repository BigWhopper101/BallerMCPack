#ifndef EVENT_TEST_GEM_GLSL
#define EVENT_TEST_GEM_GLSL
// The inside of the crystal: a closed cut stone, ray traced from within. Every
// facet is a mirror, so its own edges and its light repeat into the distance.
const int FACETS = 20;
const int BOUNCES = 7;

vec4 facet(int i) {
    float k = float(i);
    float a, tilt, d;
    if (i < 7) {            // long sides
        a = k * 0.8976 + 0.21 * sin(k * 5.1);
        tilt = 0.05 * sin(k * 3.7);
        d = 30.0 + 4.0 * sin(k * 2.3);
    } else if (i < 13) {    // crown
        a = (k - 7.0) * 1.0472 + 0.35 + 0.17 * sin(k * 4.3);
        tilt = 0.62 + 0.16 * sin(k * 7.7);
        d = 43.0 + 5.0 * sin(k * 1.9);
    } else {                // pavilion
        a = (k - 13.0) * 0.8976 + 0.1 * sin(k * 6.1);
        tilt = -0.70 + 0.14 * sin(k * 5.3);
        d = 41.0 + 5.0 * sin(k * 3.1);
    }
    return vec4(cos(a) * cos(tilt), sin(tilt), sin(a) * cos(tilt), d);
}

// light in the stone along one stretch of ray: the core, burning in the middle
vec3 coreGlow(vec3 ro, vec3 rd, float len, float power) {
    float t = clamp(-dot(ro, rd), 0.0, len);
    float d = length(ro + rd * t);
    return vec3(1.0, 0.86, 0.95) * power * 1.6 / (0.35 + d * d * 0.55) + vec3(0.72, 0.22, 0.80) * power * 0.55 / (1.0 + d * 0.55 + d * d * 0.05);
}

// what shines in from outside when a ray leaves through a facet: tall soft
// lights in the dark, as in a photograph of a cut stone
float softbox(vec3 d, vec3 at, vec2 size) {
    vec3 x = normalize(cross(at, vec3(0.13, 1.0, 0.07))), y = cross(x, at);
    float z = dot(d, at);
    vec2 q = abs(vec2(dot(d, x), dot(d, y)) / max(z, 0.01)) / size;
    // brighter to one end, so a reflection has a shape instead of a white bar
    float grad = 0.12 + 0.88 * pow(clamp(0.5 + 0.5 * dot(d, y) / max(z, 0.01) / size.y, 0.0, 1.0), 2.2);
    return z > 0.0 ? smoothstep(1.25, 0.75, max(q.x, q.y)) * grad : 0.0;
}
float outside(vec3 d) {
    float s = softbox(d, vec3(0.602, 0.522, 0.604), vec2(0.16, 0.75)) * 2.6;
    s += softbox(d, vec3(-0.812, 0.171, 0.558), vec2(0.10, 0.95)) * 1.5;
    s += softbox(d, vec3(0.103, -0.310, -0.945), vec2(0.42, 0.14)) * 1.2;
    s += softbox(d, vec3(-0.334, 0.858, -0.390), vec2(0.30, 0.30)) * 2.0;
    s += softbox(d, vec3(0.768, -0.512, -0.384), vec2(0.07, 0.6)) * 1.8;
    s += softbox(d, vec3(-0.451, -0.797, 0.402), vec2(0.5, 0.10)) * 1.0;
    return s + 0.10 * smoothstep(-0.4, 1.0, d.y);
}

vec3 gem(vec3 ro, vec3 rd, float power, float beat, float pix) {
    vec3 col = vec3(0.0), tint = vec3(1.0);
    float path = 0.0;
    int last = -1;
    for (int b = 0; b < BOUNCES; b++) {
        float t = 1e9;
        int hit = -1;
        vec3 n = vec3(0.0);
        for (int i = 0; i < FACETS; i++) {
            vec4 f = facet(i);
            float v = dot(rd, f.xyz);
            if (v > 1e-4 && i != last) {
                float h = (f.w - dot(ro, f.xyz)) / v;
                if (h < t) {
                    t = h;
                    hit = i;
                    n = f.xyz;
                }
            }
        }
        if (hit < 0) {
            break;
        }
        t = max(t, 0.0);
        vec3 p = ro + rd * t;
        float e = 1e9;          // distance to the nearest edge of this facet
        for (int i = 0; i < FACETS; i++) {
            if (i != hit) {
                vec4 f = facet(i);
                float s = length(cross(f.xyz, n));
                e = min(e, (f.w - dot(p, f.xyz)) / max(s, 0.2));
            }
        }
        e = max(e, 0.0);
        path += t;
        col += tint * coreGlow(ro, rd, t, power);
        float c = clamp(dot(rd, n), 0.0, 1.0);

        // the stone itself: clouds, and flaws that catch the core's light
        float vein = b < 3 ? fbm(p * 0.11 + float(hit) * 7.0, 4) : 0.45;
        float flaw = b < 2 ? smoothstep(0.022, 0.0, abs(fbm(p * vec3(0.05, 0.09, 0.05) + float(hit) * 3.0, 4) - 0.47)) : 0.0;
        float lit = max(dot(p, n), 0.0) / (length(p) + 0.01) / (1.0 + dot(p, p) * 0.0012);
        float tone = 0.35 + 1.3 * hash1(vec3(float(hit) * 3.1, 4.0, 1.0));      // no two facets alike
        col += tint * mix(vec3(0.016, 0.009, 0.026), vec3(0.17, 0.060, 0.185), vein * vein * 2.2) * (0.12 + 2.3 * lit * power) * tone * tone;
        col += tint * vec3(0.95, 0.55, 0.85) * flaw * 0.05 * lit * power;

        // light from outside, only inside the critical angle, split by colour
        float out3 = smoothstep(0.76, 0.86, c);
        if (out3 > 0.0) {
            vec3 tr = vec3(outside(refract(rd, -n, 1.52)), outside(refract(rd, -n, 1.56)), outside(refract(rd, -n, 1.60)));
            col += tint * out3 * tr * vec3(1.0, 0.80, 1.0) * (0.34 + 0.42 * power);
        }
        // a polished edge is a thin bright bevel
        float w = 0.035 + path * pix * 0.7;
        col += tint * vec3(0.95, 0.78, 1.0) * smoothstep(w * 1.6, w * 0.4, e) * (0.05 + 0.30 * tone * lit * power);
        col += tint * vec3(0.26, 0.13, 0.28) * exp(-e / 0.9) * 0.10;

        float mirror = mix(0.62, 1.0, 1.0 - out3);
        tint *= mirror * mix(vec3(0.80, 0.60, 0.82), vec3(1.0), 0.35 + 0.65 * pow(1.0 - c, 2.0)) * exp(-t * vec3(0.0032, 0.0078, 0.0036));
        rd = reflect(rd, n);
        ro = p;
        last = hit;
    }
    return col;
}
#endif
