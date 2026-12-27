#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
// The intro: the world is switched off like an old television, a terminal comes
// on, writes its pages, is switched off, and the world comes back.
//
// cue 0 'term.go': the start. Everything else is baked (gen_term.py): When and
// Last are ticks from that start, Data holds text, times, cursor and font.
//
// The screen is a tube with about 360 lines. One line is a whole number of
// pixels (3 at 1080p), so nothing shimmers at any window size. A letter's dot
// is 0.8 lines wide. Units below: 1 = one line, x from the middle, y from the top.
uniform sampler2D InSampler;
uniform sampler2D DataSampler;
uniform sampler2D LogoSampler;
layout(std140) uniform Show {
    vec4 When;      // the tube comes on, the banner, the tube goes off, the world comes back
    vec4 Last;      // the end, letters per tick of the box
};

const vec3 INK = vec3(0.298, 0.851, 0.408);
const vec3 LINES = vec3(0.150, 0.170, 0.158), GAPS = vec3(0.034, 0.038, 0.037);     // the empty screen
const float COL = 6.4, ROW = 10.0, DOT = 0.8;
const vec2 BOX = vec2(256.0, 64.0);     // the banner; the text is as wide

ivec3 data(ivec2 p) { return ivec3(texelFetch(DataSampler, p, 0).rgb * 255.0 + 0.5); }

// how bright one dot of the text is
float dot_(float dx, int line, float t, ivec3 cur) {
    int x = int(floor(dx)), row = line / 10, gy = line % 10, col = x >> 3, gx = x & 7;
    if (x < 0 || col >= 40 || line < 0 || row >= 8) {
        return 0.0;
    }
    bool box = gx < 7 && gy < 9;
    float v = cur.b > 0 && cur.r == col && cur.g == row && box ? 1.0 : 0.0;
    for (int page = 0; page < 4; page++) {
        ivec3 c = data(ivec2(col, page * 8 + row));
        if (c.r == 0) {
            continue;
        }
        float age = t - float(c.g + (c.b & 3) * 256);
        age -= (c.b & 4) > 0 ? fract(float(col) / Last.y) : 0.0;      // the box runs at the frame rate
        ivec3 e = data(ivec2(40, page * 8 + row));
        float gone = e.r > 0 ? t - float(e.g + e.b * 256) : -1.0;
        if (age < 0.0 || gone > 14.0) {
            continue;
        }
        int g = c.r - 1;
        float on = g > 0 && data(ivec2((g & 7) * 8 + gx, 64 + (g >> 3) * 10 + gy)).r > 0 ? 1.0 : 0.0;
        if ((c.b & 4) > 0 && age < 1.0) {
            on = line % 10 < 9 ? 1.0 : 0.0;         // the box that runs along a line written by the computer
        }
        // a new letter is a little too bright, a wiped one takes a moment to go
        on *= 0.92 + 0.45 * exp(-age / 2.6);
        v = max(v, gone < 0.0 ? on : on * 0.5 * exp(-gone / 2.6));
    }
    return v;
}

// the banner: a solid block, painted from the top, then the lettering
float banner(float x, float line, float t) {
    float at = t - When.y;
    if (abs(x) > BOX.x * 0.5 || line < 0.0 || line >= BOX.y || at * 30.0 < line) {
        return 0.0;
    }
    float v = 0.64 + 0.36 * exp(-max(at - 2.0, 0.0) / 3.0);
    if (at < 4.0) {
        return v;
    }
    vec2 e = vec2(BOX.x * 0.5 - abs(x), min(line, BOX.y - 1.0 - line) + 0.5);
    float inset = min(e.x, e.y);
    if (inset > 2.0 && inset < 3.6) {
        return 0.03;
    }
    return v * (1.0 - 0.96 * textureLod(LogoSampler, vec2(x / BOX.x + 0.5, (line + 0.5) / BOX.y), 0.0).r);
}

// the empty tube; its lines are fainter inside the banner, so the letters stay black
vec3 empty(float x, float line, float lit) {
    bool box = abs(x) < BOX.x * 0.5 && line >= 0.0 && line < BOX.y;
    return mix(LINES, GAPS, lit) * (box ? 0.4 : 1.0);
}

// light of the picture on one line. w = how wide a pixel is
float light(float x, float line, float w, float t, float top, ivec3 cur) {
    float v = 0.0, y = line - top;
    if (y < BOX.y) {
        v = banner(x, y, t);
    } else {
        int l = int(y - BOX.y) - 13;
        float a = (x + BOX.x * 0.5 - w * 0.5) / DOT, b = a + w / DOT;
        float edge = max(floor(b), a);
        v = mix(dot_(a, l, t, cur), dot_(b, l, t, cur), (b - edge) / (b - a));
    }
    return v;
}

float in3(float x) { x = clamp(x, 0.0, 1.0); return x * x * x; }
float out3(float x) { x = 1.0 - clamp(x, 0.0, 1.0); return 1.0 - x * x * x; }

