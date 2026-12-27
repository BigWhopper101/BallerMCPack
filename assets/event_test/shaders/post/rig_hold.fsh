#version 330
#extension GL_ARB_separate_shader_objects : require
uniform sampler2D InSampler;
uniform sampler2D OldSampler;
layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;
// rig_grab that remembers: while the marker is off screen (the player was just
// teleported, its display is a tick behind) the last row stays good. For an
// effect that covers the whole screen and may not blink.
void main() {
    ivec2 p = ivec2(int(texCoord.x * 64.0), 0);
    bool there = ivec3(texelFetch(InSampler, ivec2(32, 0), 0).rgb * 255.0 + 0.5) == ivec3(66, 77, 67);
    fragColor = there ? texelFetch(InSampler, p, 0) : texelFetch(OldSampler, p, 0);
}
