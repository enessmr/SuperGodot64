shader_type canvas_item;
uniform float uv_loop;

void fragment() {
	COLOR = texture(TEXTURE, UV * uv_loop);
}
