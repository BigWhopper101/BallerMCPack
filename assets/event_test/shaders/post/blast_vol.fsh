#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 22
#include <event_test:fx.glsl>
#include <event_test:blast.glsl>
uniform sampler2D DepthSampler;
// The fireball, its stem and the dust on the ground, marched at low size.
// rgb = square root of light / 8, a = how much it covers.
const mat3 TURN = mat3(0.00, 0.80, 0.60, -0.80, 0.36, -0.48, -0.60, -0.48, 0.64);
float billow(vec3 p, int oct) {
    p = TURN * p;                       // off the axes, or the noise shows its grid
    float a = 0.5, s = 0.0;
    for (int i = 0; i < oct; i++) {
        s += a * abs(noise(p) * 2.0 - 1.0);
        p = TURN * p * 2.07 + 11.3;
        a *= 0.5;
    }
    return s;
}
// x = how deep inside the smoke (0 = its skin), y = warmth
vec2 cloud(vec3 P, Blast b, int oct) {
    vec3 q = P - b.C;
    float R = b.R, late = smoothstep(0.7, 5.5, b.t);
    // the cap: a ball that turns into a rolling ring
    float ring = R * 0.62 * late;
    float rr = length(q.xz);
    vec2 v = vec2(rr - ring, q.y * mix(1.0, 1.15, late));
    float body = length(v) / (R * mix(1.0, 0.56, late));
    body = min(body, length(vec2(rr, q.y * 1.7 - R * 0.25 * late)) / (R * 0.92));
    float d = 1.0 - body;
    vec2 stem = vec2(0.0);
    float lift = b.C.y, e = -9.0, k = 0.0;
    if (lift > 1.0 && P.y < b.C.y && P.y > -b.S * 0.12) {
        k = clamp(P.y / lift, 0.0, 1.0);
        float r = R * (0.21 + 0.30 * exp(-k * 7.0) + 0.16 * smoothstep(0.6, 1.0, k)) * smoothstep(0.02, 0.3, late);
        e = (r - rr) / R * 1.6;
    }
    if (max(d, e) < -0.75) {
        return vec2(max(d, e), 0.0);         // too far out for the noise to reach
    }
    float n, w;
    if (d >= e) {
        float roll = (1.5 * (1.0 - exp(-b.t * 0.35)) + b.t * 0.03) * exp(-dot(v, v) / (R * R * 0.9)) * late;
        v = mat2(cos(roll), -sin(roll), sin(roll), cos(roll)) * v;
        vec3 u = vec3(q.x / (rr + 0.01) * (v.x + ring), v.y, q.z / (rr + 0.01) * (v.x + ring)) / R;
        u += vec3(0.0, -b.t * 0.06, b.t * 0.03);
        n = billow(u * 2.4 + 3.7, oct) * 1.15 + 0.32 * billow(u * 7.5, max(oct - 2, 1));
        w = 1.12 + d * 0.45 - n * 1.75 + 0.42 * exp(-b.t * 1.8) + 1.0 * exp(-b.real * 7.0);
        // the underside and the inside of the ring stay hot the longest
        w += late * (0.42 * smoothstep(0.35, -0.5, q.y / R) * smoothstep(1.1, 0.5, rr / R) - 0.10);
    } else {
        d = e;
        vec3 u = vec3(P.x, P.y - b.t * b.S * 0.045, P.z) / (R * 0.42);
        n = billow(u * 1.7, oct) * 1.1 + 0.3 * billow(u * 5.5, max(oct - 2, 1));
        w = 0.72 + e * 0.6 - n * 1.5 + k * 0.25;
    }
    return vec2(d + (n - 0.52) * 0.85, clamp(w, 0.0, 1.2) * b.heat);
}
void main() {
    Blast b = blast();
    if (cam.w < 0.5 || b.t < 0.0 || b.t > 26.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 rd = rayDir(texCoord), ro = cam.xyz;
    float far = length(surface(DepthSampler, texCoord));
    vec3 col = vec3(0.0);
    float tr = 1.0;
    float jit = dither(gl_FragCoord.xy + fract(now() * 0.61) * 40.0);

    // the ball of space the smoke can be in
    vec3 mid = b.C * 0.5;
    float rad = b.R * 1.75 + b.C.y * 0.5;
    vec3 oc = ro - mid;
    float B = dot(oc, rd), D = B * B - dot(oc, oc) + rad * rad;
    if (D > 0.0) {
        float t = max(-B - sqrt(D), 0.0), z = min(-B + sqrt(D), far), R = b.R;
        t += R * 0.03 * jit;
        vec3 sun = normalize(vec3(0.35, 0.85, -0.25));
        for (int i = 0; i < 80 && t < z && tr > 0.02; i++) {
            vec3 P = ro + rd * t;
            vec2 c = cloud(P, b, 5);
            float st = clamp(-c.x * R * 0.6, R * 0.022, R * 0.4);
            if (c.x > 0.0) {
                float k = 1.0 - exp(-smoothstep(0.0, 0.14, c.x) * st * 34.0 / R);
                // smoke: lit from above, and from below by its own fire
                float open = clamp((c.x - cloud(P + sun * R * 0.13, b, 3).x) * 2.6 + 0.25, 0.0, 1.0);
                float under = clamp((c.x - cloud(P + (b.C * 0.75 - P) * 0.16, b, 3).x) * 2.2 + 0.35, 0.0, 1.0);
                vec3 smoke = vec3(0.30, 0.27, 0.29) * (0.10 + 0.95 * open * open);
                smoke += vec3(0.95, 0.30, 0.27) * under * (0.07 + 0.50 * b.heat * b.heat);
                float hot = c.y * (1.0 - 0.35 * smoothstep(0.0, 6.0, b.t));
                col += tr * k * (smoke + fire(hot) * (0.9 + 0.9 * b.heat));
                tr *= 1.0 - k;
            }
            t += st;
        }
    }
    // dust thrown out along the ground
    float rg = b.shock * 0.55 / (1.0 + b.t * 0.10), h = b.S * (0.02 + 0.03 * ease(b.t / 4.0));
    if (b.S > 90.0) {
        float a = 0.0, z = min(far, b.S * 3.0), st = 0.0;
        // only near the ground: clip to a slab
        float y0 = -b.S * 0.12, y1 = h * 2.4;
        if (abs(rd.y) > 1e-4) {
            float ta = (y0 - ro.y) / rd.y, tb = (y1 - ro.y) / rd.y;
            a = max(a, min(ta, tb));
            z = min(z, max(ta, tb));
        }
        // and to the outside of the ring, so the steps stay short
        float rw = rg + rg * 0.12 + b.S * 0.075, qa = max(dot(rd.xz, rd.xz), 1e-5), qb = dot(ro.xz, rd.xz);
        float qd = qb * qb - qa * (dot(ro.xz, ro.xz) - rw * rw);
        a = max(a, (-qb - sqrt(max(qd, 0.0))) / qa);
        z = qd < 0.0 ? a : min(z, (-qb + sqrt(max(qd, 0.0))) / qa);
        const int M = 34;
        st = (z - a) / float(M);
        float t = a + st * jit;
        for (int i = 0; i < M && t < z && tr > 0.02; i++, t += st) {
            vec3 P = ro + rd * t;
            float r = length(P.xz);
            float e = 1.0 - abs(r - rg) / (rg * 0.12 + b.S * 0.075);
            if (e > -0.98) {
                vec3 u = vec3(P.x, P.y * 1.2, P.z) / (b.S * 0.075) - vec3(P.x, 0.0, P.z) / max(r, 1.0) * b.t * 0.9;
                float n = billow(u, 4), hill = max(P.y, 0.0) / h;
                float x = e - hill * 0.55 + (n - 0.45) * 1.9;
                float d = smoothstep(0.0, 0.6, x) * smoothstep(-0.98, 0.1, e);
                float k = 1.0 - exp(-d * st * 34.0 / b.S * exp(-b.t * 0.30));
                float li = b.light / (1.0 + r * r / (b.S * b.S * 0.07)) * clamp(1.25 - x * 0.9 + hill * 0.3, 0.15, 1.3);
                col += tr * k * (vec3(0.060, 0.052, 0.050) + vec3(0.62, 0.38, 0.34) * li * 0.62);
                tr *= 1.0 - k;
            }
        }
    }
    col = sqrt(clamp(col / 8.0, 0.0, 1.0));
    fragColor = vec4(col + (jit - 0.5) / 255.0, 1.0 - tr);
}
