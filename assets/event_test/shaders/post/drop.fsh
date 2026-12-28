#version 330
#extension GL_ARB_separate_shader_objects : require
#include <event_test:fx.glsl>
#include <event_test:drop.glsl>
#include <event_test:surf.glsl>
uniform sampler2D AirSampler;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    if (px.y == 0 && px.x < 64) {
        fragColor = vec4(texelFetch(InSampler, px, 0).rgb, 1.0);        // the rig row, for the passes after this one
        return;
    }
    float t = hit();
    if (cam.w < 0.5 || t < -LEAD - 20.0 || t > END + 40.0) {
        fragColor = pack(texelFetch(InSampler, px, 0).rgb);
        return;
    }
    float run = 1.0 - smoothstep(END - 4.0, END, t);       // the scene's own look ends with it
    vec2 blur, uv = mix(texCoord, shaken(texCoord, t, blur), run);
    blur *= run;
    // ---- the pressure wave: air pressed together bends what is behind it
    float R = waveR(t), press = 0.0;
    vec3 rd = rayDir(uv);
    if (t > 0.0 && t < WAVE_AT + 1.0) {
        vec3 to = HEART - cam.xyz;
        float along = dot(to, rd), miss = length(to - rd * along);
        press = smoothstep(R * 0.72, R, miss) * (1.0 - smoothstep(R, R * 1.10 + 0.3, miss)) * step(0.0, along)
              * smoothstep(2.5, 6.0, t) * (0.55 + 0.9 * noise(rd * 7.0 + 3.0));          // torn, never a clean ring
        vec3 s = toScreen(to);
        vec2 dir = normalize((uv - s.xy) * vec2(OutSize.x / OutSize.y, 1.0) + 1e-5);
        uv = clamp(uv - dir * press * 0.060, 0.0005, 0.9995);
    }
    uv = max(uv, vec2(0.0, 1.5 / OutSize.y));               // never the rig row
    vec3 c = vec3(0.0);
    float n = dither(gl_FragCoord.xy) - 0.5;
    bool fast = dot(blur, blur) > 1e-6;
    for (int i = 0; i < (fast ? 7 : 1); i++) {
        float k = fast ? (float(i) + n) / 6.0 - 0.5 : 0.0;
        c += texture(InSampler, clamp(uv + blur * k, vec2(0.0005, 1.5 / OutSize.y), vec2(0.9995))).rgb;
    }
    c /= fast ? 7.0 : 1.0;
    vec3 scene = c;
    // ---- lamps and cracks. The cracks are pixels of the crystal model at full light:
    // pale, never greener than red or blue. The lanterns are green-white.
    float crack = smoothstep(0.68, 0.80, c.g) * smoothstep(0.002, 0.012, c.r - c.g) * smoothstep(-0.004, 0.004, c.b - c.g);
    float g = glow(t);
    c = c * mix(lamps(t), 1.0, crack);
    c = mix(c, c * (0.35 + 1.35 * g) * PALE, crack);
    // ---- the flash falls on everything around the clamps
    float f = flash(t);
    if (f > 0.004) {
        Surf at = surfAt(uv);
        vec3 P = at.P, nor = at.n;
        float r = max(length(P.xz), 0.1);
        vec3 s1 = vec3(P.x / r * min(r, 6.5), COLLAR, P.z / r * min(r, 6.5)) - P, s2 = vec3(0.0, FOOT, 0.0) - P;
        float l = (0.35 + 0.65 * max(dot(nor, normalize(s1)), 0.0)) / (1.0 + 0.10 * dot(s1, s1))
                + (0.35 + 0.65 * max(dot(nor, normalize(s2)), 0.0)) / (1.0 + 0.06 * dot(s2, s2));
        c += (scene + 0.06) * PALE * l * f * 9.0;
    }
    // ---- dust
    vec2 o = 1.0 / vec2(textureSize(AirSampler, 0));
    vec3 a = texture(AirSampler, texCoord).rgb * 0.36;
    a += (texture(AirSampler, texCoord + o * vec2(1.4, 0.6)).rgb + texture(AirSampler, texCoord + o * vec2(-0.6, 1.4)).rgb
        + texture(AirSampler, texCoord + o * vec2(-1.4, -0.6)).rgb + texture(AirSampler, texCoord + o * vec2(0.6, -1.4)).rgb) * 0.16;
    a *= a;
    a.b = mix(1.0, a.b, run);
    c = c * a.b + (DUSTY * a.r * 1.25 * mix(lamps(t), 1.0, 0.7) + mix(DUSTY, PALE, 0.6) * a.g * 8.0 * 0.50) * run;
    // ---- a lens in the dark: corners fall off, the eyes close at both ends
    vec2 v = texCoord - 0.5;
    c *= 1.0 - 0.55 * run * smoothstep(0.12, 0.62, dot(v, v) * 1.6);
    c *= smoothstep(0.0, 3.0, -LEAD - 1.0 - t) + smoothstep(-LEAD + 1.0, -LEAD + 5.0, t);
    c *= 1.0 - smoothstep(END - 4.0, END - 1.0, t) * (1.0 - smoothstep(END + 4.0, END + 10.0, t));
    fragColor = pack(max(c, 0.0));
}
