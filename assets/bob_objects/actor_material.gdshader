shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://assets/tri_point_filter.gdshaderinc"

uniform sampler2D actor_texture : source_color, filter_linear, repeat_disable, hint_default_white;
uniform bool use_texture = false;
uniform bool wrap_s = false;
uniform bool wrap_t = false;
uniform vec3 ambient_color : source_color = vec3(0.5);
uniform vec3 diffuse_color : source_color = vec3(1.0);
uniform vec3 light_direction = vec3(40.0);
uniform bool unlit = false;
uniform bool billboard = false;
uniform float billboard_scale = 1.0;
varying vec3 actor_light;

void vertex() {
	if (billboard) {
		// geo_process_billboard preserves the joint origin, but resets inherited GEO_SCALE.
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * billboard_scale, INV_VIEW_MATRIX[1] * billboard_scale, INV_VIEW_MATRIX[2] * billboard_scale, MODEL_MATRIX[3]);
	}
	// Preserve the original SM64 Lights1 shading. The mesh still participates
	// in the directional-light shadow pass through its cast_shadow setting.
	vec3 view_normal = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	actor_light = clamp(ambient_color + diffuse_color * max(dot(view_normal, normalize(light_direction)), 0.0), vec3(0.0), vec3(1.0));
}

void fragment() {
	vec2 coordinates = UV;
	if (wrap_s) { coordinates.x = fract(coordinates.x); }
	if (wrap_t) { coordinates.y = fract(coordinates.y); }
	vec4 texel = use_texture ? sample_three_point(actor_texture, coordinates, wrap_s, wrap_t) : vec4(1.0);
	if (texel.a < 0.05) { discard; }
	ALBEDO = texel.rgb * (unlit ? vec3(1.0) : actor_light);
}
