shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// The slash occupies the first 13 pixels of the 48-pixel source image.
	// Keep it white while tinting the goal digits purple like the HD HUD.
	if (UV.x >= 13.0 / 48.0) {
		COLOR.rgb *= vec3(0.76, 0.35, 1.0);
	}
}
