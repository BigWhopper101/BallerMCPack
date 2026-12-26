#include <minecraft:globals.glsl>

// Reads the rig row (work/vfx/gen_rig.py) once per triangle corner and hands
// the matrices to the fragment shader. ok = 0 when there is no rig on screen:
// every effect must then pass the picture through untouched.
uniform sampler2D RigSampler;

layout(location = 0) out vec2 texCoord;
layout(location = 1) flat out mat4 ivp;
#ifdef RIG_LEAN
mat4 vp;             // an effect that needs the room for its own values
#else
layout(location = 5) flat out mat4 vp;
#endif
layout(location = 9) flat out vec4 cam;     // eye relative to the anchor, 0 = no rig, 1 = depth 0..1, 2 = depth -1..1
layout(location = 10) flat out vec3 body;   // the same without the steps: what must not sway

ivec3 px(int i) { return ivec3(texelFetch(RigSampler, ivec2(i, 0), 0).rgb * 255.0 + 0.5); }
int whole(int slot) { ivec3 v = px(31 + slot); return v.r * 65536 + v.g * 256 + v.b - 8388608; }

void rigRead() {
    vec2 uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
    texCoord = uv;
    bool ok = px(32) == ivec3(66, 77, 67);
    for (int i = 0; i < 16; i++) {
        ivec3 a = px(i * 2), b = px(i * 2 + 1);
        ok = ok && b.g == 165 && b.b == i * 2 + 1;
        vp[i >> 2][i & 3] = uintBitsToFloat((uint(a.r) << 24) | (uint(a.g) << 16) | (uint(a.b) << 8) | uint(b.r));
    }
    // View bobbing (and being hurt) sits in the matrix as a shift of up to 0.1
    // blocks: the eye is not where CameraOffset says. Find it, it is the point
    // that lands on (0, 0, z, 0), and make it the origin of everything below.
    vec3 eye = vec3(0.0);
    if (ok) {
        vec4 e = inverse(vp) * vec4(0.0, 0.0, 1.0, 0.0);
        eye = e.xyz / e.w;
        vp[3] = vec4(0.0, 0.0, (vp * vec4(eye, 1.0)).z, 0.0);
    }
    ivp = ok ? inverse(vp) : mat4(1.0);
    ivec3 anchor = ivec3(whole(2), whole(3), whole(4));
    body = vec3(CameraBlockPos - anchor) - CameraOffset - 0.5;
    cam = vec4(body + eye, ok ? (length(vec3(vp[0][2], vp[1][2], vp[2][2])) > 0.5 ? 2.0 : 1.0) : 0.0);
}
