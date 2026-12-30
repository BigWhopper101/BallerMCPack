#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D AirSampler;
// The picture with the energy and the dust in it, and black while the cameras
// change hands.
vec3 smoothly(vec2 q) {                 // Catmull-Rom: enlarged without going soft
    q -= 0.5;
    vec2 i = floor(q), f = q - i;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    vec4 wx = vec4(w0.x, w1.x, w2.x, w3.x), wy = vec4(w0.y, w1.y, w2.y, w3.y);
    ivec2 hi = ivec2(OutSize) - 1;
    vec3 sum = vec3(0.0);
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            sum += texelFetch(InSampler, clamp(ivec2(i) + ivec2(x - 1, y - 1), ivec2(0, 1), hi), 0).rgb * wx[x] * wy[y];
        }
    }
    return clamp(sum, 0.0, 1.0);
}
// the face under a pixel, from the nearer neighbour on each side
vec3 facing(vec2 at, vec3 rel) {
    vec2 o = 1.0 / vec2(textureSize(DepthSampler, 0));
    vec3 l = surface(DepthSampler, at - vec2(o.x, 0.0)) - rel, r = surface(DepthSampler, at + vec2(o.x, 0.0)) - rel;
    vec3 d = surface(DepthSampler, at - vec2(0.0, o.y)) - rel, u = surface(DepthSampler, at + vec2(0.0, o.y)) - rel;
    vec3 n = normalize(cross(dot(l, l) < dot(r, r) ? -l : r, dot(d, d) < dot(u, u) ? -d : u));
    return dot(n, rel) > 0.0 ? -n : n;
}
bool upright(vec3 n) { return max(abs(n.x), max(abs(n.y), abs(n.z))) > 0.985; }
float inCrystal(vec3 P) { return step(length(P.xz) + 2.5 * smoothstep(8.0, 21.0, abs(P.y)), 7.9) * step(abs(P.y), 22.5); }
void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    px.y = px.y == 0 && px.x < 64 ? 1 : px.y;                   // the rig row is not for the eyes
    float t = hit();
    vec3 c;
    vec2 at = (vec2(px) + 0.5) / OutSize;
    float part = cam.w < 0.5 || t < -LEAD - 1.0 || t > END ? 1.0 : narrow();
    if (part < 0.995) {
        at = 0.5 + (at - 0.5) * part;
        c = smoothly(at * OutSize);
    } else {
        c = texelFetch(InSampler, px, 0).rgb;
    }
    if (cam.w < 0.5 || t < -LEAD - 20.0 || t > END + 40.0) {
        fragColor = vec4(c, 1.0);
        return;
    }
    // the dust is small: take it from the neighbours that are as far away as this
    // pixel, or there is a dark rim round everything that stands before it
    vec2 o = 1.0 / vec2(textureSize(AirSampler, 0));
    at = (floor(at * OutSize) + 0.5) / OutSize;                 // whole pixels, or the faces come out crooked
    vec3 rel = surface(DepthSampler, at), P = rel + cam.xyz;
    if (t > WAVE_AT[0].w && t < END && length(P) < 40.0) {
        vec3 n = facing(at, rel);
        bool block = upright(n);
        if (!block) {               // the last pixel before an edge: ask the ones beside it
            for (int i = 0; i < 4 && !block; i++) {
                vec2 q = at + vec2(i < 2 ? i * 4 - 2 : 0, i < 2 ? 0 : i * 4 - 10) / vec2(textureSize(DepthSampler, 0));
                vec3 there = surface(DepthSampler, q), m = facing(q, there);
                if (upright(m) && abs(dot(round(m), there - rel)) < 0.004 + 0.0006 * length(rel)) {
                    n = m;
                    block = true;
                }
            }
        }
        // blocks lie along the axes; what flies and turns does not
        if (block) {
            n = round(n);
            vec2 k = t < 0.0 ? max(lit(P, n, t), charge(P, n, t)) : length(P.xz) + 2.5 * smoothstep(8.0, 21.0, abs(P.y)) < 7.9 ? vec2(0.0) : lit(P, n, t);
            c = energy(c, k);
        }
        if (t >= 0.0 && inCrystal(P) > 0.5) {                   // it lets all of it go
            c = energy(c, vec2(exp(-t / 14.0), 2.0 * exp(-t / 4.5)));
        } else if (t >= 0.0 && !block && length(P) < 18.0) {    // the pieces were full of it too, and cool down
            c = energy(c, vec2(exp(-t / 7.0), exp(-t / 3.5)));
        }
    }
    float here = 1.0 / length(rel), sum = 0.0;
    vec3 a = vec3(0.0);
    for (int i = 0; i < 9; i++) {
        vec2 q = clamp(at + o * 1.3 * vec2(i % 3 - 1, i / 3 - 1), vec2(0.001), vec2(0.999));
        float w = (i == 4 ? 2.0 : 1.0) / (0.002 + abs(1.0 / length(surface(DepthSampler, q)) - here));
        a += texture(AirSampler, q).rgb * w;
        sum += w;
    }
    a /= sum;
    a *= a;
    float run = 1.0 - smoothstep(END, END + 1.0, t);            // it ends with the last shot
    c = mix(c, c * a.b + DUSTY * a.r, run);
    c += (dither(gl_FragCoord.xy) - 0.5) / 255.0;
    // closes in three ticks, opens on the hit; at the end the other way round
    float open = t < 0.0 ? smoothstep(0.0, 3.0, -LEAD - 6.0 - t) + smoothstep(-LEAD - 0.5, -LEAD + 1.0, t)
                         : 1.0 - smoothstep(END - 0.5, END, t) * (1.0 - smoothstep(END + 4.0, END + 10.0, t));
    // the black bars leave a hole for the old signal block if this corner is bright
    c = gl_FragCoord.x < 16.0 && gl_FragCoord.y < 16.0 && t < END ? c * 0.4 : c;
    fragColor = vec4(c * clamp(open, 0.0, 1.0), 1.0);
}
