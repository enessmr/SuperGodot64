@tool
extends RefCounted

const LOGO_SHADER = preload("res://assets/mario_cap_logo.gdshader")

static func apply_to(model: Node) -> int:
	var changed := 0
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface)
			if not material is StandardMaterial3D:
				continue
			var texture := (material as StandardMaterial3D).albedo_texture
			if texture == null or not texture.resource_path.get_file().contains("mario_cap_logo"):
				continue
			var mixed := ShaderMaterial.new()
			mixed.resource_name = "Mario cap logo (red Add mix)"
			mixed.shader = LOGO_SHADER
			mixed.set_shader_parameter("logo_texture", texture)
			mixed.set_shader_parameter("cap_color", Color("#E20A0A"))
			mesh.set_surface_override_material(surface, mixed)
			changed += 1
	return changed
