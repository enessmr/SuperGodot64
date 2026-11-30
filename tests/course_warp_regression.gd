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

func settle() -> void:
	await get_tree().process_frame
	# Scene resources now load asynchronously; wait for the actual swap rather
	# than assuming a fixed number of frames is sufficient.
	for frame in 1200:
		if not CustomGlobals._scene_swap_pending: break
		await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("a")
	for scenario in 4:
		var path := "res://assets/wing_cap_course.tscn" if scenario == 0 else "res://assets/vcutm.tscn"
		if scenario == 0:
			var source := (load(path) as PackedScene).instantiate()
			get_tree().root.add_child(source)
			get_tree().current_scene = source
		else:
			get_tree().change_scene_to_file(path)
		await settle()
		var source_mario := get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
		source_mario.set_physics_process(false)
		source_mario.set_process(false)
		source_mario.lives = 8
		CustomGlobals.transition.set_physics_process(false)
		if scenario == 3:
			# Isolate the exit path after the intangible entry action.
			source_mario.action = LibSM64.ACT_IDLE
			var star := preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
			star.spawn_with_animation = false
			get_tree().current_scene.add_child(star)
			star._try_collect(source_mario)
			check(star._is_collected, "VCUTM star begins its collection")
			star._finish_collection()
		else:
			CustomGlobals.begin_course_exit(source_mario, scenario < 2)
			check(CustomGlobals.transition.kind == ("bowser" if scenario < 2 else "circle"), "health death and warp-floor falls choose different native masks")
			var duration := 48 if scenario < 2 else 20
			for frame in duration - 1:
				CustomGlobals.transition.step()
			check(CustomGlobals.transition.active, "source scene waits for the complete warp timer")
			CustomGlobals.transition.step()
		await settle()
		var destination := get_tree().current_scene
		var returned := destination.find_child("LibSM64Mario", true, false) as LibSM64Mario
		returned.set_physics_process(false)
		returned.set_process(false)
		check(returned.lives == 8, "exit preserves lives until native landing")
		check(CustomGlobals.transition.opening and CustomGlobals.transition.kind == "star", "course exits reveal the destination through a growing star")
		if scenario == 0:
			check(destination.scene_file_path == "res://assets/castle_interior.tscn" and returned.action == LibSM64.ACT_FALLING_DEATH_EXIT, "ToTWC health death uses castle warp 0x23")
		else:
			check(destination.scene_file_path == "res://assets/peach_castle.tscn", "VCUTM exits to the castle grounds")
			if scenario == 1 or scenario == 3:
				check(returned.action == (LibSM64.ACT_SPECIAL_DEATH_EXIT if scenario == 1 else LibSM64.ACT_SPECIAL_EXIT_AIRBORNE), "VCUTM death and star use their native launch warp types")
				check(returned.global_position.distance_to(destination.get_node("MeshInstance3D").scene_warp_origin() + Vector3(0, 3.15, 0)) < 0.1, "VCUTM death launch follows the authored entrance with decomp height offset")
				for frame in 12:
					returned._tick()
					returned._update_non_lerped_members_from_mario_state()
				check(is_equal_approx(returned._mario_interpolator.mario_state_current.forward_velocity, -24.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)), "VCUTM launch progresses on the actual castle collision")
			else:
				check(returned.action == LibSM64.ACT_WATER_IDLE, "VCUTM warp-floor fall uses swimming warp 0x07")
	var castle := get_tree().current_scene
	CustomGlobals.pending_door_entry = true
	CustomGlobals.pending_door_origin = castle.scene_file_path
	CustomGlobals.pending_reveal = {"shape": "circle", "ticks": 16, "color": Color.BLACK}
	get_tree().change_scene_to_file("res://assets/castle_interior.tscn")
	await settle()
	var mario := get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	mario.set_physics_process(false)
	mario.set_process(false)
	check(mario.external_motion_controller is SM64Door3D, "door scene change starts the destination door animation")
	var start := mario.global_position
	for frame in 5:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(mario.global_position.distance_to(start) < 0.01 and mario.action == LibSM64.ACT_WARP_DOOR_SPAWN, "door arrival keeps Mario grounded instead of dropping into the hub")
	for target in ["res://assets/peach_castle.tscn", "res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Courtyard/Peach's Castle Courtyard/castle_courtyard.tscn"]:
		CustomGlobals.pending_door_entry = true
		CustomGlobals.pending_door_origin = "res://assets/castle_interior.tscn"
		get_tree().change_scene_to_file(target)
		await settle()
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
		mario.set_physics_process(false)
		mario.set_process(false)
		check(mario.external_motion_controller is SM64Door3D, "exterior and courtyard select their destination warp door")
		start = mario.global_position
		for frame in 5:
			mario._tick()
			mario._update_non_lerped_members_from_mario_state()
		check(mario.global_position.distance_to(start) < 0.01 and mario.action == LibSM64.ACT_WARP_DOOR_SPAWN, "exterior and courtyard arrivals remain grounded during the door cutscene")
		if target.contains("castle_courtyard.tscn"):
			check((mario.flags & LibSM64.MARIO_CAP_IN_HAND) == 0, "courtyard arrival does not interrupt a cap pickup with the cap stuck in hand")
			check((mario.flags & LibSM64.MARIO_CAP_ON_HEAD) != 0, "courtyard starting cap stays on Mario's head")
	print("Course warps: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
