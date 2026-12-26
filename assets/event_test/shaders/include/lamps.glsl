#ifndef EVENT_TEST_LAMPS_GLSL
#define EVENT_TEST_LAMPS_GLSL
// LIGHT: the same building, lit like a film.
// cue 0 = on (value: how strong, 100), 1 = off again (value: ticks),
// cue 2 = the crystal surges (value 0..511), 3 = beat clock (value: how much),
// cue 4 = alarm lamps (value: turns a minute), 5 = coolant on the floor (value:
// how wet, 100), 6 = steam in the air (value 100 = normal), 7 = house lights go
// down (value: percent left).
const int LAMPS = 4;
vec3 lampAt(int i) {
    float a = 0.785 + 1.5708 * float(i);
    return vec3(cos(a) * 11.0, 30.2, sin(a) * 11.0);
}
vec3 lampDir(int i) {
    vec2 c = cue(4);
    float a = c.x * c.y / 1200.0 * 6.28318 + float(i) * 1.5708;
    return normalize(vec3(cos(a), -0.42, sin(a)));
}
float lampOn() { vec2 c = cue(4); return ease(c.x / 12.0); }
// how much the crystal shines right now
float surge() {
    float on = ease(cue(0).x / 40.0) * cue(0).y / 100.0;
    vec2 s = cue(2), b = cue(3);
    float x = 0.55;
    if (s.x > -4.0) {
        x += s.y / 511.0 * 2.6 * smoothstep(-4.0, 0.0, s.x) * exp(-max(s.x, 0.0) / 14.0);
    }
    if (b.x > 0.0) {
        x += b.y / 511.0 * exp(-fract(b.x / 9.375) * 3.5);
    }
    x *= 0.93 + 0.07 * sin(now() * 0.7) * sin(now() * 0.23);
    return on * x * (cue(1).x > 0.0 ? 1.0 - ease(cue(1).x / max(cue(1).y, 1.0)) : 1.0);
}
const vec3 STONE = vec3(1.0, 0.40, 0.86);
const vec3 RED = vec3(1.0, 0.085, 0.035);
#endif
