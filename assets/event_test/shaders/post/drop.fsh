#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D AirSampler;
// The picture with the lamps going out, the crystal's light, the energy and the dust
// in it, and black while the cameras change hands.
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
    vec2 at = (vec2(px) + 0.5) / OutSize;
    vec3 c = texelFetch(InSampler, px, 0).rgb;
    if (cam.w < 0.5 || t < -LEAD - 20.0 || t > END + 40.0) {
        fragColor = vec4(c, 1.0);
        return;
    }
    // the dust is small: take it from the neighbours that are as far away as this
    // pixel, or there is a dark rim round everything that stands before it
    vec2 o = 1.0 / vec2(textureSize(AirSampler, 0));
    vec3 rel = surface(DepthSampler, at), P = rel + cam.xyz;
    float dark = lamps(t);
    if (t > DIM[0].x && t < END && length(P) < 75.0) {
        vec3 n = facing(at, rel), was = c;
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
        float own = mana(was), stone = inCrystal(P) * own;
        c = was * mix(dark, 1.0, own);
        c += was * vec3(0.66, 0.26, 0.98) * shine(P, n) * power(t) * (1.0 - dark) * (1.0 - own);
        if (own > 0.0 && !block && stone < 0.5) {               // loose dust takes the room's light, and there is none
            // the bright grains nearly white, or a beam sinks into the purple behind it
            float l = pow(luma(was), 0.62);
            c = mix(c, mix(vec3(0.92, 0.46, 1.10), vec3(1.20, 0.92, 1.25), smoothstep(0.42, 0.72, l)) * l * 1.45,
                    own * max(clamp(1.35 * (1.0 - dark), 0.0, 0.90), 0.55 * step(0.0, t)));
        }
        if (t < 0.0) {
            c = energy(c, charge(P, block ? round(n) : n, t) * stone);
        } else if (stone > 0.5) {                               // it lets all of it go
            c = energy(c, vec2(exp(-t / 14.0), 2.0 * exp(-t / 4.5)));
        } else if (block) {         // blocks lie along the axes; what flies and turns does not
            vec2 k = lit(P, round(n), t);
            c = mix(c, energy(was, k), smoothstep(0.0, 0.25, k.x));
        } else if (length(P) < 18.0 && own < 0.5) {             // the pieces were full of it too, and cool down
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
    vec3 lamp = DUSTY * dark + vec3(0.30, 0.12, 0.45) * (1.0 - dark);
    c = mix(c, c * a.b + lamp * a.r, run);
    if (t > DIM[0].x) {
        c += vec3(0.50, 0.16, 0.74) * 0.20 * haze(cam.xyz, normalize(rel), min(length(rel), 60.0)) * power(t) * (1.0 - dark) * run;
    }
    c += (dither(gl_FragCoord.xy) - 0.5) / 255.0;
    // closes in three ticks, opens on the hit; at the end the other way round
    float open = t < 0.0 ? smoothstep(0.0, 3.0, -LEAD - 6.0 - t) + smoothstep(-LEAD - 0.5, -LEAD + 1.0, t)
                         : 1.0 - smoothstep(END - 0.5, END, t) * (1.0 - smoothstep(END + 4.0, END + 10.0, t));
    // the black bars leave a hole for the old signal block if this corner is bright
    c = gl_FragCoord.x < 16.0 && gl_FragCoord.y < 16.0 && t < END ? c * 0.4 : c;
    fragColor = vec4(c * clamp(open, 0.0, 1.0), 1.0);
}
