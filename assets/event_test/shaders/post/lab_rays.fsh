#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#include <event_test:fx.glsl>
#include <event_test:lab.glsl>
uniform sampler2D DepthSampler;
uniform sampler2D MapSampler;
// The light of the three cracks, small (1280 x 720, whatever the window is)
// because the rays are what costs. lab.fsh blends these pixels up again.
// Red, green = light, 16 bits. Alpha, lowest 3 bits = what it is: 0 outside, 1 2 3
// the room, on a plane across x y z, 4 the crystal, 5 the glass seen from the side.
// Blue and the other 5 bits = which plane (planeOf), so that only pixels of one
// surface get blended.
// Above it in the same picture is the dust, 480 x 270: a pass of its own would cost
// the game more than the dust does.
const float WIDE = 1.6;                 // how soft at least, in pixels of this target
vec3 under(vec2 px, float d, vec2 full) {
    vec4 q = ivp * vec4(px / full * 2.0 - 1.0, RIG_Z(d), 1.0);
    return q.xyz / q.w;
}
float deep(ivec2 p) { return texelFetch(DepthSampler, p, 0).r; }
// depth as the card stores it runs straight across a flat surface: the side that
// goes on straight is the pixel's own surface, also right at an edge
float slope(ivec2 p, ivec2 o, float d) {
    float a = deep(p - o), b = deep(p + o);
    return abs(2.0 * a - deep(p - 2 * o) - d) < abs(2.0 * b - deep(p + 2 * o) - d) ? d - a : b - d;
}
// the dust in the lab: beams stand in it where a pane is gone
// 16 starting points in a 4 x 4 pattern: lab.fsh blends exactly those away
float two(vec2 a) { a = floor(a); return fract(a.x * 0.5 + a.y * a.y * 0.75); }
void dust(vec2 uv) {
    fragColor = pack(vec3(0.0));
    if (labA.x <= 0.0 || inLab(cam.xyz) < 0.5) {
        return;
    }
    vec3 rd = rayDir(uv), ro = cam.xyz;
    float far = min(length(surface(DepthSampler, uv)), 34.0);
    const int N = 13;
    float jit = two(gl_FragCoord.xy * 0.5) * 0.25 + two(gl_FragCoord.xy) + 0.03, st = far / float(N), t = st * jit;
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

void main() {
    if (gl_FragCoord.y > SMALL.y) {
        fragColor = vec4(0.0);
        if (gl_FragCoord.x < DUST.x) {
            dust((gl_FragCoord.xy - vec2(0.0, SMALL.y)) / DUST);
        }
        return;
    }
    fragColor = vec4(0.0);
    if (labA.x <= 0.0) {
        return;
    }
    // the target has a fixed size, the window any: take the middle of the nearest real pixel
    vec2 full = vec2(textureSize(DepthSampler, 0));
    ivec2 p = ivec2(gl_FragCoord.xy / SMALL * full);
    float d0 = deep(p);
    vec2 c = vec2(p) + 0.5;
    vec3 rel = under(c, d0, full), P = cam.xyz + rel;
    float dist = length(rel);
    if (!(dist < 300.0) || inLab(P + rel / dist * 0.05) < 0.5) {
        return;
    }
    vec3 ex = under(c + vec2(1.0, 0.0), d0 + slope(p, ivec2(1, 0), d0), full) - rel;
    vec3 ey = under(c + vec2(0.0, 1.0), d0 + slope(p, ivec2(0, 1), d0), full) - rel;
    vec3 n = normalize(cross(ex, ey)), view = rel / dist;
    n = dot(n, view) > 0.0 ? -n : n;
    // how much of the surface a pixel covers: across, and along the line of sight
    float px = length(cross(ey, view)) * full.y / SMALL.y * WIDE, flat1 = max(-dot(n, view), 0.03);
    vec3 far = view + n * flat1;
    far *= 0.4 * px / flat1 / max(length(far), 1e-3);
    float r = length(P.xz), sum = 0.0;
    bool stone = r < 7.2, glass = r > 9.3 && r < 10.75 && P.y > -8.5 && P.y < -1.5 && abs(n.y) < 0.5;
    vec3 at = P + n * (0.015 + dist * 0.0010);
    for (int k = 0; k < CRACKS && !glass; k++) {
        Crack q = crackAt(k);
        vec3 d = P - q.at;
        float l = length(d), lam = -dot(n, d) / l;
        if (q.power <= 0.0) {
            continue;
        }
        if (stone) {
            sum += q.power * 2.6 * exp(-l * 0.7);        // the stone round the crack is lit through
            continue;
        }
        float soft = max(px, length(cross(far, d)) / l), g = lam > 0.0 ? gap(q, d / l, soft / l) : 0.0;
        if (g > 0.0) {
            sum += q.power * g * (0.25 + 0.75 * lam) * reach(at, q.at, 40, soft) * 12.0 / (1.0 + l * 0.10 + l * l * 0.009);
        }
    }
    float v = clamp(sum / 32.0, 0.0, 1.0) * 255.0;
    fragColor.r = floor(v) / 255.0;
    fragColor.g = fract(v);
    vec3 a = abs(n);
    int axis = a.x > a.y && a.x > a.z ? 0 : a.y > a.z ? 1 : 2;
    int plane = int(planeOf(P)[axis] + 0.5) & 8191;      // rounded: block and pixel planes come out exact
    fragColor.b = float(plane >> 5) / 255.0;
    fragColor.a = float((stone ? 4 : glass ? 5 : 1 + axis) + (plane & 31) * 8) / 255.0;
}
