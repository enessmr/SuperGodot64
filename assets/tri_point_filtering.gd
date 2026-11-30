extends Node

const HD_TEXTURE_SIZE := 256

var _materials: Dictionary = {}
var _shaders: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_on_scene_changed)
	_filter_tree(get_tree().current_scene)

func _on_scene_changed() -> void:
	_materials.clear()
	_filter_tree(get_tree().current_scene)

func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D:
		_filter_mesh.call_deferred(node)

func _filter_tree(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		_filter_mesh(node)
	for child in node.get_children():
		_filter_tree(child)

func _filter_mesh(mesh_instance: MeshInstance3D) -> void:
	if not is_instance_valid(mesh_instance) or mesh_instance.mesh == null:
		return
	for surface in mesh_instance.mesh.get_surface_count():
		var material := mesh_instance.get_active_material(surface)
		var filtered := _filter_material(material)
		if filtered != material:
			mesh_instance.set_surface_override_material(surface, filtered)

func _filter_material(material: Material) -> Material:
	if not material is BaseMaterial3D:
		return material
	var source := material as BaseMaterial3D
	var key := source.get_instance_id()
	if _materials.has(key):
		return _materials[key]
	var next_pass := source.next_pass
	if next_pass != null:
		next_pass = _filter_material(next_pass)
	var texture := source.albedo_texture
	var result: Material = source
	if texture != null and not _is_hd_texture(texture):
		result = _create_filtered_material(source, texture)
	elif next_pass != source.next_pass:
		result = source.duplicate() as BaseMaterial3D
	if next_pass != source.next_pass:
		result.next_pass = next_pass
	_materials[key] = result
	return result

func _is_hd_texture(texture: Texture2D) -> bool:
	if texture == LibSM64Global.mario_texture or texture == LibSM64Global.mario_metal_wing_texture:
		return false
	var width := texture.get_width()
	var height := texture.get_height()
	return width > HD_TEXTURE_SIZE or height > HD_TEXTURE_SIZE

func _create_filtered_material(source: BaseMaterial3D, texture: Texture2D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _make_shader(source)
	material.set_shader_parameter("albedo_texture", texture)
	material.set_shader_parameter("albedo_color", source.albedo_color)
	material.render_priority = source.render_priority
	material.resource_name = source.resource_name
	material.set_shader_parameter("uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
	material.set_shader_parameter("uv_offset", Vector2(source.uv1_offset.x, source.uv1_offset.y))
	material.set_shader_parameter("roughness", source.roughness)
	material.set_shader_parameter("metallic", source.metallic)
	material.set_shader_parameter("emission", Vector3(source.emission.r, source.emission.g, source.emission.b))
	material.set_shader_parameter("emission_energy", source.emission_energy_multiplier)
	material.set_shader_parameter("emission_enabled", source.emission_enabled)
	material.set_shader_parameter("vertex_color_enabled", source.vertex_color_use_as_albedo)
	material.set_shader_parameter("alpha_scissor", source.alpha_scissor_threshold)
	material.set_shader_parameter("alpha_hash_scale", source.alpha_hash_scale)
	material.set_shader_parameter("repeat_enabled", source.texture_repeat)
	material.set_shader_parameter("particles_anim_h_frames", source.particles_anim_h_frames)
	material.set_shader_parameter("particles_anim_v_frames", source.particles_anim_v_frames)
	material.set_shader_parameter("particles_anim_loop", source.particles_anim_loop)
	if source.grow:
		material.set_shader_parameter("grow_amount", source.grow_amount)
	if source.get_flag(BaseMaterial3D.FLAG_USE_Z_CLIP_SCALE):
		material.set_shader_parameter("z_clip_scale", source.z_clip_scale)
	return material

func _make_shader(source: BaseMaterial3D) -> Shader:
	var render_modes: Array[String] = []
	if source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		render_modes.append("unshaded")
	if source.cull_mode == BaseMaterial3D.CULL_DISABLED:
		render_modes.append("cull_disabled")
	elif source.cull_mode == BaseMaterial3D.CULL_FRONT:
		render_modes.append("cull_front")
	var alpha_fragment := ""
	match source.transparency:
		BaseMaterial3D.TRANSPARENCY_ALPHA:
			render_modes.append("blend_mix")
			alpha_fragment = "ALPHA = color.a;"
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			render_modes.append("depth_draw_opaque")
			alpha_fragment = "if (color.a < alpha_scissor) { discard; }"
		BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			render_modes.append("depth_draw_opaque")
			alpha_fragment = "ALPHA = color.a;\n\tALPHA_HASH_SCALE = alpha_hash_scale;"
		BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
			render_modes.append("depth_prepass_alpha")
			alpha_fragment = "ALPHA = color.a;"
	var vertex_lines: Array[String] = []
	match source.billboard_mode:
		BaseMaterial3D.BILLBOARD_ENABLED:
			vertex_lines.append("MODELVIEW_MATRIX = VIEW_MATRIX * mat4(MAIN_CAM_INV_VIEW_MATRIX[0], MAIN_CAM_INV_VIEW_MATRIX[1], MAIN_CAM_INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);")
		BaseMaterial3D.BILLBOARD_FIXED_Y:
			vertex_lines.append("MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), MAIN_CAM_INV_VIEW_MATRIX[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(normalize(cross(MAIN_CAM_INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);")
		BaseMaterial3D.BILLBOARD_PARTICLES:
			vertex_lines.append("mat4 particle_world = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);")
			vertex_lines.append("particle_world *= mat4(vec4(cos(INSTANCE_CUSTOM.x), -sin(INSTANCE_CUSTOM.x), 0.0, 0.0), vec4(sin(INSTANCE_CUSTOM.x), cos(INSTANCE_CUSTOM.x), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));")
			vertex_lines.append("MODELVIEW_MATRIX = VIEW_MATRIX * particle_world;")
	if source.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
		if source.get_flag(BaseMaterial3D.FLAG_BILLBOARD_KEEP_SCALE):
			vertex_lines.append("MODELVIEW_MATRIX *= mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));")
		vertex_lines.append("MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);")
	if source.billboard_mode == BaseMaterial3D.BILLBOARD_PARTICLES or source.get_feature(BaseMaterial3D.FEATURE_PARTICLES_ANIMATION):
		vertex_lines.append("float particle_total_frames = float(particles_anim_h_frames * particles_anim_v_frames);")
		vertex_lines.append("float particle_frame = floor(INSTANCE_CUSTOM.z * particle_total_frames);")
		vertex_lines.append("particle_frame = particles_anim_loop ? mod(particle_frame, particle_total_frames) : clamp(particle_frame, 0.0, particle_total_frames - 1.0);")
		vertex_lines.append("UV /= vec2(float(particles_anim_h_frames), float(particles_anim_v_frames));")
		vertex_lines.append("UV += vec2(mod(particle_frame, float(particles_anim_h_frames)) / float(particles_anim_h_frames), floor((particle_frame + 0.5) / float(particles_anim_h_frames)) / float(particles_anim_v_frames));")
	if source.grow:
		vertex_lines.append("VERTEX += NORMAL * grow_amount;")
	var z_clip_uniform := ""
	if source.grow:
		z_clip_uniform = "uniform float grow_amount = 0.0;"
	if source.get_flag(BaseMaterial3D.FLAG_USE_Z_CLIP_SCALE):
		z_clip_uniform += "\nuniform float z_clip_scale = 1.0;"
		vertex_lines.append("Z_CLIP_SCALE = z_clip_scale;")
	var code := """
shader_type spatial;
%s
uniform sampler2D albedo_texture : source_color, filter_linear;
#include "res://assets/tri_point_filter.gdshaderinc"
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform vec3 emission = vec3(0.0);
uniform float emission_energy = 1.0;
uniform bool emission_enabled = false;
uniform bool vertex_color_enabled = false;
uniform float alpha_scissor = 0.5;
uniform float alpha_hash_scale = 1.0;
uniform bool repeat_enabled = true;
uniform int particles_anim_h_frames = 1;
uniform int particles_anim_v_frames = 1;
uniform bool particles_anim_loop = false;
%s

void vertex() {
	%s
}

void fragment() {
	vec4 texel = sample_three_point(albedo_texture, UV * uv_scale + uv_offset, repeat_enabled, repeat_enabled);
	vec4 color = texel * albedo_color;
	if (vertex_color_enabled) {
		color *= COLOR;
	}
	ALBEDO = color.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	if (emission_enabled) {
		EMISSION = emission * emission_energy;
	}
	%s
}
""" % ["render_mode " + ", ".join(render_modes) + ";" if not render_modes.is_empty() else "", z_clip_uniform, "\n\t".join(vertex_lines), alpha_fragment]
	if _shaders.has(code):
		return _shaders[code]
	var shader := Shader.new()
	shader.code = code
	_shaders[code] = shader
	return shader
