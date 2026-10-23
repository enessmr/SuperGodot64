shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D logo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 cap_color : source_color = vec4(0.88627451, 0.03921569, 0.03921569, 1.0);
uniform int alpha_mode : hint_enum("Alpha Cut", "Alpha", "Alpha Hash") = 0;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float alpha_cut_threshold : hint_range(0.0, 1.0) = 0.5;
// Keep disabled for the cap: logo alpha reveals red fabric, rather than holes.
uniform bool use_texture_alpha = false;

varying vec3 object_position;

void vertex() {
	object_position = VERTEX;
}

float hash_cell(vec3 cell) {
	return fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float alpha_hash_threshold(vec3 position) {
	// Hash object-space cells at the pixel footprint; blend adjacent resolutions
	// so the pattern remains attached to the model as its screen size changes.
	float footprint = max(length(dFdx(position)), length(dFdy(position)));
	float level = log2(max(footprint, 0.000001));
	float lower_size = exp2(floor(level));
	float blend = fract(level);
	float lower_hash = hash_cell(floor(position / lower_size));
	float upper_hash = hash_cell(floor(position / (lower_size * 2.0)));
	float threshold = mix(lower_hash, upper_hash, blend);
	// Restore a uniform distribution after blending two uniform hashes.
	float edge = min(blend, 1.0 - blend);
	if (edge < 0.000001) {
		return threshold;
	}
	if (threshold < edge) {
		return threshold * threshold / (2.0 * edge * (1.0 - edge));
	}
	if (threshold > 1.0 - edge) {
		float remaining = 1.0 - threshold;
		return 1.0 - remaining * remaining / (2.0 * edge * (1.0 - edge));
	}
	return (threshold - 0.5 * edge) / (1.0 - edge);
}

void fragment() {
	vec4 logo = texture(logo_texture, UV);
	vec3 mixed_logo = clamp(logo.rgb + cap_color.rgb, vec3(0.0), vec3(1.0));
	// Transparent texels contain white RGB; alpha masks them back to cap red.
	ALBEDO = mix(cap_color.rgb, mixed_logo, logo.a);
	ROUGHNESS = 1.0;
	float coverage = clamp(opacity * cap_color.a * (use_texture_alpha ? logo.a : 1.0), 0.0, 1.0);
	if (alpha_mode == 1) {
		ALPHA = coverage;
	} else {
		float threshold = alpha_cut_threshold;
		if (alpha_mode == 2) {
			threshold = alpha_hash_threshold(object_position);
		}
		if (coverage <= 0.0 || coverage < threshold) {
			discard;
		}
		ALPHA = 1.0;
	}
}
