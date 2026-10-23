extends Node3D

var failures := 0
var completed_ticks := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(40, 1, 40)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	for mode in [LibSM64Mario.PlayMode.NORMAL, LibSM64Mario.PlayMode.FRAME_ADVANCE]:
		var mario := LibSM64Mario.new()
		add_child(mario)
		mario.camera = Node3D.new()
		mario.add_child(mario.camera)
		mario.create()
		mario.set_process(false)
		mario.set_physics_process(false)
		mario.play_mode = mode
		mario.simulation_tick_completed.connect(func():
			completed_ticks += 1
			mario.delete()
			remove_child(mario)
		)
		var before := completed_ticks
		mario._physics_process(LibSM64.tick_delta_time * 3.0)
		check(completed_ticks == before + 1, "removing Mario during a tick stops remaining physics substeps")
		check(not mario.is_inside_tree() and mario.id < 0, "tick callback removes Mario and its native handle")
		mario._tick()
		check(completed_ticks == before + 1, "detached Mario cannot tick or poll native warps")
		await get_tree().process_frame
		mario.free()
	LibSM64Global.terminate()
	print("Mario tick lifecycle: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
