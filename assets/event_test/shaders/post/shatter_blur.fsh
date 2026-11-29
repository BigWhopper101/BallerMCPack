#version 330
#extension GL_ARB_separate_shader_objects : require

// Shatter: motion blur, and the copy back to the main target.
//
// The shatter pass writes the sharp frame with each pixel's shard motion
// across the shutter packed into alpha (5 bits of direction, 3 of length; 0 =
// nothing moving). This pass smears along it:
//
//   * a moving pixel averages taps along its own motion (a shard's trailing
//     and leading edges dissolve into what is behind them);
//   * a still pixel next to a moving shard takes the fastest motion around
//     it, and mixes in only the taps that belong to the shard: the share of
//     the shutter the shard spent over it. The world itself is never blurred.
//
// Where nothing moves the pixel is copied exactly, so the effect still ends
// on an exact copy of the frame.

uniform sampler2D InSampler;

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const float TAU = 6.28318530718;
const float VEL_LEN[8] = float[8](0.0, 2.0, 4.0, 8.0, 13.0, 20.0, 30.0, 45.0);
const int TAPS = 9;

vec2 unpackVel(float a) {
    float b = floor(a * 255.0 + 0.5);
    if (b < 0.5) return vec2(0.0);
    float li = mod(b, 8.0);
    float ang = floor(b / 8.0) / 32.0 * TAU;
    return vec2(cos(ang), sin(ang)) * VEL_LEN[int(li)];
}

void main() {
    vec2 uv = (floor(texCoord * OutSize) + 0.5) / OutSize;
    vec4 c = texture(InSampler, uv);
    vec2 own = unpackVel(c.a);
    bool moving = dot(own, own) >= 1.0;

    // the fastest motion within reach (half the longest smear)
    vec2 v = own;
    float best = dot(v, v);
    for (int k = 0; k < 8; ++k) {
        float ang = float(k) / 8.0 * TAU;
        vec2 o = vec2(cos(ang), sin(ang)) * 18.0 / OutSize;
        vec2 vn = unpackVel(texture(InSampler, uv + o).a);
        float b = dot(vn, vn);
        if (b > best) {
            best = b;
            v = vn;
        }
    }
    if (best < 1.0) {
        fragColor = vec4(c.rgb, 1.0);              // nothing moving here: exact copy
        return;
    }

    vec3 acc = vec3(0.0);
    for (int i = 0; i < TAPS; ++i) {
        float f = float(i) / float(TAPS - 1) - 0.5;
        vec4 tp = texture(InSampler, uv + v * f / OutSize);
        // a still pixel only takes the shard's taps; for the rest of the
        // shutter it shows itself
        bool shard = tp.a > 0.5 / 255.0;
        acc += (moving || shard) ? tp.rgb : c.rgb;
    }
    fragColor = vec4(acc / float(TAPS), 1.0);
}
