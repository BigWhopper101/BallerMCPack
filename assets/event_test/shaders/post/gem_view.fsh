#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 14
#include <event_test:fx.glsl>
#include <event_test:gem.glsl>
#include <event_test:hole.glsl>
// The stone seen from the player's eye, and the hole that opens in it.
// cue 0 = start, 3 = beat clock, 5 and 7 = the hole (hole.glsl)

// the glowing ring of stone around the hole, r in horizon radii
vec3 disc(vec3 p, float r, vec3 rd, float t) {
    float a = atan(p.z, p.x), w = 2.6 / pow(r, 1.5);
    float s = a + t * w;
    vec3 q = vec3(cos(s) * r, r * 2.4, sin(s) * r);
    float n = fbm(vec3(q.x * 0.8, r * 4.0, q.z * 0.8), 4);
    float fine = noise(vec3(q.x * 2.2, r * 24.0, q.z * 2.2));
    float body = smoothstep(2.2, 3.0, r) * smoothstep(8.5, 3.6, r);
    float x = body * (0.15 + 2.6 * n * n + 0.45 * fine * n);
    // the side that comes at you is brighter
    float side = dot(normalize(cross(vec3(0.0, 1.0, 0.0), p)), rd);
    float boost = pow(clamp(1.0 - 0.45 * side / sqrt(r * 0.45), 0.25, 2.0), 2.2);
    float hot = clamp(1.25 - (r - 2.4) * 0.17, 0.0, 1.0);
    vec3 c = mix(vec3(0.24, 0.07, 0.30), vec3(1.0, 0.46, 0.56), smoothstep(0.15, 0.6, hot));
    c = mix(c, vec3(1.0, 0.92, 0.88), smoothstep(0.55, 1.0, hot));
    return c * x * x * boost * (0.14 + 0.62 * hot * hot);
}
void main() {
    vec2 go = cue(0);
    if (cam.w < 0.5 || go.x < 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 rd = rayDir(texCoord), ro = cam.xyz;
    float pix = length(rayDir(texCoord + vec2(0.0, 1.0 / OutSize.y)) - rd);
    vec2 bt = cue(3);
    float beat = bt.x > 0.0 ? bt.x / 9.375 : 0.9;
    float power = 0.75 + 0.45 * exp(-fract(beat) * 3.0);

    // light falls round the hole before it reaches the stone
    vec3 add = vec3(0.0);
    float pass = 1.0, rs = horizon();
    if (rs > 0.01) {
        vec3 p = (ro - HOLE) / rs, v = rd;
        float far = 16.0, b = dot(p, v), d2 = dot(p, p);
        float disc2 = b * b - d2 + far * far;
        if (disc2 > 0.0 && (d2 < far * far || b < 0.0)) {
            p += v * max(-b - sqrt(disc2), 0.0);
            vec3 hv = cross(p, v);
            float h2 = dot(hv, hv), t = go.x * 0.05;
            // the disc lies a little tilted
            mat3 tilt = mat3(0.990, 0.139, 0.0, -0.138, 0.982, 0.130, 0.018, -0.129, 0.991);
            for (int i = 0; i < 90; i++) {
                float r2 = dot(p, p), r = sqrt(r2);
                if (r < 1.0) {
                    pass = 0.0;
                    break;
                }
                float st = clamp(r * 0.13, 0.045, 1.1);
                vec3 a = tilt * p;
                v += -1.5 * h2 * p / (r2 * r2 * r) * st;
                p += v * st;
                vec3 e = tilt * p;
                if (a.y * e.y < 0.0) {
                    vec3 c = mix(a, e, a.y / (a.y - e.y));
                    float rr = length(c);
                    if (rr > 2.0 && rr < 8.6) {
                        vec3 d = disc(c, rr, normalize(tilt * v), t);
                        add += pass * d;
                        pass *= 1.0 - clamp(luma(d) * 0.7, 0.0, 0.85);
                    }
                }
                if (r > far && dot(p, v) > 0.0) {
                    break;
                }
            }
            rd = normalize(v);
            ro = HOLE + p * rs;
        }
        power *= 1.0 - 0.45 * clamp(rs / 2.0, 0.0, 1.0);      // it drinks the light of the stone
    }
    vec3 col = add;
    if (pass > 0.01) {
        float a = go.x * 0.0011;
        mat2 r = mat2(cos(a), -sin(a), sin(a), cos(a));
        ro *= 0.62;
        ro.xz = r * ro.xz;
        rd.xz = r * rd.xz;
        col += pass * gem(ro, rd, power, beat, pix);
    }
    vec2 z = cue(7);
    if (z.x > 0.0) {
        col *= 1.0 - smoothstep(0.75, 1.0, z.x / max(z.y, 1.0));
    }
    fragColor = pack(col);
}
