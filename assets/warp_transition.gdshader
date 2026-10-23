shader_type canvas_item;
render_mode unshaded;
uniform sampler2D mask_texture : filter_linear, repeat_disable;
uniform vec4 fade_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float progress = 0.0;
uniform bool opening = false;
uniform bool color_fade = false;
uniform bool half_mask = true;
uniform float minimum_radius = 0.0;
void fragment() {
	float covered = opening ? 1.0 - progress : progress;
	float alpha = covered;
	if (!color_fade) {
		vec2 screen_size = 1.0 / SCREEN_PIXEL_SIZE;
		vec2 pixel = (SCREEN_UV - vec2(0.5)) * screen_size * (240.0 / screen_size.y);
		float full_radius = max(320.0, 240.0 * screen_size.x / screen_size.y);
		float radius = mix(full_radius, minimum_radius, covered);
		vec2 uv = pixel / max(2.0 * radius, 0.001) + vec2(0.5);
		bool outside = any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)));
		if (half_mask) uv.x = abs(uv.x * 2.0 - 1.0);
		alpha = outside ? 1.0 : texture(mask_texture, clamp(uv, vec2(0.0), vec2(1.0))).a;
		if (covered >= 1.0 && minimum_radius == 0.0) alpha = 1.0;
		if (covered <= 0.0) alpha = 0.0;
	}
	COLOR = vec4(fade_color.rgb, alpha);
}
