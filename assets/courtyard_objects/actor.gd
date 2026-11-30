extends "res://assets/bob_objects/actor.gd"

func load_courtyard_actor(actor: String) -> void:
	asset_folder = "res://assets/courtyard_objects/"
	load_actor(actor)
	for instance in meshes:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	var material_index := 0
	for node: Dictionary in data.nodes:
		for display: String in node.meshes:
			for surface: Dictionary in data.meshes[display]:
				var material := materials[material_index]
				material.shader = preload("res://assets/bob_objects/actor_material.gdshader")
				material.set_shader_parameter("unlit", bool(surface.get("unlit", false)))
				material.set_shader_parameter("billboard", false)
				material_index += 1
