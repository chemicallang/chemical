#version 450
// P3.11g R8 glyph-atlas quad batch vertex shader.
//
// One vertex buffer holds four vertices per already-shaped glyph quad. Positions
// are device pixels (the C shim multiplies the caller's logical quad origin and
// size by the requested 1x/2x scale); the push constant carries the target
// extent so the shader can map into Vulkan NDC (framebuffer y grows downward).
// UVs address the caller-uploaded R8 atlas page, the color is straight RGBA and
// opacity is the per-glyph alpha multiplier. No texel or pixel is invented here.
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_color;
layout(location = 3) in float a_opacity;
layout(location = 0) out vec2 v_uv;
layout(location = 1) out vec4 v_color;
layout(location = 2) out float v_opacity;

layout(push_constant) uniform Target {
    vec4 extent; // xy = target width/height in device pixels
} target;

void main() {
    v_uv = a_uv;
    v_color = a_color;
    v_opacity = a_opacity;
    vec2 ndc = vec2((a_pos.x / target.extent.x) * 2.0 - 1.0,
                    (a_pos.y / target.extent.y) * 2.0 - 1.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
}
