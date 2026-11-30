int sample_address(int coordinate, int size, bool repeat_texture) {
	if (repeat_texture) {
		return (coordinate % size + size) % size;
	}
	return clamp(coordinate, 0, size - 1);
}

ivec2 sample_address(ivec2 coordinate, ivec2 size, bool repeat_s, bool repeat_t) {
	return ivec2(sample_address(coordinate.x, size.x, repeat_s), sample_address(coordinate.y, size.y, repeat_t));
}

vec4 sample_three_point(sampler2D tex, vec2 uv, bool repeat_s, bool repeat_t) {
	ivec2 texture_dimensions = textureSize(tex, 0);
	vec2 texture_size = vec2(texture_dimensions);
	if (max(texture_size.x, texture_size.y) > 256.0) {
		return texture(tex, uv);
	}
	vec2 texel_position = uv * texture_size - vec2(0.5);
	vec2 fraction = fract(texel_position);
	float diagonal = step(1.0, fraction.x + fraction.y);
	vec2 offset = fraction - vec2(diagonal);
	ivec2 diagonal_offset = ivec2(int(diagonal), int(diagonal));
	ivec2 base = ivec2(floor(texel_position)) + diagonal_offset;
	ivec2 c0_position = sample_address(base, texture_dimensions, repeat_s, repeat_t);
	ivec2 c1_position = sample_address(base + ivec2(1 - 2 * int(diagonal), 0), texture_dimensions, repeat_s, repeat_t);
	ivec2 c2_position = sample_address(base + ivec2(0, 1 - 2 * int(diagonal)), texture_dimensions, repeat_s, repeat_t);
	vec4 c0 = texelFetch(tex, c0_position, 0);
	vec4 c1 = texelFetch(tex, c1_position, 0);
	vec4 c2 = texelFetch(tex, c2_position, 0);
	return c0 + abs(offset.x) * (c1 - c0) + abs(offset.y) * (c2 - c0);
}
