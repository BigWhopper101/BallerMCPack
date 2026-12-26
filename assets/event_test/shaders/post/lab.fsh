#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:surf.glsl>
#include <event_test:lab.glsl>
uniform sampler2D AirSampler;
void main() {
    vec3 scene = texelFetch(InSampler, ivec2(texCoord * OutSize), 0).rgb;
    float on = labOn();
    if (cam.w < 0.5 || on <= 0.0) {
        fragColor = pack(scene);
        return;
    }
    Surf s = surfAt(texCoord);
    vec3 c = scene, rd = s.rel / s.dist;
    if (s.dist < 300.0 && inLab(s.P - s.n * 0.05) > 0.5) {
        float r = length(s.P.xz), left = lampsLeft();
        bool stone = r < 7.2;
        // sideways on, the black glass: what is behind it stays dim
        bool glass = r > 9.3 && r < 10.75 && s.P.y > -8.5 && s.P.y < -1.5 && abs(s.n.y) < 0.5;
        c = scene * mix(left, 1.0, stone ? 0.10 : glass ? 0.10 : 0.0);
        // the lamps' warm tint goes with the lamps; the grain of the block stays
        float y = luma(scene);
        vec3 albedo = mix(vec3(1.0), scene / max(y, 0.05), 0.40) * mix(0.05, 0.50, clamp(pow(y, 0.8) * 1.15, 0.0, 1.0));
        vec3 at = s.P + s.n * (0.015 + s.dist * 0.0010);
        for (int k = 0; k < CRACKS; k++) {
            Crack q = crackAt(k);
            if (q.power <= 0.0) {
                continue;
            }
            vec3 d = s.P - q.at;
            float l = length(d);
            d /= l;
            if (stone) {
                // the stone round the crack is lit through
                c += mix(vec3(luma(scene)), scene, 0.55) * q.power * 2.6 * exp(-l * 0.7);
                continue;
            }
            float lam = dot(s.n, -d);
            if (lam <= 0.0 || glass) {
                continue;
            }
            float g = gap(q, d, 0.004 + s.px / l);
            if (g > 0.0) {
                c += albedo * RAY * q.power * g * (0.25 + 0.75 * lam) * reach(at, q.at, 48) * 12.0 / (1.0 + l * 0.10 + l * l * 0.009);
            }
        }
    }
    // the cracks themselves: on the stone where it is in plain view, and where
    // the stone should be when a pane is in front of it
    float r = length(s.P.xz);
    bool plain = r < 7.2, pane = r > 9.3 && r < 10.75;
    if (s.dist < 300.0 && (plain || pane) && s.P.y > -30.0 && s.P.y < 9.0) {
        vec3 at = s.P - s.n * 0.02;
        bool hit = plain;
        if (pane) {
            float R = 4.9, A = dot(rd.xz, rd.xz), B = dot(cam.xz, rd.xz), D = B * B - A * (dot(cam.xz, cam.xz) - R * R);
            hit = D > 0.0;
            at = cam.xyz + rd * ((-B - sqrt(max(D, 0.0))) / A);
        }
        for (int k = 0; k < CRACKS && hit; k++) {
            Crack q = crackAt(k);
            // block sides that point along the ring would smear the slit into a bar
            bool facing = pane || dot(s.n.xz, normalize(at.xz)) > 0.45;
            float m = q.power > 0.0 && facing ? slit(q, at) : 0.0;
            if (m > 0.0) {
                c += RAY * m * q.power * 4.0 * (pane ? reach(cam.xyz, at, 48) : 1.0);
            }
        }
    }
    c += unpack(texture(AirSampler, texCoord));
    fragColor = pack(mix(scene, c, on));
}
