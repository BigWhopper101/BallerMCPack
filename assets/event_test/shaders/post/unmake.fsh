#version 330
#extension GL_ARB_separate_shader_objects : require
#define CUE_BASE 14
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:hole.glsl>
uniform sampler2D GemSampler;

// UNMAKE: a front runs out from the crystal and every block it passes shrinks,
// turns and is gone. Nothing changes on the server. Behind the blocks is the
// inside of the stone (gem.glsl, rendered small into Gem).
// cue 0 = start (value: speed, 100 = one block a tick), 1 = shock, 2 = put back,
// 3 = beat, 4 = radius where the front stops (value: blocks), 6 = everyone keeps
// the ground they stand on (value: radius in blocks, 511 = let go).
void main() {
    vec3 scene = texelFetch(InSampler, ivec2(texCoord * OutSize), 0).rgb;
    vec2 go = cue(0);
    if (cam.w < 0.5 || go.x < 0.0) {
        fragColor = pack(scene);
        return;
    }
    vec2 uv = texCoord;
    float rs = horizon();
    if (rs > 0.0) {
        vec3 q = toScreen(lean(rayDir(uv), rs) * 100.0);
        // only what is behind the hole is seen bent
        if (q.z > 0.0 && length(surface(DepthSampler, uv)) > length(HOLE - cam.xyz) * 0.8) {
            uv = clamp(q.xy, vec2(0.5, 1.5) / OutSize, 1.0 - 0.5 / OutSize);
            scene = texelFetch(InSampler, ivec2(uv * OutSize), 0).rgb;
        }
    }
    Surf s = surfAt(uv);
    vec3 rd = s.rel / s.dist;
    float front = go.x * go.y / 100.0;
    vec2 stop = cue(4);
    if (stop.x > NEVER) {
        front = min(front, stop.y);
    }
    vec2 back = cue(2);
    if (back.x > 0.0) {
        front -= back.x * back.y / 100.0;
    }

    vec3 cell = floor(s.P + 0.5 - s.n * 0.02);
    float h = hash1(cell + 0.5), big = noise(cell * 0.21 + 9.0);
    float d = axisDist(cell);
    float lead = front - d - h * 5.0 - big * 13.0 + 4.0;
    vec2 keep = cue(6);
    if (keep.x > NEVER) {
        // an island under your feet, ragged at the rim, hanging down in the middle
        vec3 f = cell + 0.5 - cam.xyz + vec3(0.0, 1.62, 0.0);
        float go6 = keep.y > 510.0 ? 0.0 : keep.y;
        float r = length(f.xz) + max(-f.y, 0.0) * 0.55 + max(f.y, 0.0) * 9.0 + h * 1.6;
        float hold = keep.y > 510.0 ? 3.5 - keep.x * 0.12 : go6;
        lead = min(lead, (r - hold) * 3.0);
    }
    float q = clamp(lead / 5.0, 0.0, 1.0);
    q = q * q * (3.0 - 2.0 * q);
    vec2 f = fract(faceUV(s.P + 0.5, s.n)) - 0.5;
    float a = q * (h - 0.5) * 3.4;
    f = mat2(cos(a), -sin(a), sin(a), cos(a)) * f;
    float m = max(abs(f.x), abs(f.y)) * 2.0;
    float size = 1.0 - q;
    float fw = s.px * 2.0 / max(abs(dot(s.n, rd)), 0.15);
    float solid = lead <= 0.0 ? 1.0 : smoothstep(fw, -fw, m - size);
    if (q >= 0.999) {
        solid = 0.0;
    }
    if (s.dist > 1000.0) {
        solid = lead > 0.0 ? 0.0 : 1.0;
    }

    // what is left stands in the light of the stone
    vec3 toCore = normalize(vec3(0.0, clamp(s.P.y, -17.0, 17.0), 0.0) - s.P);
    float open = ease(clamp(go.x / 60.0, 0.0, 1.0)) * smoothstep(-10.0, 12.0, front - d + 6.0);
    float grey = luma(scene);
    vec3 lit = scene * mix(vec3(1.0), vec3(0.42, 0.34, 0.60), open);
    lit += (grey * 1.4 + 0.05) * vec3(0.85, 0.34, 0.78) * max(dot(s.n, toCore), 0.0) * open * 1.1 / (1.0 + axisDist(s.P) * 0.045);
    // heat before a block lets go, and a thin hot rim while it shrinks
    float warm = smoothstep(-7.0, 0.0, lead);
    vec2 tx = floor(faceUV(s.P + 0.5, s.n) * 16.0);        // in the block's own pixels
    float ember = smoothstep(0.05, 0.0, hash1(vec3(tx, faceId(s.P, s.n))) - warm * warm * 0.55) * warm;
    float rim = smoothstep(size - 0.05 - fw, size, m) * smoothstep(0.0, 0.5, lead) * (1.0 - 0.75 * q);
    lit += vec3(0.95, 0.40, 0.75) * ember * (0.05 + 0.55 * grey) * (1.0 - q);
    lit += vec3(1.0, 0.70, 0.88) * rim * (0.10 + 0.75 * h * h);
    vec3 gemc = unpack(texture(GemSampler, texCoord));

    vec3 c = mix(gemc, lit, solid);

    // the shock that starts it: a bright skin on the air, light on every wall
    vec2 sh = cue(1);
    if (sh.x > 0.0 && sh.x < 80.0) {
        float r = sh.x * 2.1, amp = exp(-sh.x / 26.0);
        float l = r - axisDist(s.P);
        c += solid * (grey + 0.15) * vec3(1.0, 0.75, 0.92) * (l > 0.0 ? exp(-l * 0.16) : exp(l * 3.0)) * 2.6 * amp * (0.3 + max(dot(s.n, toCore), 0.0));
        c += vec3(1.0, 0.9, 0.96) * 2.2 * exp(-sh.x / 1.8);
    }
    fragColor = pack(c);
}
