#version 330
#extension GL_ARB_separate_shader_objects : require
#include <minecraft:globals.glsl>

// Reads the rig row (work/vfx/gen_rig.py) once per triangle corner and hands
// the matrices to the fragment shader. ok = 0 when there is no rig on screen:
// every effect must then pass the picture through untouched.
uniform sampler2D RigSampler;

layout(location = 0) out vec2 texCoord;
layout(location = 1) flat out mat4 ivp;
layout(location = 5) flat out mat4 vp;
layout(location = 9) flat out vec4 cam;     // camera relative to the anchor, 0 = no rig, 1 = depth 0..1, 2 = depth -1..1

ivec3 px(int i) { return ivec3(texelFetch(RigSampler, ivec2(i, 0), 0).rgb * 255.0 + 0.5); }
int whole(int slot) { ivec3 v = px(31 + slot); return v.r * 65536 + v.g * 256 + v.b - 8388608; }

void main() {
    vec2 uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
    texCoord = uv;
    bool ok = px(32) == ivec3(66, 77, 67);
    for (int i = 0; i < 16; i++) {
        ivec3 a = px(i * 2), b = px(i * 2 + 1);
        ok = ok && b.g == 165 && b.b == i * 2 + 1;
        vp[i >> 2][i & 3] = uintBitsToFloat((uint(a.r) << 24) | (uint(a.g) << 16) | (uint(a.b) << 8) | uint(b.r));
    }
    ivp = ok ? inverse(vp) : mat4(1.0);
    ivec3 anchor = ivec3(whole(2), whole(3), whole(4));
    cam = vec4(vec3(CameraBlockPos - anchor) - CameraOffset - 0.5, ok ? (length(vec3(vp[0][2], vp[1][2], vp[2][2])) > 0.5 ? 2.0 : 1.0) : 0.0);
}
