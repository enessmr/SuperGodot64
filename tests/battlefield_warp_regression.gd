extends Node
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	CustomGlobals.selected_star_id = 1
	var level: Node3D = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	for frame in 12:
		await get_tree().physics_frame
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	check(mario.id >= 0, "Battlefield boots with the native library")
	level.process_mode = Node.PROCESS_MODE_DISABLED
	var pop: Node3D = level.battlefield_objects
	var handler: LibSM64SurfaceObjectsHandler = level.find_child("LibSM64SurfaceObjectsHandler", true, false)
	for collider in pop.grill.collisions:
		check(handler.get_surface_object_id(collider) >= 0, "Supplemented grill panel has native collision")
	for pair in [["0B", "0C"], ["0D", "0E"]]:
		for id in pair:
			var warp: Node3D = pop.get_node("WARP_NODE_" + id)
			var destination: Node3D = warp.destination
			warp.locked = false
			mario.teleport(warp.global_position)
			mario.action = LibSM64.ACT_IDLE
			warp._tick()
			check(warp.warping and destination.locked, "Warp starts and locks destination")
			for tick in 20:
				warp._tick()
				destination._tick()
			check(mario.global_position.distance_to(destination.global_position) < 0.01, "Warp arrives at exact decomp destination")
			check(mario.action == LibSM64.ACT_TELEPORT_FADE_IN, "Warp enters native fade-in action")
			for tick in 20:
				warp._tick()
				destination._tick()
			mario.action = LibSM64.ACT_IDLE
			destination._tick()
			check(not destination.warping, "Arrival cannot bounce Mario back")
			mario.teleport(destination.global_position + Vector3.RIGHT * 5.0)
			destination._tick()
			check(not destination.locked, "Leaving destination rearms warp")
	print("Battlefield warp regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
