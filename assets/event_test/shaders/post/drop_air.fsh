#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
uniform sampler2D DepthSampler;
// The dust, small. r = light of the lamps in it, g = light of the cracks in it,
// b = what still comes through, all as square roots.
const int STEPS = 22;
void main() {
    float t = hit();
    fragColor = vec4(0.0, 0.0, 1.0, 1.0);
    if (cam.w < 0.5 || t < -LEAD - 20.0 || t > END + 40.0) {
        return;
    }
    vec2 blur;
    vec2 uv = shaken(texCoord, t, blur);
    vec3 rel = surface(DepthSampler, uv);
    float far = min(length(rel), 46.0);
    vec3 rd = normalize(rel), o = cam.xyz;
    // only through the shaft and what stands over it
    float a = dot(rd.xz, rd.xz), b = dot(o.xz, rd.xz), c = dot(o.xz, o.xz) - 19.0 * 19.0;
    float q = b * b - a * c;
    if (q < 0.0) {
        return;
    }
    q = sqrt(q);
    float t0 = max((-b - q) / max(a, 1e-4), 0.0), t1 = min((-b + q) / max(a, 1e-4), far);
    if (t1 <= t0) {
        return;
    }
    float st = (t1 - t0) / float(STEPS), through = 1.0, lit = 0.0, own = 0.0;
    float at = t0 + st * dither(gl_FragCoord.xy + floor(now() * 3.0) * vec2(5.3, 2.7));
    float g = glow(t) + 9.0 * flash(t);
    for (int i = 0; i < STEPS && through > 0.02; i++, at += st) {
        vec3 P = o + rd * at;
        float d = density(P, t, 4);
        if (d < 0.0005) {
            continue;
        }
        // the lamps are above and along the walls: dark under a thick cloud
        float above = t > 0.0 ? density(P + vec3(0.0, 3.0, 0.0), t, 2) : 0.0;
        float lamp = mix(0.45, 1.0, smoothstep(-24.0, 8.0, P.y)) * (0.34 + 0.66 * exp(-above * 9.0));
        float r = length(P.xz);
        float dc = length(vec2(max(r - 5.0, 0.0), P.y - COLLAR)), df = length(vec2(max(r - 1.5, 0.0), P.y - FOOT));
        float crack = 1.0 / (1.0 + 0.30 * dc * dc) + 0.8 / (1.0 + 0.30 * df * df);
        float take = 1.0 - exp(-d * st);
        lit += through * take * lamp;
        own += through * take * crack * g;
        through *= 1.0 - take;
    }
    fragColor = vec4(sqrt(clamp(vec3(lit, own * 0.125, through), 0.0, 1.0)), 1.0);
}
