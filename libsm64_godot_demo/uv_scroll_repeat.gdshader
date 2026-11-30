shader_type canvas_item;
render_mode blend_mix;

uniform float uv_loop = 2.0;
uniform sampler2D albedo_texture : source_color, filter_linear, repeat_enable;

uniform bool scroll_x = true;
uniform bool scroll_y = false;
uniform float scroll_speed_x = 1.0;
uniform float scroll_speed_y = 0.0;
uniform float alpha = 0.7;

void fragment() {
	vec2 scroll = vec2(
		scroll_x ? scroll_speed_x : 0.0,
		scroll_y ? scroll_speed_y : 0.0
	);

	vec2 sampled_uv = UV * uv_loop + scroll * TIME;
	COLOR = texture(albedo_texture, sampled_uv);
	COLOR.a *= alpha;
}
