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
	await get_tree().physics_frame
	await get_tree().physics_frame

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	var interior := preload("res://assets/castle_interior.tscn").instantiate()
	get_tree().root.add_child(interior)
	get_tree().current_scene = interior
	var mario := interior.get_node("LibSM64Mario") as LibSM64Mario
	check(mario.action == LibSM64.ACT_IDLE and mario._mario_interpolator.mario_state_current.action == LibSM64.ACT_IDLE, "interior creates idle Mario before any deferred entry callback")
	check((mario.flags & (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD)) == (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD), "interior starts with Mario's normal cap on his head")
	check(mario._mario_interpolator.mario_state_current.anim_id != LibSM64.MARIO_ANIM_FORWARD_SPINNING, "interior never displays the airborne spawn animation")
	await settle()
	mario.set_process(false)
	mario.set_physics_process(false)
	var rig := mario.get_node("CameraRig")
	check(rig.native_level == 6 and rig.native_mode == 4 and not rig.use_scene_start_view, "interior uses SM64 castle close camera mode")
	for frame in 30:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(mario.action == LibSM64.ACT_IDLE, "idle castle startup does not switch Mario into a cutscene action")
	check(not rig._current_view.is_empty() and rig._current_view.position.is_finite(), "castle camera produces a finite native view")
	check(int(rig._current_view.mode) == 4, "native castle camera remains in close mode after startup")
	check(rig._current_view.position.distance_to(mario.global_position) > 2.0, "castle camera stays clear of Mario instead of using the overlapping authored rig offset")
	mario.flags = 0
	CustomGlobals.pending_course_exit = {"scene": "res://assets/castle_interior.tscn", "marker": "", "use_entry_pose": false, "pose": mario.global_transform, "lives": mario.lives, "pause_exit": true}
	CustomGlobals.apply_course_exit(mario)
	check((mario.flags & (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD)) == (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD), "course return puts Mario's normal cap back on his head")
	# The decomp's moat grill blocks the entry until the moat is drained.
	SaveManager.active_save["moat_drained"] = true
	get_tree().change_scene_to_file("res://assets/peach_castle.tscn")
	await settle()
	var exterior := get_tree().current_scene
	mario = exterior.get_node("LibSM64Mario")
	mario.set_process(false)
	mario.set_physics_process(false)
	var warp := exterior.get_node("MeshInstance3D") as VCUTMWarper
	warp.set_physics_process(false)
	mario.water_level = -1000.0
	mario.teleport(warp.global_position + Vector3.UP * 3.0)
	mario.action = LibSM64.ACT_FREEFALL
	print("STARTUP DEBUG before: ",mario.action_name," pose=",mario._mario_interpolator.mario_state_current.position," controller=",mario.external_motion_controller," pending=",CustomGlobals._pending_scene_entry_mario)
	for frame in 60:
		mario._tick()
		if frame < 2: print("STARTUP DEBUG tick",frame, " ",mario._mario_interpolator.mario_state_current.action," pose=",mario._mario_interpolator.mario_state_current.position)
		mario._update_non_lerped_members_from_mario_state()
	var contact := mario._mario_interpolator.mario_state_current
	check(warp.can_enter_scene_warp(contact.position + mario.collision_position_offset, int(contact.action), mario.health), "actual native landing on the moat entrance reaches its warp hitbox (offset=%s, action=%s, health=%d)" % [contact.position + mario.collision_position_offset - warp.scene_warp_origin(), mario.action_name, mario.health])
	for action in [LibSM64.ACT_WALKING, LibSM64.ACT_FREEFALL, LibSM64.ACT_WATER_IDLE, LibSM64.ACT_STANDING_AGAINST_WALL]:
		check(warp.can_enter_scene_warp(warp.scene_warp_origin() + Vector3(5, 0.5, 0), action, LibSM64Mario.FULL_HEALTH), "moat warp accepts native tangible walking, falling and swimming contacts")
	check(not warp.can_enter_scene_warp(warp.scene_warp_origin() + Vector3(7, 0, 0), LibSM64.ACT_IDLE, LibSM64Mario.FULL_HEALTH), "moat warp respects its original 600-unit radius plus Mario's hitbox")
	check(not warp.can_enter_scene_warp(warp.scene_warp_origin() + Vector3(0, 1, 0), LibSM64.ACT_IDLE, LibSM64Mario.FULL_HEALTH), "moat warp uses vertical hitbox overlap instead of a sphere")
	check(not warp.can_enter_scene_warp(warp.scene_warp_origin(), LibSM64.ACT_DISAPPEARED, LibSM64Mario.FULL_HEALTH), "moat warp rejects intangible cutscene actions")
	mario.global_position = Vector3(40, 40, 40)
	CustomGlobals.transition.set_physics_process(false)
	warp._physics_process(0.0)
	check(warp._used and mario.action == LibSM64.ACT_DISAPPEARED, "landing on the actual moat warp starts entry from Mario's native position")
	check(CustomGlobals.transition.kind == "star" and CustomGlobals.transition.duration == 20, "moat entrance starts the original twenty-tick star wipe")
	for frame in 20:
		CustomGlobals.transition.step()
	await settle()
	check(get_tree().current_scene.scene_file_path == "res://assets/vcutm.tscn", "moat warp loads VCUTM in the actual scene")
	mario = get_tree().current_scene.get_node("LibSM64Mario")
	check(mario.id >= 0 and mario.action == LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE, "VCUTM entrance creates Mario with its original airborne warp action")
	print("Castle startup and moat warp: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
