shader_type canvas_item;
render_mode unshaded;

// The BRFNT atlas stores grayscale intensity and separate alpha coverage.
// Its unused cells have alpha 15/255; the glyph interior is often dark but
// still covered, so do not make the interior transparent with its intensity.
uniform bool shadow = false;
uniform vec3 flash_tint = vec3(1.0);

void fragment() {
	float intensity = texture(TEXTURE, UV).r;
	float coverage = COLOR.a;
	COLOR.a = smoothstep(15.0 / 255.0, 0.45, coverage) * (shadow ? 0.72 : 1.0);
	if (shadow) {
		COLOR.rgb = vec3(0.04, 0.02, 0.07);
	} else {
		// HD HUD reference: warm gold digits with pale highlights.
		COLOR.rgb = mix(vec3(0.66, 0.31, 0.03), vec3(1.0, 0.92, 0.54), intensity) * flash_tint;
	}
}
