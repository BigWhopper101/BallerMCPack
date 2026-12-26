#ifndef EVENT_TEST_HOLE_GLSL
#define EVENT_TEST_HOLE_GLSL
// THE SINGULARITY: cue 5 = it opens (value: horizon radius, 10 = one block),
// cue 7 = it swallows everything (value: ticks that takes).
const vec3 HOLE = vec3(0.0, 25.0, 0.0);     // over the shaft, relative to the anchor
float horizon() {
    vec2 c = cue(5), z = cue(7);
    if (c.x < 0.0) {
        return 0.0;
    }
    float k = clamp(c.x / 70.0, 0.0, 1.0);
    float r = c.y / 10.0 * (1.0 - pow(1.0 - k, 3.0));
    if (z.x > 0.0) {
        float e = clamp(z.x / max(z.y, 1.0), 0.0, 1.0);
        r *= 1.0 + 14.0 * e * e * e * e;
    }
    return r;
}
// far away from it a ray only leans: where a pixel's light really came from
vec3 lean(vec3 rd, float rs) {
    vec3 to = HOLE - cam.xyz;
    float along = dot(to, rd);
    if (rs <= 0.0 || along <= 0.0) {
        return rd;
    }
    vec3 miss = to - rd * along;
    float b = max(length(miss), rs * 1.2);
    return normalize(rd + miss / b * min(2.0 * rs / b, 1.6) * smoothstep(0.0, rs * 6.0, along));
}
#endif
