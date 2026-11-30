shader_type spatial;
render_mode cull_disabled;

uniform float fade = 1.0;
varying vec4 atom_color;

void vertex() {
	atom_color = INSTANCE_CUSTOM;
}

void fragment() {
	ALBEDO = atom_color.rgb;
	ROUGHNESS = 0.2;
	SPECULAR = 0.85;
	ALPHA = atom_color.a * fade;
}
