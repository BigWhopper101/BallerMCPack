#ifndef EVENT_TEST_SURF_GLSL
#define EVENT_TEST_SURF_GLSL
// What the depth buffer knows about the surface under a pixel.
#ifndef NO_PICTURE       // a pass that only wants the depth: the game refuses a sampler without an input
uniform sampler2D InSampler;
#endif
uniform sampler2D DepthSampler;

struct Surf {
    vec3 rel;       // relative to the camera
    vec3 P;         // relative to the anchor
    float dist;     // from the camera
    vec3 n;         // normal
    float edge;     // 0..1, outlines of shapes (never the seams between blocks)
    float px;       // size of one pixel on this surface, in blocks
};

Surf surfAt(vec2 uv) {
    vec2 o = 1.0 / vec2(textureSize(DepthSampler, 0));
    Surf s;
    s.rel = surface(DepthSampler, uv);
    s.P = s.rel + cam.xyz;
    s.dist = length(s.rel);
    vec3 l = surface(DepthSampler, uv - vec2(o.x, 0.0)), r = surface(DepthSampler, uv + vec2(o.x, 0.0));
    vec3 d = surface(DepthSampler, uv - vec2(0.0, o.y)), u = surface(DepthSampler, uv + vec2(0.0, o.y));
    vec3 dx = dot(l - s.rel, l - s.rel) < dot(r - s.rel, r - s.rel) ? s.rel - l : r - s.rel;
    vec3 dy = dot(d - s.rel, d - s.rel) < dot(u - s.rel, u - s.rel) ? s.rel - d : u - s.rel;
    s.n = normalize(cross(dx, dy));
    if (dot(s.n, s.rel) > 0.0) {
        s.n = -s.n;
    }
    float pix = length(rayDir(uv + vec2(0.0, o.y)) - rayDir(uv));
    s.px = s.dist * pix;
    float slack = s.px * 1.5 + 0.004;
    float e = max(max(abs(dot(s.n, l - s.rel)), abs(dot(s.n, r - s.rel))),
                  max(abs(dot(s.n, d - s.rel)), abs(dot(s.n, u - s.rel))));
    s.edge = smoothstep(slack * 0.35, slack, e);
    return s;
}

// flat coordinates on a block face
vec2 faceUV(vec3 P, vec3 n) {
    vec3 a = abs(n);
    return a.y > a.x && a.y > a.z ? P.xz : a.x > a.z ? P.zy : P.xy;
}
float faceId(vec3 P, vec3 n) {
    vec3 a = abs(n);
    return a.y > a.x && a.y > a.z ? floor(P.y * 2.0 + 0.5) : a.x > a.z ? floor(P.x * 2.0 + 0.5) + 311.0 : floor(P.z * 2.0 + 0.5) + 733.0;
}
// distance to the crystal's axis: it is 42 tall and about 6 wide
float axisDist(vec3 P) { return length(P - vec3(0.0, clamp(P.y, -17.0, 17.0), 0.0)); }
float inCrystal(vec3 P) {
    return smoothstep(7.4, 6.2, length(P.xz) + 2.5 * smoothstep(8.0, 21.0, abs(P.y))) * step(abs(P.y), 22.5);
}
#endif
