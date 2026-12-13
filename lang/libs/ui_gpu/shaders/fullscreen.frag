#version 450
// P3.11d fullscreen fragment shader.
//
// Emits four exact quadrants in RGBA8 so the readback assertion does not depend
// on interpolation precision: top-left red, top-right green, bottom-left blue,
// bottom-right white. A pipeline-layout push constant tints the result, which
// lets the test prove the pipeline layout and pushed bytes are really used
// (exact 0/1 channel masks stay exact under UNORM conversion).
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 out_color;

layout(push_constant) uniform Tint {
    vec4 color;
} tint;

void main() {
    vec4 base;
    if (v_uv.x < 0.5) {
        if (v_uv.y < 0.5) {
            base = vec4(1.0, 0.0, 0.0, 1.0);
        } else {
            base = vec4(0.0, 0.0, 1.0, 1.0);
        }
    } else {
        if (v_uv.y < 0.5) {
            base = vec4(0.0, 1.0, 0.0, 1.0);
        } else {
            base = vec4(1.0, 1.0, 1.0, 1.0);
        }
    }
    out_color = base * tint.color;
}
