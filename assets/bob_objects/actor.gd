extends "res://assets/new_game_intro/native_actor.gd"
func load_bob_actor(actor: String) -> void:
	asset_folder = "res://assets/bob_objects/"
	load_actor(actor)
	# The intro loader disables casting for its fixed-light cutscene actors.
	# Gameplay instances participate in the level DirectionalLight3D instead.
	for instance in meshes:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	var material_index := 0
	for node: Dictionary in data.nodes:
		for display: String in node.meshes:
			for surface: Dictionary in data.meshes[display]:
				var material := materials[material_index]
				material.shader = preload("res://assets/bob_objects/actor_material.gdshader")
				material.set_shader_parameter("unlit", bool(surface.get("unlit", false)))
				material.set_shader_parameter("billboard", display in data.get("billboards", []))
				material.set_shader_parameter("billboard_scale", float(data.get("billboard_scale", 1.0)))
				material_index += 1
func pose_animation(index: int, frame: float) -> void:
	_select_animation(index)
	pose(frame)

func _select_animation(index: int) -> void:
	var animation: Dictionary = data.animations[clampi(index, 0, data.animations.size() - 1)]
	data.values = animation.values
	data.indices = animation.indices
	data.frames = animation.frames
	data.loop = bool(animation.get("loop", true))

func pose_animation_between(previous_index: int, previous_frame: float, index: int, frame: float, alpha: float) -> void:
	_select_animation(index)
	# Render96 resets its animation history when the animation ID changes.
	pose_between(previous_frame if previous_index == index else frame, frame, alpha)
