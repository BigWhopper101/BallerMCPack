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
    vec4 When;      // the tube comes on, its picture stands, the tube goes off, the world comes back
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

// the banner: a solid block with the lettering cut out
float banner(float x, float line) {
    if (abs(x) > BOX.x * 0.5 || line < 0.0 || line >= BOX.y) {
        return 0.0;
    }
    vec2 e = vec2(BOX.x * 0.5 - abs(x), min(line, BOX.y - 1.0 - line) + 0.5);
    float inset = min(e.x, e.y);
    if (inset > 2.0 && inset < 3.6) {
        return 0.03;
    }
    return 0.64 * (1.0 - 0.96 * textureLod(LogoSampler, vec2(x / BOX.x + 0.5, (line + 0.5) / BOX.y), 0.0).r);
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
        v = banner(x, y);
    } else {
        int l = int(y - BOX.y) - 13;
        float a = (x + BOX.x * 0.5 - w * 0.5) / DOT, b = a + w / DOT;
        float edge = max(floor(b), a);
        v = mix(dot_(a, l, t, cur), dot_(b, l, t, cur), (b - edge) / (b - a));
    }
    return v;
}

float out3(float x) { x = 1.0 - clamp(x, 0.0, 1.0); return 1.0 - x * x * x; }

// ---- switching off, for the world and for the terminal
// The power is cut: the picture swells for a moment, then nothing holds it up
// any more. It does not ease, it falls at once and gets slower (a discharge).
const float CUT = 1.6, DROP = 1.25, SWELL = 0.035;
float tallAt(float t) { return t < CUT ? 1.0 + SWELL * out3(t / CUT) : (1.0 + SWELL) * exp(-(t - CUT) / DROP); }
// the sides fall faster than the middle. x = -1..1, a = tallAt
float pinch(float x, float a) { return 1.0 - 0.62 * x * x * clamp(1.0 - a, 0.0, 1.0); }
// when the falling picture let go of a point at height q (0 middle, 1 edge)
float leftAt(float x, float q) {
    float b = 0.62 * x * x;
    float a = b < 0.001 ? q : (b - 1.0 + sqrt((1.0 - b) * (1.0 - b) + 4.0 * b * q)) / (2.0 * b);
    return CUT - DROP * log(clamp(a / (1.0 + SWELL), 0.001, 1.0));
}
// what is left of the picture: a line, thick in the middle, that runs together
// into a dot, and the dot takes its time. d = from the middle, in lines
float wideAt(float t, float across) { return across * 0.72 * exp(-max(t - 4.0, 0.0) / 1.75) + 6.5; }
float ember(vec2 d, float t, float across) {
    float half_ = wideAt(t, across);
    float x = abs(d.x) / half_;
    float thick = 0.55 + (0.5 + 1.5 * exp(-max(t - 9.0, 0.0) / 8.0)) * exp(-x * x * 5.0) * clamp((t - 4.0) / 3.0, 0.0, 1.0);
    float b = clamp((t - 3.6) / 1.4, 0.0, 1.0) * exp(-max(t - 11.0, 0.0) / 6.0) * (1.0 - smoothstep(24.0, 30.0, t));
    return b * exp(-d.y * d.y / (thick * thick)) * (1.0 - smoothstep(0.55, 1.0, x));
}

