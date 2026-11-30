extends Node

var failures := 0

func check(ok: bool, message: String) -> void:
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
	SaveManager.select_file("a")
	CustomGlobals.castle_welcome_pending = false
	var course := preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(course)
	get_tree().current_scene = course
	await get_tree().physics_frame
	var mario := course.get_node("LibSM64Mario") as LibSM64Mario
	check(mario.id >= 0, "course Mario initializes")
	CustomGlobals.remember_course_return("res://assets/castle_interior.tscn", Transform3D(Basis.IDENTITY, Vector3(-54.22, 7.17, -4.61)))
	mario.action = LibSM64.ACT_IDLE
	var menu := course.get_node("Interface/CanvasLayer")
	menu.menu_context = 1
	check(menu.open_menu(), "course pause opens")
	menu._exit_course()
	for frame in 16:
		CustomGlobals.transition.step()
	for frame in 300:
		if get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn":
			break
		await get_tree().process_frame
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "pause exit returns to castle")
	if get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn":
		var returned := get_tree().current_scene.get_node("LibSM64Mario") as LibSM64Mario
		var marker := get_tree().current_scene.get_node("TOTWCReturn") as Marker3D
		check(returned.global_position.distance_to(marker.global_position) < 0.6, "Mario starts beneath the sun")
		check(returned.action == LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE, "Mario starts the Wing Cap fall")
		for frame in 180:
			await get_tree().physics_frame
		check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "fall does not reenter the painting")
		check(returned.action == LibSM64.ACT_IDLE, "Mario lands and can move")
	print("Course pause exit: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
