#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#define NO_PICTURE
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:lab.glsl>
// The light of the three cracks, small (960 x 540, whatever the window is)
// because the rays are what costs. lab.fsh blends these pixels up again.
// Red, green = light, 16 bits. Blue = distance from the eye (farOf in lab.fsh),
// so that only pixels of one surface get blended. Alpha = what it is:
// 0 outside, 0.3 the room, 0.6 the crystal, 1 the glass seen from the side.
void main() {
    fragColor = vec4(0.0);
    if (labA.x <= 0.0) {
        return;
    }
    // the target has a fixed size, the window any: take the middle of the nearest real pixel
    vec2 full = vec2(textureSize(DepthSampler, 0));
    Surf s = surfAt((floor(texCoord * full) + 0.5) / full);
    fragColor.b = farOf(s.dist);
    if (s.dist > 300.0 || inLab(s.P - s.n * 0.05) < 0.5) {
        return;
    }
    float r = length(s.P.xz), sum = 0.0;
    bool stone = r < 7.2, glass = r > 9.3 && r < 10.75 && s.P.y > -8.5 && s.P.y < -1.5 && abs(s.n.y) < 0.5;
    vec3 at = s.P + s.n * (0.015 + s.dist * 0.0010);
    for (int k = 0; k < CRACKS && !glass; k++) {
        Crack q = crackAt(k);
        vec3 d = s.P - q.at;
        float l = length(d), lam = -dot(s.n, d) / l;
        if (q.power <= 0.0) {
            continue;
        }
        if (stone) {
            sum += q.power * 2.6 * exp(-l * 0.7);        // the stone round the crack is lit through
            continue;
        }
        float g = lam > 0.0 ? gap(q, d / l, 0.004 + s.px / l) : 0.0;
        if (g > 0.0) {
            sum += q.power * g * (0.25 + 0.75 * lam) * reach(at, q.at, 40) * 12.0 / (1.0 + l * 0.10 + l * l * 0.009);
        }
    }
    float v = clamp(sum / 32.0, 0.0, 1.0) * 255.0;
    fragColor.r = floor(v) / 255.0;
    fragColor.g = fract(v);
    fragColor.a = stone ? 0.6 : glass ? 1.0 : 0.3;
}
