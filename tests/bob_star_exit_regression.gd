extends Node

var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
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
	CustomGlobals.remember_course_return("res://assets/castle_interior.tscn", Transform3D(Basis.IDENTITY, Vector3(-10, 0, 0)))
	var course := preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(course)
	get_tree().current_scene = course
	for frame in 10:
		await get_tree().physics_frame
	var mario := course.get_node("LibSM64Mario") as LibSM64Mario
	check(mario.id >= 0, "BOB initializes Mario")
	mario.set_physics_process(false)
	mario.set_process(false)
	var star := course.get_node("ChainChompStar") as PowerStar3D
	check(star._spawned and star.area_3d.monitoring, "authored caged star is already active without a scripted spawn")
	mario.teleport(star.global_position)
	mario.action = LibSM64.ACT_IDLE
	mario.lives = 8
	star._physics_process(0)
	check(star._is_collected and not star.no_exit, "BOB mission star starts exit collection")
	for frame in 111:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(star._dance_frame == 111 and star._star_grab_active, "BOB exit waits for the full native dance and wipe")
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "BOB star ejects to castle after 112 native ticks")
	var returned := get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	check(returned.lives == 8, "star exit preserves lives")
	returned.set_physics_process(false)
	returned.set_process(false)
	check(returned.global_position.distance_to(Vector3(-54.22, 7.17, -4.61)) < 0.1, "BOB returns through warp node 0x32 instead of the recorded entry pose")
	check(returned.action == LibSM64.ACT_EXIT_AIRBORNE, "BOB uses the native painting ejection")
	for frame in 120:
		returned._tick()
		returned._update_non_lerped_members_from_mario_state()
		if returned.action == LibSM64.ACT_IDLE:
			break
	var landed := returned._mario_interpolator.mario_state_current.position
	check(landed.x > -52.0 and absf(landed.z + 4.61) < 0.01, "BOB ejection moves away from the painting along its original axis")
	check(returned.action == LibSM64.ACT_IDLE and not CustomGlobals.pending_course_star_landing, "BOB ejection lands and releases Mario")
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "BOB ejection stays in the castle")
	print("BOB star exit: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
