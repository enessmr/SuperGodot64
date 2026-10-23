extends Node
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	check(SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64"), "ROM cached for course startup")
	CustomGlobals.remember_course_return("res://assets/castle_interior.tscn", Transform3D.IDENTITY)
	var course := preload("res://assets/wing_cap_course.tscn").instantiate()
	var placed_spawn: Vector3 = course.get_node("LibSM64Mario").position
	get_tree().root.add_child(course)
	get_tree().current_scene = course
	var mario: LibSM64Mario = course.mario
	mario.set_physics_process(false)
	mario.set_process(false)
	course.set_process(false)
	check(course.find_children("*", "LibSM64Mario", true, false).size() == 1 and course.find_children("*", "WorldEnvironment", true, false).size() == 1 and course.find_children("CameraRig", "Node3D", true, false).size() == 1, "course reuses the authored base without spawning duplicates")
	check(course.initialized and mario.id >= 0, "TOTWC initializes a native Mario")
	check(mario.camera == mario.get_node("CameraRig"), "ToTWC movement reads camera direction from the rig")
	check(mario.global_position.is_equal_approx(placed_spawn), "course preserves the Mario spawn placed in the editor")
	check(mario.action == LibSM64.ACT_FLYING and (int(mario.flags) & LibSM64.MARIO_WING_CAP) != 0, "course starts flying with Wing Cap")
	check(mario._cap_timer_ticks == 1200, "entrance grants exactly forty seconds of Wing Cap")
	check((LibSM64.get_current_background_music() & 0xFF) == LibSM64.SEQ_EVENT_POWERUP and course.get_node("LibSM64AudioStreamPlayer").playing, "flying entrance starts the Wing Cap theme and audio playback")
	check(course.get_node("DecompCollision").mesh.get_faces().size() == 1050, "course contains all 350 original collision triangles")
	# Original macro positions, in the imported course's axes and meters.
	var red_positions := [Vector3(-1, 8, -40), Vector3(-35, 0, 1), Vector3(1, -8, 30), Vector3(45, 16, -1), Vector3(1, 8, -40), Vector3(-35, 0, -1), Vector3(-1, -8, 30), Vector3(45, 16, 1)]
	var red_count := 0
	var rings := 0
	var cap_switch: CapSwitch3D
	for child in course.get_children():
		if child is Coin3D and child.red_coin:
			check(child.position.is_equal_approx(red_positions[red_count]), "red coin macro position matches the original layout")
			var sprite := child.sprite as AnimatedSprite3D
			var visual_height := sprite.pixel_size * sprite.sprite_frames.get_frame_texture(sprite.animation, 0).get_height()
			check(is_equal_approx(visual_height, 0.7) and is_equal_approx(sprite.position.y, 0.35), "red coin uses native 70-unit size and sits above its macro origin")
			red_count += 1
		if child is CoinLineSpawner3D:
			rings += 1
		if child is CapSwitch3D:
			cap_switch = child
		child.set_physics_process(false)
	check(red_count == 8 and rings == 4, "all original red coins and four flying coin rings exist")
	check(cap_switch.global_position.is_equal_approx(Vector3(0, -20.47, 0.1)), "red switch uses original placement")
	for i in 30:
		mario._tick()
	check(mario.action == LibSM64.ACT_FLYING and mario._mario_interpolator.mario_state_current.position.distance_to(placed_spawn) > 1.0, "native flying entrance moves freely above course")
	var rig = mario.get_node("CameraRig")
	check(rig.native_level == 29 and rig.native_mode == 16, "ToTWC uses its original SM64 level ID and free-roam camera mode")
	check(not rig._current_view.is_empty() and rig._native_id == mario.id, "ToTWC entrance drives the native Lakitu camera")
	var music := course.get_node("LevelGlobals") as LevelGlobals
	music.update_cap_music(60, LibSM64.MARIO_WING_CAP)
	check(music._cap_music_fading, "entrance Wing Cap theme fades near cap expiry")
	music.update_cap_music(0, LibSM64.MARIO_NORMAL_CAP)
	check((LibSM64.get_current_background_music() & 0xFF) == LibSM64.SEQ_LEVEL_SLIDE, "cap expiry restores the ToTWC course theme")
	music.play_musik(LibSM64.MARIO_WING_CAP)
	CustomGlobals.red_coin_count = 8
	course._process(0)
	var stars := course.find_children("*", "Node3D", true, false).filter(func(node): return node is PowerStar3D)
	check(course.red_star_spawned and stars.size() == 1, "eight red coins spawn one collectible star")
	course._process(0)
	check(stars[0].global_position.is_equal_approx(Vector3(8, -17, 0)), "red star appears at its decomp position")
	var plane := course.get_node("WarpFloor") as DeathPlane3D
	check(plane.secret_course and plane.contains_fall(Vector3(0, -82, 0)), "original warp floor triggers a secret-course return")
	mario.lives = 7
	var lives := mario.lives
	plane.exit_delay = 0
	plane._mario = mario
	mario.teleport(Vector3(0, -82, 0))
	plane._die()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "fall returns to castle interior")
	var returned := get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	check(is_instance_valid(returned) and returned.lives == lives, "TOTWC fall preserves Mario's lives")

	check(returned.global_position.distance_to(Vector3(-10.24, 9.5, 7.17)) < 2.0, "fall returns at original castle warp node")
	get_tree().change_scene_to_file("res://assets/wing_cap_course.tscn")
	await get_tree().process_frame
	await get_tree().physics_frame
	course = get_tree().current_scene
	course.mario.lives = 9
	CustomGlobals.red_coin_count = 8
	course._process(0)
	course.mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	course.mario.teleport(Vector3(0, -17.995, 0))
	course.mario.velocity = Vector3.ZERO
	course.mario.forward_velocity = 0
	course.mario.action = LibSM64.ACT_IDLE
	course.mario._tick()
	course.red_star._try_collect(course.mario)
	check(course.red_star._is_collected and course.mario._collecting_star, "star starts the native collection sequence")
	for frame in 900:
		await get_tree().create_timer(1.0 / 60).timeout
		if get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn":
			break
	returned = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn" and returned.lives == 9, "star success exits to castle without losing lives")
	check(returned.action == LibSM64.ACT_FALLING_EXIT_AIRBORNE or returned.action == LibSM64.ACT_EXIT_LAND_SAVE_DIALOG, "successful exit uses native star exit action")
	returned.set_physics_process(false)
	returned.set_process(false)
	var return_start := returned._mario_interpolator.mario_state_current.position
	for frame in 240:
		returned._tick()
		returned._update_non_lerped_members_from_mario_state()
		var return_pose := returned._mario_interpolator.mario_state_current
		check(absf(return_pose.position.x - return_start.x) < 0.001 and absf(return_pose.position.z - return_start.z) < 0.001, "TOTWC star exit has no horizontal drift, including after the launch delay")
		check(return_pose.velocity.y <= 0.0, "TOTWC star return drops without an upward launch")
		if returned.action == LibSM64.ACT_IDLE:
			break
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn", "star exit landing stays in the castle rather than opening Star Select")
	check(returned.action == LibSM64.ACT_IDLE and not CustomGlobals.pending_course_star_landing, "star exit landing releases the native save-dialog wait")
	var native_yaw := returned._mario_interpolator.mario_state_current.face_angle
	var mario_forward := Vector3(-cos(native_yaw), 0, sin(native_yaw))
	var marker_forward: Vector3 = -get_tree().current_scene.get_node("TOTWCSuccess").global_basis.z
	check(mario_forward.dot(marker_forward.normalized()) > 0.999, "landed star exit faces marker -Z using Mario's native -X forward")
	var landed: Vector3 = returned._mario_interpolator.mario_state_current.position
	Input.action_press(returned.mario_inputs_stick_right)
	for frame in 20:
		returned._tick()
		returned._update_non_lerped_members_from_mario_state()
	Input.action_release(returned.mario_inputs_stick_right)
	check(returned._mario_interpolator.mario_state_current.position.distance_to(landed) > 0.05, "Mario can move normally after a successful course return")
	print("TOTWC regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
