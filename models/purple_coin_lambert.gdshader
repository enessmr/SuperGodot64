shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
#include "res://assets/tri_point_filter.gdshaderinc"

uniform sampler2D environment_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D vertex_color_texture : source_color, filter_linear_mipmap, repeat_enable;

void fragment() {
	// The source export has no Env5 UVs or TexGen data, so approximate its
	// environment mapping with the view normal. The color atlas is baked.
	vec3 vertex_rgb = sample_three_point(vertex_color_texture, UV, false, false).rgb;
	vec2 centered = NORMAL.xy * 0.5;
	float angle = 0.020477919858394117;
	mat2 rotation = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
	vec2 env_uv = rotation * centered * 2.0263671875 + vec2(0.5, 0.4150390625) + vec2(-0.9521484375, -0.0390625);
	vec3 tex_rgb = sample_three_point(environment_texture, env_uv, true, true).rgb;

	// The two TEV color stages recorded in the model's materials.txt.
	vec3 first = clamp((mix(vertex_rgb, tex_rgb, tex_rgb) + vertex_rgb - vec3(127.0 / 255.0)) * 0.5, 0.0, 1.0);
	ALBEDO = clamp((vertex_rgb * first + vec3(24.0, 8.0, 4.0) / 255.0) * 2.0, 0.0, 1.0);
}
