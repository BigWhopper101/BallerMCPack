#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#include <event_test:fx.glsl>
#include <event_test:lab.glsl>
uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D AirSampler;
uniform sampler2D RaysSampler;
uniform sampler2D CrackSampler;

// The crystal's own blocks, in the frame that turns with it: what is painted on
// the pixel this ray hits (gen_crack.py). x = light, y = dark edge, z = which crack.
vec3 stone(vec3 rd, out float t) {
    float ca = cos(labA.z), sa = sin(labA.z);
    vec3 o = vec3(cam.x * ca + cam.z * sa, cam.y, cam.z * ca - cam.x * sa) + 0.5 - vec3(STONE_LO);
    vec3 d = vec3(rd.x * ca + rd.z * sa, rd.y, rd.z * ca - rd.x * sa);
    vec3 inv = 1.0 / (abs(d) + 1e-7) * mix(vec3(-1.0), vec3(1.0), greaterThanEqual(d, vec3(0.0)));
    vec3 a = -o * inv, b = (vec3(STONE_SIZE) - o) * inv, mn = min(a, b), mx = max(a, b);
    t = max(max(mn.x, max(mn.y, mn.z)), 0.0);
    float end = min(mx.x, min(mx.y, mx.z));
    int axis = mn.x > mn.y && mn.x > mn.z ? 0 : mn.y > mn.z ? 1 : 2;
    ivec3 c = clamp(ivec3(floor(o + d * (t + 1e-4))), ivec3(0), STONE_SIZE - 1), st = ivec3(sign(inv));
    vec3 tm = (vec3(c) + max(vec3(st), 0.0) - o) * inv, td = abs(inv);
    for (int i = 0; i < 40 && t < end; i++) {
        int side = axis * 2 + (st[axis] > 0 ? 0 : 1);
        vec3 k = texelFetch(CrackSampler, ivec2(c.x + side * STONE_SIZE.x, STONE_ROW + c.y * STONE_SIZE.z + c.z), 0).rgb;
        if (k.g > 0.5) {
            int tile = int(k.r * 255.0 + 0.5) - 1, n = int(k.b * 255.0 + 0.5);
            vec3 f = o + d * t - vec3(c);
            vec2 u = axis == 0 ? f.yz : axis == 1 ? f.xz : f.xy;
#ifdef DEBUG_GRID
            return vec3(any(lessThan(min(u, 1.0 - u), vec2(0.03))) ? 1.0 : 0.0, 0.0, 0.0);     // the edges of the shader's blocks
#endif
            if (tile < 0) {
                return vec3(0.0);
            }
            ivec2 at = clamp(ivec2(u * 16.0), ivec2(0), ivec2(15)) + ivec2(tile % 16, tile / 16) * 16;
            vec3 m = texelFetch(CrackSampler, at, 0).rgb;
            return m.b <= opened[n] ? vec3(m.rg, float(n)) : vec3(0.0);     // it runs from the middle outwards
        }
        if (tm.x < tm.y && tm.x < tm.z) { c.x += st.x; t = tm.x; tm.x += td.x; axis = 0; }
        else if (tm.y < tm.z) { c.y += st.y; t = tm.y; tm.y += td.y; axis = 1; }
        else { c.z += st.z; t = tm.z; tm.z += td.z; axis = 2; }
        if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, STONE_SIZE))) {
            break;
        }
    }
    t = 1e6;
    return vec3(0.0);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 scene = texelFetch(InSampler, px, 0).rgb;
    if (px.y == 0 && px.x < 64) {
        fragColor = vec4(scene, 1.0);       // the rig row, for the passes after this one
        return;
    }
    if (labA.x <= 0.0) {
        fragColor = pack(scene);
        return;
    }
    vec3 rel = surface(DepthSampler, texCoord), c = scene;
    float dist = length(rel), own = farOf(dist);
    // blend the four small pixels (lab_rays.fsh) round this one that are as far away as it is
    ivec2 most = textureSize(RaysSampler, 0) - 1;
    vec2 f = texCoord * vec2(most + 1) - 0.5;
    ivec2 h = ivec2(floor(f));
    f -= vec2(h);
    float light = 0.0, sum = 0.0, best = 9.0, what = 0.0;
    for (int i = 0; i < 4; i++) {
        ivec2 o = ivec2(i & 1, i >> 1);
        vec4 a = texelFetch(RaysSampler, clamp(h + o, ivec2(0), most), 0);
        vec2 w2 = mix(1.0 - f, f, vec2(o));
        float off = abs(a.b - own), w = w2.x * w2.y * smoothstep(0.020, 0.008, off) + 1e-4 / (0.001 + off);
        light += (a.r + a.g / 255.0) * 32.0 * w;
        sum += w;
        if (off - w2.x * w2.y * 0.004 < best) {
            best = off - w2.x * w2.y * 0.004;
            what = a.a;
        }
    }
    light /= sum;
    if (what > 0.1) {
        // the lamps go down; the crystal and what is behind the glass stay dim
        c = scene * mix(labA.y, 1.0, what > 0.5 ? 0.10 : 0.0);
        float y = luma(scene);
        // the lamps' warm tint goes with the lamps; the grain of the block stays
        c += light * (what > 0.5 ? mix(vec3(y), scene, 0.55)
                                 : RAY * mix(vec3(1.0), scene / max(y, 0.05), 0.40) * mix(0.05, 0.50, clamp(pow(y, 0.8) * 1.15, 0.0, 1.0)));
    }
    // the cracks themselves: on the crystal's own pixels, in plain view or behind a pane
    vec3 P = cam.xyz + rel, rd = rel / dist;
    float r = length(P.xz);
    bool plain = r < 7.2, pane = r > 9.3 && r < 10.75;
    if ((plain || pane) && P.y > -13.0 && P.y < 3.0) {
        bool near = false;
        for (int k = 0; k < CRACKS; k++) {
            vec3 q = crackPos[k].xyz - cam.xyz;
            q -= rd * dot(q, rd);
            near = near || crackPos[k].w > 0.0 && dot(q, q) < 14.0;
        }
        float t;
        vec3 m = near ? stone(rd, t) : vec3(0.0);
        if (m.x + m.y > 0.0 && (pane ? t > dist : abs(t - dist) < 0.8)) {
            c *= 1.0 - (pane ? 0.0 : 0.65) * m.y;
            c += mix(vec3(0.45, 0.20, 0.55), RAY, m.x) * m.x * crackPos[int(m.z)].w * 4.0 * (pane ? reach(cam.xyz, cam.xyz + rd * t, 40) : 1.0);
        }
    }
    // the dust is small and grainy: five taps smooth it
    vec2 a = 1.9 / vec2(textureSize(AirSampler, 0));
    c += unpack(texture(AirSampler, texCoord)) * 0.28;
    c += (unpack(texture(AirSampler, texCoord + a * vec2(0.4, 1.0))) + unpack(texture(AirSampler, texCoord + a * vec2(-1.0, 0.4)))
        + unpack(texture(AirSampler, texCoord + a * vec2(-0.4, -1.0))) + unpack(texture(AirSampler, texCoord + a * vec2(1.0, -0.4)))) * 0.18;
    fragColor = pack(mix(scene, c, labA.x));
}
