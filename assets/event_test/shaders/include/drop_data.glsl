// Written by gen_drop.py from incident/project/drop_plan.py. Ticks from the drop.
const float LEAD = 300.0, END = 150.0, FIRST = -75.0, SECOND = -37.0, RISER = -75.0, SHAKE = 0.0220;
const int JOLTN = 5;
// from tick, how far (parts of the height), how fast it is gone
const vec3 JOLTS[JOLTN] = vec3[](vec3(-230.0, 0.0040, 4.0), vec3(-150.0, 0.0040, 4.0), vec3(-75.0, 0.0140, 4.5), vec3(-37.0, 0.0180, 4.5), vec3(0.0, 0.0200, 6.0));
