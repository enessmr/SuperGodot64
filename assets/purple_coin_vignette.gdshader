shader_type canvas_item;
render_mode unshaded;

// Petari's CometScreenFilter texture, adapted as a subtle purple overlay.
uniform sampler2D filter_texture : source_color, filter_linear;

void fragment() {
	float rim = 1.0 - texture(filter_texture, UV).r;
	COLOR = vec4(0.11, 0.035, 0.18, rim * 0.28);
}