// Switching off, for the world and for the terminal. tall = how much of its
// height is left, wide = of the line's width, then the dot
void fall(float t, out float tall, out float gain, out float wide, out float spot) {
    float bump = sin(PI * clamp(t / 3.0, 0.0, 1.0));
    float x = clamp((t - 2.2) / 5.6, 0.0, 1.0);
    tall = (1.0 + 0.02 * bump) * (1.0 - x * x * (1.6 - 0.6 * x));
    gain = 1.0 + 0.30 * bump + 7.0 * x * x * x;
    wide = 1.0 - in3((t - 7.4) / 5.2);
    spot = exp(-max(t - 12.8, 0.0) / 3.6) * clamp((t - 11.9) / 0.7, 0.0, 1.0);
}
// the line and the dot it leaves. d = from the middle, in lines
float beam(vec2 d, float wide, float spot, float across) {
    float half_ = across * 0.5 * wide;
    float line = exp(-d.y * d.y / 0.9) * clamp((half_ - abs(d.x)) / (2.0 + 18.0 * (1.0 - wide)), 0.0, 1.0);
    vec2 q = d / vec2(4.6, 2.8) / (0.45 + 0.55 * spot);
    return max(line, spot * exp(-dot(q, q)));
}

void main() {
    vec2 size = vec2(textureSize(InSampler, 0));
    ivec2 p = ivec2(gl_FragCoord.xy);
    ivec2 q = p;
    q.y = q.y == 0 && q.x < 64 ? 1 : q.y;           // the rig's row
    vec3 world = texelFetch(InSampler, q, 0).rgb;
    float t = cue(0).x;
    if (cam.w < 0.5 || t < 0.0 || t >= Last.x) {
        fragColor = vec4(world, 1.0);
        return;
    }
    float k = max(2.0, floor(size.y / 360.0 + 0.5));            // pixels per line
    vec2 px = vec2(gl_FragCoord.x - size.x * 0.5, size.y - gl_FragCoord.y);
    float lines = size.y / k, across = size.x / k;
    vec2 u = px / k;                                            // x from the middle, y from the top
    vec2 d = vec2(u.x, u.y - floor(lines * 0.5) - 0.5);         // from the middle line
    float tall, gain, wide, spot;
    vec3 c = vec3(0.0);

    if (t < When.x) {
        fall(t, tall, gain, wide, spot);
        if (tall > 0.004) {
            float y = (gl_FragCoord.y / size.y - 0.5) / tall + 0.5, tap = 1.0 / (size.y * tall);
            if (abs(y - 0.5) < 0.5) {
                for (int i = 0; i < 12; i++) {
                    vec2 at = vec2(texCoord.x, y + tap * ((float(i) + 0.5) / 12.0 - 0.5));
                    at.y = max(at.y, 1.5 / size.y);
                    c += textureLod(InSampler, clamp(at, 0.0, 1.0), 0.0).rgb / 12.0;
                }
                c = mix(c, vec3(luma(c)), clamp(gain * 0.12, 0.0, 0.8)) * gain;
                c += 0.05 * (gain - 1.0);
            }
        }
        c = max(c, vec3(0.96, 0.98, 1.0) * beam(d, wide, spot, across) * clamp((t - 7.2) / 0.6, 0.0, 1.0));
    } else if (t < When.w) {
        float top = floor(lines * 0.10), off = t - When.z, on = t - When.x;
        ivec3 cur = data(ivec2(int(t) & 63, 32 + (int(t) >> 6)));
        fall(max(off, 0.0), tall, gain, wide, spot);
        if (off < 0.0) {
            // coming on: a line opens to the full height and calms down
            float open = out3((on - 1.0) / 7.0), first = out3(on / 2.0);
            float line = floor(u.y), f = (px.y - line * k) / k;
            float lit = clamp((0.667 - f) * k + 0.5, 0.0, 1.0);     // two thirds of a line light up
            if (abs(d.y) < max(open * lines * 0.5, 0.6) && abs(d.x) < across * 0.5 * first) {
                float hot = exp(-on / 4.5);
                c = empty(u.x, t < When.y + 4.0 ? -1.0 : line - top, lit) + INK * hot * (0.25 + 0.55 * (1.0 - open)) * mix(0.55, 1.0, lit);
                float v = light(u.x, line, 1.0 / k, t, top, cur);
                c += INK * v * mix(0.42, 1.0, lit);
            }
        } else {
            float y = (u.y - lines * 0.5) / tall + lines * 0.5, tap = 1.0 / (k * tall);
            if (tall > 0.004 && y > 0.0 && y < lines) {
                float v = 0.0, lit = clamp((0.667 - fract(y)) * k * tall + 0.5, 0.0, 1.0);
                lit = mix(lit, 0.667, clamp(off * 2.0, 0.0, 1.0));      // stretched lines would beat with the pixels
                for (int i = 0; i < 10; i++) {
                    v += light(u.x, floor(y + tap * ((float(i) + 0.5) / 10.0 - 0.5)), 1.0 / k, When.z, top, cur) / 10.0;
                }
                c = (empty(u.x, floor(y) - top, lit) + INK * v * mix(0.42, 1.0, lit)) * gain;
                c += 0.05 * (gain - 1.0) * INK;
            }
            c = max(c, vec3(0.62, 1.0, 0.70) * beam(d, wide, spot, across) * clamp((off - 7.2) / 0.6, 0.0, 1.0));
        }
        c = min(c, vec3(0.80, 1.0, 0.84));
    } else {
        float x = (t - When.w) / (Last.x - When.w);
        c = world * x * x * (3.0 - 2.0 * x);
    }
    fragColor = vec4(c, 1.0);
}
