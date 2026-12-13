#version 450
// P3.11e fullscreen textured-triangle vertex shader.
//
// No vertex buffer or attribute is bound: three vertices generated from
// gl_VertexIndex cover the whole viewport. uv is 0..1 across the target and is
// sampled by the fragment stage. v=0 is the top of the uploaded image, matching
// the CPU RGBA8 buffer's row order.
layout(location = 0) out vec2 v_uv;

void main() {
    vec2 uv = vec2(float((gl_VertexIndex << 1) & 2), float(gl_VertexIndex & 2));
    v_uv = uv;
    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
}
