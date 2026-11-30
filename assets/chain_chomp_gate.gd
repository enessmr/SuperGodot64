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
	var dust := SM64ParticleSystem.ensure_for_node(self)
	for i in 16:
		var at := global_transform * Vector3(randf_range(-5.0, 5.0), randf_range(0.0, 6.4), 0.0)
		dust.emit_flags(SM64ParticleSystem.Flag.DUST, at)
	gate_broken.emit()
