#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// copies the rig row off the screen into a 64x1 target of its own
void main() { fragColor = texelFetch(InSampler, ivec2(int(texCoord.x * 64.0), 0), 0); }
