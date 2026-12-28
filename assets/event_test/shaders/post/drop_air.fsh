#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
uniform sampler2D DepthSampler;
// The dust, small. r = the lamps' light in it, b = what still comes through it,
// both as square roots.
const int STEPS = 24;
const float REACH = 24.0;           // blocks from the axis it can get to
void main() {
    float t = hit();
    fragColor = vec4(0.0, 0.0, 1.0, 1.0);
    if (cam.w < 0.5 || t < FIRST || t > END + 40.0) {
        return;
    }
    vec3 rel = surface(DepthSampler, texCoord);
    float far = min(length(rel), 50.0);
    vec3 rd = normalize(rel), o = cam.xyz;
    float a = dot(rd.xz, rd.xz), b = dot(o.xz, rd.xz), c = dot(o.xz, o.xz) - REACH * REACH;
    float q = b * b - a * c;
    if (q < 0.0) {
        return;
    }
    q = sqrt(q);
    float t0 = max((-b - q) / max(a, 1e-4), 0.0), t1 = min((-b + q) / max(a, 1e-4), far);
    if (t1 <= t0) {
        return;
    }
    float st = (t1 - t0) / float(STEPS), through = 1.0, lit = 0.0;
    float at = t0 + st * dither(gl_FragCoord.xy + floor(now() * 3.0) * vec2(5.3, 2.7));
    for (int i = 0; i < STEPS && through > 0.02; i++, at += st) {
        vec3 P = o + rd * at;
        float d = density(P, t, 4) * smoothstep(0.4, 2.5, at);      // never a lump on the lens
        if (d < 0.0005) {
            continue;
        }
        // the lamps are above and along the walls: dark under a thick cloud
        float above = density(P + vec3(0.0, 2.5, 0.0), t, 2);
        float lamp = mix(0.55, 1.0, smoothstep(-24.0, 8.0, P.y)) * (0.38 + 0.62 * exp(-above * 9.0));
        float take = 1.0 - exp(-d * st);
        lit += through * take * lamp;
        through *= 1.0 - take;
    }
    fragColor = vec4(sqrt(clamp(vec3(lit, 0.0, through), 0.0, 1.0)), 1.0);
}
