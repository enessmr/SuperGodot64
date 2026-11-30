extends Node

var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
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
	var slide := preload("res://assets/peachs_secret_slide.tscn").instantiate()
	get_tree().root.add_child(slide)
	get_tree().current_scene = slide
	await get_tree().physics_frame
	var mario := slide.get_node("LibSM64Mario") as LibSM64Mario
	check(mario.id >= 0, "slide creates Mario")
	if mario.id < 0:
		get_tree().quit(1)
		return
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.lives = 7
	CustomGlobals.begin_course_exit(mario, false, "", "", true, 0)
	check(CustomGlobals.pending_course_exit.get("marker", "") == "TOTWCReturn", "slide exit targets ToTWC return")
	check(CustomGlobals.pending_course_exit.get("native_action", -1) == LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE, "slide exit uses the airborne secret warp")
	for frame in 1200:
		if get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn" and CustomGlobals.pending_course_exit.is_empty():
			break
		await get_tree().process_frame
	var castle := get_tree().current_scene
	check(castle.scene_file_path == "res://assets/castle_interior.tscn", "slide returns to castle interior")
	if castle.scene_file_path == "res://assets/castle_interior.tscn":
		mario = castle.get_node("LibSM64Mario") as LibSM64Mario
		check(mario.global_position.distance_to(castle.get_node("TOTWCReturn").global_position) < 1.0, "slide lands at ToTWC return")
		check(mario.lives == 7, "slide exit preserves lives")
		var warp := castle.find_child("VCUTMWarper", true, false) as VCUTMWarper
		check(warp != null and warp.can_enter_scene_warp(warp.scene_warp_origin() + Vector3(1.2, 0, 0), LibSM64.ACT_IDLE, LibSM64Mario.FULL_HEALTH), "slide window accepts a wider approach")
	print("Slide exit: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
