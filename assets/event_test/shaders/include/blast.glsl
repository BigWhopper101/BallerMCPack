#ifndef EVENT_TEST_BLAST_GLSL
#define EVENT_TEST_BLAST_GLSL
// THE EXPLOSION. All shapes here so the volume and the finishing pass agree.
// cue 0 = it goes off (value: size in blocks, about 40 indoors, 300 outside)
// cue 1 = everything draws in before it (value: ticks that takes)
// cue 2 = white (value: ticks it holds), what comes after is hidden behind it
// cue 3 = speed in percent (value 100 = normal; no ticks used)
struct Blast {
    float t;        // seconds since it went off, below 0 = not yet
    float real;     // the same, not slowed down: the flash never is
    float S;        // size
    float R;        // fireball radius
    vec3 C;         // fireball centre
    float shock;    // radius of the shock front
    float heat;     // 1 at the start, cools down
    float light;    // how much it lights the world
};
Blast blast() {
    Blast b;
    vec2 go = cue(0), sp = cue(3);
    b.t = go.x / 20.0 * (sp.x > NEVER && sp.y > 0.0 ? sp.y / 100.0 : 1.0);
    b.S = max(go.y, 1.0);
    b.real = max(go.x / 20.0, 0.0);
    if (go.x < 0.0) {
        b.t = -1.0;
    }
    float t = max(b.t, 0.0);
    b.R = b.S * (0.30 * (1.0 - exp(-t * 3.2)) + 0.16 * (1.0 - exp(-t * 0.45)));
    b.C = vec3(0.0, b.S * 0.42 * (1.0 - exp(-t * 0.30)) * smoothstep(0.0, 2.5, t), 0.0);
    b.shock = b.S * (0.10 * (1.0 - exp(-t * 20.0)) + 0.62 * t);
    b.heat = exp(-t * 0.15);
    b.light = 26.0 * exp(-b.real * 7.0) + 4.2 * exp(-t * 0.40);
    return b;
}
// fire, from the coldest that still glows to the hottest
vec3 fire(float x) {
    vec3 c = mix(vec3(0.0), vec3(0.10, 0.018, 0.055), smoothstep(0.0, 0.25, x));
    c = mix(c, vec3(0.56, 0.125, 0.22), smoothstep(0.2, 0.45, x));
    c = mix(c, vec3(1.9, 0.72, 0.52), smoothstep(0.42, 0.72, x));
    return mix(c, vec3(5.5, 4.3, 3.7), smoothstep(0.68, 1.0, x));
}
#endif
