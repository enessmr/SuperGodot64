class_name ChainChompGate3D
extends Node3D
signal gate_broken
var broken := false
func _ready() -> void:
	add_to_group("chain_chomp_gates")
func break_gate() -> void:
	if broken:
		return
	broken = true
	var handler := get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	for node in find_children("*", "MeshInstance3D", true, false):
		if node.is_in_group("libsm64_surface_objects"):
			if is_instance_valid(handler):
				handler.unload_surface_object(node)
			node.remove_from_group("libsm64_surface_objects")
	visible = false
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_WALL_EXPLOSION)
	# Thirty dirt shards, as in bhv_chain_chomp_gate_update.
	for i in range(30):
		var shard := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.18
		shard.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.42, 0.32, 0.18)
		shard.material_override = mat
		get_parent().add_child(shard)
		# Shard tweens run every render frame, so avoid another physics delay.
		PhysicsInterpolationSetting.apply_to(shard, false)
		shard.global_position = global_position + Vector3(randf_range(-2,2), randf_range(0,4), 0)
		shard.reset_physics_interpolation()
		var end := shard.global_position + Vector3(randf_range(-3,3), randf_range(-1,2), randf_range(-3,3))
		var tween := shard.create_tween()
		tween.tween_property(shard, "global_position", end, 0.7)
		tween.tween_callback(shard.queue_free)
	gate_broken.emit()
