#version 450
// P3.11h RGBA image-quad fragment shader.
//
// The source image is uploaded premultiplied (r*a/255, g*a/255, b*a/255, a) so
// that both nearest and bilinear sampling match the CPU image path, which
// interpolates premultiplied channels to avoid transparent-pixel fringing.
// Binding 0 is a nearest/clamp sampler and binding 1 a linear/clamp sampler on
// the same image view; the per-quad `v_linear` selects one. The output is
// premultiplied and blended with (ONE, ONE_MINUS_SRC_ALPHA), the CPU
// `Rasterizer`'s source-over convention. There is no tint or synthetic pixel.
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_opacity;
layout(location = 2) in float v_linear;
layout(location = 0) out vec4 out_color;
layout(binding = 0) uniform sampler2D image_nearest;
layout(binding = 1) uniform sampler2D image_linear;

void main() {
    vec4 nearest = texture(image_nearest, v_uv);
    vec4 linear = texture(image_linear, v_uv);
    vec4 s = mix(nearest, linear, clamp(v_linear, 0.0, 1.0));
    float opacity = clamp(v_opacity, 0.0, 1.0);
    float alpha = clamp(s.a * opacity, 0.0, 1.0);
    out_color = vec4(s.rgb * opacity, alpha);
}
