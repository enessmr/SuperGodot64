shader_type spatial;
render_mode cull_back;

varying vec3 shell_position;

void vertex() {
	shell_position = VERTEX;
}

void fragment() {
	vec3 p = normalize(vec3(shell_position.x / 0.72, (shell_position.y - 0.8) / 0.8, shell_position.z / 0.72));
	vec3 spots[6] = vec3[6](
		normalize(vec3(0.0, 0.65, 0.76)),
		normalize(vec3(0.0, -0.37, 0.93)),
		normalize(vec3(-0.98, 0.0, 0.20)),
		normalize(vec3(0.98, 0.0, 0.20)),
		normalize(vec3(0.0, 0.65, -0.76)),
		normalize(vec3(0.0, -0.37, -0.93))
	);
	float spot_edges[6] = float[6](0.88, 0.84, 0.84, 0.84, 0.88, 0.84);
	float green = 0.0;
	for (int i = 0; i < 6; i++) {
		green = max(green, smoothstep(spot_edges[i], spot_edges[i] + 0.035, dot(p, spots[i])));
	}
	ALBEDO = mix(vec3(0.97, 0.96, 0.86), vec3(0.37, 0.80, 0.12), green);
	ROUGHNESS = 0.72;
}
