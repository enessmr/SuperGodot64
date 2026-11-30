shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;
#include "res://assets/tri_point_filter.gdshaderinc"
uniform sampler2D water_texture : source_color, filter_linear, repeat_enable;
uniform float native_tick = 0.0;
uniform int quad_speed = 0;
uniform float quad_scale = 1.0;
uniform float quad_direction = 1.0;
uniform float opacity = 0.588235294;
vec2 quad_uv(float tick, float corner) {
	// SM64's sins/coss table indexes angles in steps of sixteen units.
	float units = mod(tick * float(quad_speed) + corner * quad_direction * 16384.0, 65536.0);
	float angle = floor(units / 16.0) * 6.28318530718 / 4096.0;
	vec2 fixed_uv = vec2(sin(angle), cos(angle)) * 32.0 * (32.0 * quad_scale - 1.0);
	return vec2(ivec2(fixed_uv)) / 1024.0 + vec2(0.5 / 32.0);
}
void vertex() {
	if (quad_speed != 0) {
		UV = mix(quad_uv(floor(native_tick), UV.x), quad_uv(floor(native_tick) + 1.0, UV.x), fract(native_tick));
	} else {
		UV.x += native_tick * 70.0 / 1024.0;
	}
}
void fragment() {
	vec4 texel = sample_three_point(water_texture, UV, true, true);
	ALBEDO = texel.rgb;
	ALPHA = texel.a * opacity;
}
