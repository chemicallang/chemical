#version 450
// P3.11e texture-sampling fragment shader.
//
// Samples the uploaded UI frame texture through a nearest/clamp sampler. With a
// 1:1 target the fragment center lands exactly on a texel center, so an RGBA8
// UNORM texture read back from an RGBA8 UNORM attachment is byte-exact. There
// is no tint, no filtering and no synthetic pixel: the GPU samples the image
// the caller uploaded.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 out_color;
layout(binding = 0) uniform sampler2D ui_frame;

void main() {
    out_color = texture(ui_frame, v_uv);
}
