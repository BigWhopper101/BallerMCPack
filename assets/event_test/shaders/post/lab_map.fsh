#version 330
#extension GL_ARB_separate_shader_objects : require
#define RIG_LEAN
#include <event_test:fx.glsl>
#include <event_test:lab.glsl>
// What each crack sees, as a picture: red = light let out in this direction,
// green = what the glass leaves of it, blue = blocks to the first solid thing / 40.
void main() {
    int k = int(gl_FragCoord.x / MAP);
    fragColor = vec4(0.0);
    if (labA.x <= 0.0 || crackPos[k].w <= 0.0) {
        return;
    }
    vec2 q = (vec2(mod(gl_FragCoord.x, MAP), gl_FragCoord.y) / MAP * 2.0 - 1.0) * MAP_WIDE;
    Crack c = crackAt(k);
    vec3 d = normalize(c.outward + c.along * q.x + vec3(0.0, q.y, 0.0));
    float g = gap(c, d, 0.04), stop;
    if (g < 0.08) {
        return;
    }
    float tr = trace(c.at, d, 38.0, 40, 0.0, 0.0, stop);
    fragColor = vec4(g, tr, stop / 40.0, 1.0);
}
