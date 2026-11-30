shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back;
#include "res://assets/tri_point_filter.gdshaderinc"

// The backdrop tiles around the bay in U. Its V coordinates extend past the
// 32-pixel image, where N64 clamp mode repeats the last row instead of wrapping.
uniform sampler2D mountain_texture : source_color, filter_linear, repeat_enable;

void fragment() {
	vec2 sample_uv = vec2(UV.x, clamp(UV.y, 0.5 / 32.0, 31.5 / 32.0));
	vec4 texel = sample_three_point(mountain_texture, sample_uv, true, false);
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	ROUGHNESS = 1.0;
}
