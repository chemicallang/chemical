#version 450
// P3.11g R8 glyph-atlas fragment shader.
//
// The atlas is sampled with a nearest/clamp sampler, so a 1:1 quad lands on
// exact texels (matching the CPU glyph blit, which is also nearest). The red
// channel is the glyph coverage. The source term is premultiplied by
// `color.a * opacity * coverage`; the pipeline blends with
// (ONE, ONE_MINUS_SRC_ALPHA), the same source-over convention the CPU
// `Rasterizer` uses for glyphs. There is no tint, filtering or synthetic pixel.
layout(location = 0) in vec2 v_uv;
layout(location = 1) in vec4 v_color;
layout(location = 2) in float v_opacity;
layout(location = 0) out vec4 out_color;
layout(binding = 0) uniform sampler2D glyph_atlas;

void main() {
    float cov = texture(glyph_atlas, v_uv).r;
    float alpha = clamp(v_color.a * v_opacity * cov, 0.0, 1.0);
    out_color = vec4(v_color.rgb * alpha, alpha);
}
