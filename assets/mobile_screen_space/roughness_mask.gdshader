shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_opaque;

uniform float material_roughness : hint_range(0.0, 1.0) = 1.0;
uniform bool has_roughness_texture = false;
uniform sampler2D roughness_texture : filter_linear, repeat_enable;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);

void fragment() {
    float roughness = material_roughness;
    if (has_roughness_texture) {
        roughness *= dot(texture(roughness_texture, UV), roughness_channel);
    }
    // Red stores actual material roughness; green stores reverse-Z depth.
    ALBEDO = vec3(clamp(roughness, 0.0, 1.0), FRAGCOORD.z, 0.0);
}
