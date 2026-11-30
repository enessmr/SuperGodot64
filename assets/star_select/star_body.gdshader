shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque;
#include "res://assets/tri_point_filter.gdshaderinc"
uniform sampler2D star_surface : source_color, filter_linear, repeat_disable;
uniform bool collected = false;
varying vec2 environment_uv;
varying vec3 native_shade;
void vertex() {
	vec3 n = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
	// Original G_TEXTURE_GEN, 0x07C0 texture scale and 32x32 star surface.
	environment_uv = (n.xy * vec2(1.0, -1.0) + 1.0) * (31.0 / 64.0);
	float light = max(dot(n, normalize(vec3(40.0))), 0.0);
	native_shade = min(vec3(3.0, 5.0, 23.0) / 255.0 + light * vec3(30.0, 50.0, 230.0) / 255.0, vec3(1.0));
}
void fragment() {
	if (collected) {
		ALBEDO = sample_three_point(star_surface, environment_uv, false, false).rgb;
	} else {
		// N64 blends the blue model at alpha 120 against this menu's white
		// background in display color space. Precompose before Godot's linear
		// framebuffer blend so Forward+ and Compatibility agree.
		vec3 display_color = mix(vec3(1.0), native_shade, 120.0 / 255.0);
		vec3 linear_color = pow((display_color + 0.055) / 1.055, vec3(2.4));
		ALBEDO = OUTPUT_IS_SRGB ? display_color : linear_color;
	}
}
