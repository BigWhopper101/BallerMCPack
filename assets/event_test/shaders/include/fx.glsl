#ifndef EVENT_TEST_FX_GLSL
#define EVENT_TEST_FX_GLSL
#include <minecraft:globals.glsl>

// Shared by every rig effect. Space: P is relative to the anchor (the middle
// of the crystal), one unit = one block, y up. Time: ticks.
uniform sampler2D RigSampler;

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
};

layout(location = 0) in vec2 texCoord;
layout(location = 1) flat in mat4 ivp;
#ifndef RIG_LEAN
layout(location = 5) flat in mat4 vp;
#endif
layout(location = 9) flat in vec4 cam;       // the eye, P = cam.xyz + rel
layout(location = 10) flat in vec3 body;     // the player's camera without view bobbing
layout(location = 0) out vec4 fragColor;

const float PI = 3.14159265;
const float NEVER = -100000.0;

// ---- server cues: x = ticks since the cue started (NEVER if off), y = 0..511
// every effect has its own range, so effects can overlap (list: src/vfx_rig.py)
#ifndef CUE_BASE
#define CUE_BASE 0
#endif
vec2 cue(int n) {
    ivec3 v = ivec3(texelFetch(RigSampler, ivec2(36 + CUE_BASE + n, 0), 0).rgb * 255.0 + 0.5);
    int k = v.r * 65536 + v.g * 256 + v.b;
    if (k == 0) {
        return vec2(NEVER, 0.0);
    }
    float d = mod(GameTime * 24000.0 - float(k >> 9) + 12000.0, 24000.0) - 12000.0;
    return vec2(d, float(k & 511));
}
float now() { return mod(GameTime * 24000.0, 6000.0); }

// ---- geometry
// depth buffer value -> clip z (cam.w: 1 = the game, 2 = Iris is installed)
float RIG_Z(float d) { return cam.w > 1.5 ? d * 2.0 - 1.0 : d; }
vec3 rayDir(vec2 uv) {
    vec4 q = ivp * vec4(uv * 2.0 - 1.0, 0.5, 1.0);
    return normalize(q.xyz / q.w);
}
// point under a pixel, relative to the eye; far away where there is only sky
vec3 surface(sampler2D depth, vec2 uv) {
    float d = textureLod(depth, uv, 0.0).r;
    // the sky is 0 in the game and 1 where Iris is installed: it turns depth round
    if (cam.w > 1.5 ? d > 0.999999 : d < 1e-6) {
        return rayDir(uv) * 4000.0;
    }
    vec4 q = ivp * vec4(uv * 2.0 - 1.0, RIG_Z(d), 1.0);
    return q.xyz / q.w;
}
#ifndef RIG_LEAN
vec3 toScreen(vec3 rel) {
    vec4 q = vp * vec4(rel, 1.0);
    return vec3(q.xy / q.w * 0.5 + 0.5, q.w);
}
#endif

// ---- noise
float hash1(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}
vec3 hash3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}
float noise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash1(i), hash1(i + vec3(1, 0, 0)), f.x),
                   mix(hash1(i + vec3(0, 1, 0)), hash1(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash1(i + vec3(0, 0, 1)), hash1(i + vec3(1, 0, 1)), f.x),
                   mix(hash1(i + vec3(0, 1, 1)), hash1(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec3 p, int oct) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < oct; i++) {
        s += a * noise(p);
        p = p.yzx * 2.03 + 17.1;
        a *= 0.5;
    }
    return s;
}
float dither(vec2 px) { return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715)))); }

// ---- colour. Light is kept in 0..8 inside a chain and packed into RGBA8.
vec4 pack(vec3 c) {
    c = clamp(sqrt(c / 8.0), 0.0, 1.0);
    float m = clamp(max(c.r, max(c.g, c.b)), 1.0 / 255.0, 1.0);
    m = ceil(m * 255.0) / 255.0;
    return vec4(c / m, m);
}
vec3 unpack(vec4 v) { vec3 c = v.rgb * v.a; return c * c * 8.0; }

// mana: near black, violet, magenta, pink, white
vec3 mana(float x) {
    x = clamp(x, 0.0, 1.0);
    vec3 c = mix(vec3(0.02, 0.0, 0.06), vec3(0.26, 0.05, 0.62), smoothstep(0.0, 0.35, x));
    c = mix(c, vec3(0.85, 0.16, 0.78), smoothstep(0.3, 0.62, x));
    c = mix(c, vec3(1.0, 0.62, 0.86), smoothstep(0.58, 0.84, x));
    return mix(c, vec3(1.0, 0.97, 0.98), smoothstep(0.82, 1.0, x));
}
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
float ease(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }

#endif
