// Written by gen_drop.py from incident/project/drop_plan.py. Ticks from the drop.
const float LEAD = 300.0, END = 150.0, FIRST = -75.0, SECOND = -37.0, RISER = -75.0;
// the lights: from tick, how much is left; and when they come back
const vec2 DIM[4] = vec2[](vec2(-230.0, 0.80), vec2(-150.0, 0.52), vec2(-75.0, 0.30), vec2(-37.0, 0.16)), BACK = vec2(75.0, 148.0);
const int WAVEN = 1;
// from where; from tick
const vec4 WAVE_AT[WAVEN] = vec4[](vec4(0.00, 0.00, 0.00, 0.0));
// how far, how long until a block is dark
const vec2 WAVE_BY[WAVEN] = vec2[](vec2(60.0, 85.0));
