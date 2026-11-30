shader_type sky;

uniform sampler2D panorama : source_color;
uniform vec3 mission_tint = vec3(0.40, 0.54, 0.69);

void sky() {
	COLOR = texture(panorama, SKY_COORDS).rgb * mission_tint;
}
