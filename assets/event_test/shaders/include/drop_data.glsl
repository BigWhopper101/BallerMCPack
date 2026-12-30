// Written by gen_drop.py from incident/project/drop_plan.py. Ticks from the drop.
const float LEAD = 300.0, END = 150.0, FIRST = -75.0, SECOND = -37.0, RISER = -75.0, FOV = 70.0;
const int WAVEN = 16;
// from where; from tick
const vec4 WAVE_AT[WAVEN] = vec4[](vec4(0.00, 15.00, 0.00, -183.0), vec4(0.00, 13.00, -4.00, -176.0), vec4(3.20, 4.00, -3.20, -169.0), vec4(-1.00, -3.00, 2.00, -162.0), vec4(0.00, -14.00, 1.00, -155.0), vec4(0.00, 3.00, -3.00, -150.0), vec4(0.00, -15.00, 0.00, -75.0), vec4(0.00, 3.00, 3.00, -37.0), vec4(0.00, 0.00, 0.00, 0.0), vec4(-9.50, 9.60, -3.50, 38.5), vec4(9.50, 11.20, 3.50, 46.9), vec4(-3.50, 7.40, 8.65, 56.2), vec4(3.50, 9.40, -8.65, 60.9), vec4(3.50, 10.80, 8.65, 65.6), vec4(8.50, -11.40, -4.00, 70.3), vec4(-7.50, -10.80, 6.30, 75.0));
// how far, how long until a block is dark
const vec2 WAVE_BY[WAVEN] = vec2[](vec2(6.0, 10.0), vec2(6.5, 10.0), vec2(6.0, 10.0), vec2(7.5, 10.0), vec2(6.5, 10.0), vec2(6.0, 24.0), vec2(8.5, 26.0), vec2(9.5, 24.0), vec2(21.5, 34.0), vec2(3.6, 30.0), vec2(3.6, 30.0), vec2(3.6, 30.0), vec2(3.6, 30.0), vec2(3.6, 30.0), vec2(3.6, 30.0), vec2(3.6, 30.0));
