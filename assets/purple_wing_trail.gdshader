shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

void vertex() {
	// Trail3D encodes billboard tangents and signed half-width in CUSTOM0.
	// A custom material must expand the centerline into a ribbon itself.
	if (dot(CUSTOM0.xyz, CUSTOM0.xyz) > 0.00001) {
		vec3 camera_local = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		vec3 side = cross(VERTEX - camera_local, CUSTOM0.xyz);
		if (dot(side, side) > 0.00001) {
			VERTEX += CUSTOM0.w * normalize(side);
		}
	}
}

void fragment() {
	float center = max(0.0, 1.0 - abs(UV.y * 2.0 - 1.0));
	ALBEDO = mix(vec3(1.0, 0.0, 0.0), vec3(1.0, 0.25, 0.25), center);
	ALPHA = COLOR.a * pow(center, 1.6);
}
