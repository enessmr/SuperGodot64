shader_type canvas_item;
render_mode unshaded;
uniform sampler2D mario_mask : filter_linear, repeat_disable;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	// screen_transition.c: centered 64x64 Mario mask, radius 320 -> 0.
	vec2 screen_size = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 pixel = (SCREEN_UV - vec2(0.5)) * screen_size * (240.0 / screen_size.y);
	float radius = 240.0 * max(screen_size.x / screen_size.y, 1.0) * (1.0 - progress);
	vec2 mask_uv = pixel / max(2.0 * radius, 0.001) + vec2(0.5);
	float alpha = texture(mario_mask, clamp(mask_uv, vec2(0.0), vec2(1.0))).a;
	if (any(lessThan(mask_uv, vec2(0.0))) || any(greaterThan(mask_uv, vec2(1.0))) || progress >= 1.0) {
		alpha = 1.0;
	}
	COLOR = vec4(0.0, 0.0, 0.0, alpha);
}
