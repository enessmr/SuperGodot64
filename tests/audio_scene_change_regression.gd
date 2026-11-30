extends Node

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func measure_energy(ticks: int = 30) -> float:
	var energy := 0.0
	for i in ticks:
		var frames := LibSM64.audio_tick(0, 2200)
		for sample in frames:
			energy += sample.length_squared()
	return energy

func setup_floor_and_mario() -> LibSM64Mario:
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
	var mario := LibSM64Mario.new()
	mario.spawn_in_air = false
	add_child(mario)
	mario.camera = Node3D.new()
	mario.add_child(mario.camera)
	mario.create()
	return mario

func tick_mario_with_audio(mario: LibSM64Mario, ticks: int) -> void:
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	for i in ticks:
		LibSM64.mario_tick(mario.id, inputs)
		LibSM64.audio_tick(0, 2200)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "rom loads")
	check(LibSM64Global.init(), "scene A init")

	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()

	# Scene A: live mario, native gameplay emits positioned sounds at cameraToObject.
	var mario_a := setup_floor_and_mario()
	check(mario_a.id >= 0, "mario A created")
	tick_mario_with_audio(mario_a, 10)
	var positioned_a := 0.0
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, mario_a.global_position)
	positioned_a = measure_energy()
	var global_a := 0.0
	LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COIN)
	global_a = measure_energy()
	print("scene A: global=%.4f positioned=%.4f" % [global_a, positioned_a])
	check(global_a > 1e-6, "A: global audible")
	check(positioned_a > 1e-6, "A: positioned audible")

	# Scene change: teardown exactly like _on_tree_exiting does.
	mario_a.delete()
	LibSM64Global.terminate()

	# Scene B: fresh init, new mario.
	check(LibSM64Global.init(), "scene B init")
	var mario_b := setup_floor_and_mario()
	check(mario_b.id >= 0, "mario B created")
	tick_mario_with_audio(mario_b, 10)

	# Decisive camera test: put the sound FAR from world origin (typical level
	# coords) and park the camera on it. With camera -> camera-relative dist 0 ->
	# full volume. Without camera -> world coords -> dist >> AUDIO_MAX_DISTANCE ->
	# intensity 0 -> silent. This is the "play_sound broken after scene change"
	# mechanism: global survives because it is always (0,0,0).
	var far_pos := Vector3(2000.0, 50.0, 3000.0)
	cam.global_position = far_pos
	cam.make_current()
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, far_pos)
	var positioned_cam_far := measure_energy()
	cam.current = false
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, far_pos)
	var positioned_nocam_far := measure_energy()
	LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COIN)
	var global_ref := measure_energy()
	print("far sound: with-cam=%.4f no-cam=%.4f global=%.4f" % [positioned_cam_far, positioned_nocam_far, global_ref])
	check(global_ref > 1e-6, "global always audible")
	check(positioned_cam_far > global_ref * 0.5, "camera on sound: full volume")
	check(positioned_nocam_far < global_ref * 0.05, "no camera: far positioned sound is SILENT (world-origin fallback)")
	cam.make_current()

	var positioned_b := 0.0
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, mario_b.global_position)
	positioned_b = measure_energy()
	var global_b := 0.0
	LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COIN)
	global_b = measure_energy()
	print("scene B: global=%.4f positioned=%.4f" % [global_b, positioned_b])
	check(global_b > 1e-6, "B: global audible")
	check(positioned_b > 1e-6, "B: positioned audible after scene change")
	check(positioned_b > positioned_a * 0.25, "B: positioned did not collapse (A=%.4f B=%.4f)" % [positioned_a, positioned_b])

	mario_b.delete()
	LibSM64Global.terminate()
	print("Audio scene-change lifecycle: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
