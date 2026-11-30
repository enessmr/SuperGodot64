shader_type spatial;
render_mode cull_back;
#include "res://assets/tri_point_filter.gdshaderinc"

// The N64 draws Bowser and Peach as two equal-sized texture LOD tiles.
// Estimate the original 320x240 texel-to-pixel ratio from screen-space UVs.
uniform sampler2D bowser_texture : source_color, filter_linear, repeat_disable;
uniform sampler2D peach_texture : source_color, filter_linear, repeat_disable;
uniform float reference_height = 240.0;

void fragment() {
	vec2 texel_uv = UV * 32.0;
	float pixel_scale = VIEWPORT_SIZE.y / reference_height;
	vec2 dx = dFdx(texel_uv) * pixel_scale;
	vec2 dy = dFdy(texel_uv) * pixel_scale;
	float texels_per_pixel = max(max(abs(dx.x), abs(dx.y)), max(abs(dy.x), abs(dy.y)));
	float lod_fraction = clamp(texels_per_pixel - 1.0, 0.0, 1.0);
	ALBEDO = mix(sample_three_point(bowser_texture, UV, false, false).rgb, sample_three_point(peach_texture, UV, false, false).rgb, lod_fraction);
}
