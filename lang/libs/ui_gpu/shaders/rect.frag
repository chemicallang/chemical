#version 450
// P3.11f solid-rectangle fragment shader.
//
// The vertex color is already premultiplied (RGB scaled by alpha * per-rect
// opacity), so the pipeline blends with (ONE, ONE_MINUS_SRC_ALPHA). This is the
// same source-over convention the CPU Rasterizer uses. There is no texture
// sample and no per-fragment computation: a rectangle either covers a pixel or
// it does not.
layout(location = 0) in vec4 v_color;
layout(location = 0) out vec4 out_color;

void main() {
    out_color = v_color;
}
