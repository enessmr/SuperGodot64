shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://assets/tri_point_filter.gdshaderinc"

uniform sampler2D actor_texture : source_color, filter_linear, repeat_disable, hint_default_white;
uniform bool use_texture = false;
uniform vec4 tint_color : source_color = vec4(1.0);
uniform bool wrap_s = false;
uniform bool wrap_t = false;
uniform vec3 ambient_color : source_color = vec3(0.5);
uniform vec3 diffuse_color : source_color = vec3(1.0);
uniform vec3 light_direction = vec3(40.0);
varying vec3 actor_light;

void vertex() {
	// SM64 Lights1 directions are in view space, independent of scene shadows.
	vec3 view_normal = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	actor_light = clamp(ambient_color + diffuse_color * max(dot(view_normal, normalize(light_direction)), 0.0), vec3(0.0), vec3(1.0));
}

void fragment() {
	vec2 coordinates = UV;
	if (wrap_s) { coordinates.x = fract(coordinates.x); }
	if (wrap_t) { coordinates.y = fract(coordinates.y); }
	vec4 texel = use_texture ? sample_three_point(actor_texture, coordinates, wrap_s, wrap_t) : vec4(1.0);
	if (texel.a < 0.05) { discard; }
	ALBEDO = texel.rgb * tint_color.rgb * COLOR.rgb * actor_light;
}
