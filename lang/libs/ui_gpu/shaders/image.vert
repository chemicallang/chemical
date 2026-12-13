#version 450
// P3.11h RGBA image-quad batch vertex shader.
//
// One vertex buffer holds four vertices per image quad. Positions are device
// pixels (the C shim multiplies the caller's logical destination rectangle by
// the requested 1x/2x scale); the push constant carries the target extent so
// the shader maps into Vulkan NDC (framebuffer y grows downward). UVs address
// the caller-uploaded premultiplied RGBA8 source image. `a_opacity_linear.x` is
// the per-quad opacity and `a_opacity_linear.y` selects the bilinear sampler
// (0 = nearest, 1 = linear). No texel or pixel is invented here.
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec2 a_opacity_linear;
layout(location = 0) out vec2 v_uv;
layout(location = 1) out float v_opacity;
layout(location = 2) out float v_linear;

layout(push_constant) uniform Target {
    vec4 extent; // xy = target width/height in device pixels
} target;

void main() {
    v_uv = a_uv;
    v_opacity = a_opacity_linear.x;
    v_linear = a_opacity_linear.y;
    vec2 ndc = vec2((a_pos.x / target.extent.x) * 2.0 - 1.0,
                    (a_pos.y / target.extent.y) * 2.0 - 1.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
}