// ---- switching on: the tube has a picture before it can hold it
float openAt(float t) {             // height: shoots up, rings, stands
    float x = t - 1.5;
    return x < 0.0 ? 0.0 : x > 11.0 ? 1.0 : 1.0 - exp(-x / 1.45) * cos(x * 0.95);
}
const float GRAB = 8.0, ROLL = 0.21;
float rollAt(float t) {             // in screens: runs through, then the sync grabs it
    float x = t - GRAB;
    return x < 0.0 ? 0.24 - ROLL * x : x > 8.0 ? 0.0 : 0.24 * exp(-x / 1.25) * cos(x * 1.15);
}
float leanAt(float y, float t) {    // how far a line is pushed sideways
    if (t > 16.0) {
        return 0.0;
    }
    float calm = 1.0 - smoothstep(12.0, 16.0, t);
    return calm * (26.0 * exp(-t / 3.2) * sin(y * 0.021 + t * 1.3) + 46.0 * exp(-y / 26.0) * exp(-max(t - 4.0, 0.0) / 3.0));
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
    if (t >= When.w) {
        float x = (t - When.w) / (Last.x - When.w);
        fragColor = vec4(world * x * x * (3.0 - 2.0 * x), 1.0);
        return;
    }
    float k = max(2.0, floor(size.y / 360.0 + 0.5));            // pixels per line
    float lines = size.y / k, across = size.x / k;
    vec2 u = vec2(gl_FragCoord.x - size.x * 0.5, size.y - gl_FragCoord.y) / k;      // x from the middle, y from the top
    vec2 d = vec2(u.x, u.y - floor(lines * 0.5 + 0.01) - 0.5);         // from the middle line
    float side = 2.0 * u.x / across, q1 = abs(u.y / lines - 0.5) * 2.0;
    float line = floor(u.y);
    float lit = clamp((0.667 - fract(u.y)) * k + 0.5, 0.0, 1.0);    // two thirds of a line light up
    float top = floor(lines * 0.10 + 0.01);      // the 0.01: 1080 / 3 is not quite 360 on every card
    vec3 c = vec3(0.0);

    if (t < When.x || t >= When.z) {
        bool term = t >= When.z;
        float off = term ? t - When.z : t;
        ivec3 cur = data(ivec2(int(When.z) & 63, 32 + (int(When.z) >> 6)));
        float a = tallAt(off), tall = a * pinch(side, a), run = abs(d.x) / wideAt(off, across);
        tall *= mix(1.0, sqrt(max(1.0 - run * run, 0.0)), clamp((off - 3.0) / 2.0, 0.0, 1.0));     // the ends run together
        float gain = off < CUT ? 1.0 + 0.25 * off / CUT : 1.25 * pow(1.0 / a, 0.85);
        float flat_ = clamp((1.0 - a) * 3.0, 0.0, 1.0);     // the lines run together
        if (q1 < tall && a > 0.006) {
            float y = (u.y / lines - 0.5) / tall + 0.5, tap = 1.0 / (size.y * tall);
            if (term) {
                float v = 0.0;
                for (int i = 0; i < 10; i++) {
                    v += light(u.x, floor((y + tap * ((float(i) + 0.5) / 10.0 - 0.5)) * lines), 1.0 / k, When.z, top, cur) / 10.0;
                }
                c = (mix(empty(u.x, y * lines - top, lit), mix(GAPS, LINES, 0.33), flat_) + INK * v * mix(mix(0.42, 1.0, lit), 0.8, flat_)) * gain;
                c += 0.045 * (gain - 1.0) * INK;
            } else {
                for (int i = 0; i < 12; i++) {
                    vec2 at = vec2(texCoord.x, 1.0 - y + tap * ((float(i) + 0.5) / 12.0 - 0.5));
                    at.y = max(at.y, 1.5 / size.y);
                    c += textureLod(InSampler, clamp(at, 0.0, 1.0), 0.0).rgb / 12.0;
                }
                c = mix(c, vec3(luma(c)), clamp(gain * 0.09 - 0.1, 0.0, 0.85)) * gain + 0.035 * (gain - 1.0);
            }
        } else {
            // the phosphor keeps the picture for a moment where the beam is gone
            float since = off - leftAt(side, min(q1, 1.0));
            float keep = 0.66 * exp(-max(since, 0.0) / 4.6) * (1.0 - smoothstep(18.0, 26.0, off)) * mix(0.55, 1.0, lit);
            if (term) {
                c = INK * keep * (light(u.x, line, 1.0 / k, When.z, top, cur) + 0.05);
            } else {
                c = mix(vec3(luma(world)) * vec3(0.86, 1.0, 1.06), world, 0.35) * keep;
            }
        }
        c = max(c, (term ? vec3(0.66, 1.0, 0.74) : vec3(0.95, 0.98, 1.0)) * ember(d, off, across));
        c = min(c, term ? vec3(0.80, 1.0, 0.84) : vec3(1.0));
    } else {
        float on = t - When.x;
        ivec3 cur = data(ivec2(int(t) & 63, 32 + (int(t) >> 6)));
        float open = openAt(on);
        if (on < 16.0) {
            float hot = exp(-on / 3.4), v = 0.0, bar = 0.0, box = 0.0;
            if (q1 < open) {
                float tap = 1.0 / (k * max(open, 0.02)), wrap = lines * 1.08, x = u.x + leanAt(u.y, on);
                float y = (u.y - lines * 0.5) / max(open, 0.02) + lines * 0.5 + rollAt(on) * wrap;
                int n = open < 0.9 ? 8 : 1;
                for (int i = 0; i < n; i++) {
                    float l = mod(floor(y + (n > 1 ? tap * ((float(i) + 0.5) / 8.0 - 0.5) : 0.0)), wrap);
                    if (l < lines) {
                        v += light(x, floor(l), 1.0 / k, t, top, cur) / float(n);
                        box += abs(x) < BOX.x * 0.5 && l >= top && l < top + BOX.y ? 1.0 / float(n) : 0.0;
                    } else {
                        bar += 1.0 / float(n);              // the gap between two pictures
                    }
                }
                c = mix(LINES, GAPS, lit) * (1.0 - 0.6 * box) + INK * hot * (0.16 + 0.5 * exp(-(on - 1.5) / 1.3)) * mix(0.6, 1.0, lit);
                c = c * (1.0 - 0.9 * bar) + INK * v * (1.0 + 0.7 * hot) * mix(0.42, 1.0, lit);
            }
            float w = across * 0.5 * out3(on / 1.6);        // the first line
            c = max(c, vec3(0.66, 1.0, 0.74) * exp(-d.y * d.y / 0.6) * (1.0 - smoothstep(0.7, 1.0, abs(d.x) / max(w, 1.0))) * exp(-max(on - 1.5, 0.0) / 0.5));
        } else {
            c = empty(u.x, line - top, lit) + INK * light(u.x, line, 1.0 / k, t, top, cur) * mix(0.42, 1.0, lit);
        }
        c = min(c, vec3(0.80, 1.0, 0.84));
    }
    fragColor = vec4(c, 1.0);
}
