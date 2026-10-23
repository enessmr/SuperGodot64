extends Node

const TITLE_SCENE := "res://assets/title_screen/title_screen.tscn"
var session_lives := 4
var new_game_intro := false
var never_entered_castle := true
var castle_welcome_pending := true
var title_game_over := false
var title_has_greeted := false

func start_game() -> void:
	set_meta("yoshi_departed",false)
	set_meta("special_triple_jump",false)
	session_lives = 4
	never_entered_castle = not SaveManager.has_save_data(SaveManager.active_slot)
	castle_welcome_pending = not bool(SaveManager.active_save.get(
		"castle_welcome_seen", SaveManager.has_save_data(SaveManager.active_slot)))
	pending_course_exit.clear()
	pending_course_star_landing = false
	course_return_scene = ""
	pending_door_entry = false
	pending_door_origin = ""
	_exit_in_progress = false

var TitleWindow : bool = false
var course_id := 1
var course_name := "BOB-OMB BATTLEFIELD"
var course_number := 1
var scene := "res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn"
var selected_star_id
var star_names
var star_amount
var star_ids
var red_coin_amount
var red_coin_count: int = 0


# Captured before entering a painting or secret-course warp.
var course_return_scene := ""
var course_return_pose := Transform3D.IDENTITY
var pending_course_exit: Dictionary = {}
var pending_course_star_landing := false
var transition: CanvasLayer
var pending_reveal: Dictionary = {}
var pending_door_entry := false
var pending_door_origin := ""
var pending_door_second_panel := false
var _exit_in_progress := false
var _save_prompt_open := false
var _pending_scene_entry_mario: LibSM64Mario

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_pending_scene_entry_mario):
		_pending_scene_entry_mario = null
		return
	if not is_instance_valid(PhysicsSpaceQuery3D.state_for(_pending_scene_entry_mario)):
		return
	var mario: LibSM64Mario = _pending_scene_entry_mario
	_pending_scene_entry_mario = null
	apply_scene_entry(mario)

func _ready() -> void:
	transition = preload("res://assets/warp_transition.gd").new()
	add_child(transition)

func change_scene_with_transition(target: String, shape: String, ticks: int, color: Color, reveal_shape := "star", reveal_ticks := 16, reveal_color := Color.BLACK) -> void:
	pending_reveal = {"shape": reveal_shape, "ticks": reveal_ticks, "color": reveal_color}
	transition.start(shape, ticks, color)
	await transition.completed
	_change_scene.call_deferred(target, shape, ticks, color)

func _change_scene(target: String, shape: String, ticks: int, color: Color) -> void:
	var result := get_tree().change_scene_to_file(target)
	if result != OK:
		pending_reveal.clear()
		transition.start(shape, ticks, color, true)
		_exit_in_progress = false
		push_error("Scene warp failed: " + error_string(result))

func apply_scene_entry(mario: LibSM64Mario) -> void:
	if not is_instance_valid(mario) or not mario.is_inside_tree() or mario.id < 0 or get_tree().current_scene == null:
		return
	var physics_space: PhysicsDirectSpaceState3D = PhysicsSpaceQuery3D.state_for(mario)
	if physics_space == null:
		_pending_scene_entry_mario = mario
		return
	transition.bind_mario(mario)
	_exit_in_progress = false
	var returning := not pending_course_exit.is_empty() or mario.has_meta("course_return")
	apply_course_exit(mario)
	var path := get_tree().current_scene.scene_file_path
	if not returning and not new_game_intro and (pending_door_entry or path == "res://assets/peach_castle.tscn" or path == "res://assets/castle_interior.tscn" or path.ends_with("/castle_courtyard.tscn")):
		var query := PhysicsRayQueryParameters3D.create(mario.global_position + Vector3.UP * 0.5,
			mario.global_position - Vector3.UP * 200.0, LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
		var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(mario, query)
		if not hit.is_empty():
			mario.teleport(hit.position + Vector3.UP * 0.01)
		mario.velocity = Vector3.ZERO
		mario.forward_velocity = 0.0
		mario.action = LibSM64.ACT_IDLE
	if pending_door_entry and not pending_door_origin.is_empty():
		var candidates: Array[SM64Door3D] = []
		for node in get_tree().current_scene.find_children("*", "Node3D", true, false):
			if node is SM64Door3D and not node.destination_scene.is_empty():
				var destination := load(node.destination_scene) as PackedScene
				if destination != null and destination.resource_path == pending_door_origin:
					candidates.append(node)
		if not candidates.is_empty():
			var door := candidates[mini(1 if pending_door_second_panel else 0, candidates.size() - 1)]
			door.arrive_from_warp(mario)
	pending_door_entry = false
	pending_door_origin = ""
	if not pending_reveal.is_empty():
		var reveal := pending_reveal.duplicate()
		pending_reveal.clear()
		transition.start(reveal.shape, reveal.ticks, reveal.color, true)

func poll_native_warp(mario: LibSM64Mario) -> void:
	var request := int(LibSM64.mario_take_warp_request(mario.id))
	if request == 0x12:
		begin_course_exit(mario, true)
	elif request == 0x13:
		# Stage the exit now; the save prompt is shown only after Mario lands.
		begin_course_exit(mario, false, "", "", true, -1, true)

func show_save_prompt(mario: LibSM64Mario, callback: Callable) -> void:
	if _save_prompt_open or not is_instance_valid(mario):
		return
	_save_prompt_open = true
	var prompt := preload("res://assets/save_confirmation.gd").new()
	prompt.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(prompt)
	prompt.chosen.connect(func(option: int) -> void:
		_save_prompt_open = false
		callback.call(option)
	)
	prompt.open(mario)

func begin_course_exit(mario: LibSM64Mario, health_death: bool, destination := "", marker := "", secret := false, ticks := -1, star_exit := false) -> void:
	if _exit_in_progress:
		return
	var target := destination if not destination.is_empty() else course_return_scene
	if target.is_empty():
		target = "res://assets/castle_interior.tscn"
	# WARP_OP_DEATH and a warp floor without its own destination test lives
	# BEFORE the destination's death-exit landing subtracts one (level_update.c).
	var death_exit := health_death or not secret
	if death_exit and mario.lives == 0:
		begin_game_over(health_death, ticks)
		return
	var exit_action := LibSM64.ACT_DEATH_EXIT
	var exit_pose := course_return_pose
	if course_number == 1:
		target = "res://assets/castle_interior.tscn"
		marker = "BOBSuccess"
	elif course_number == 21:
		target = "res://assets/castle_interior.tscn"
		marker = "TOTWCReturn"
		exit_action = LibSM64.ACT_FALLING_DEATH_EXIT if health_death else LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE
	elif course_number == 22 or get_tree().current_scene.scene_file_path == "res://assets/vcutm.tscn":
		target = "res://assets/peach_castle.tscn"
		marker = "VCUTMDeath" if health_death else ("VCUTMSuccess" if star_exit else "VCUTMFall")
		exit_action = LibSM64.ACT_SPECIAL_DEATH_EXIT if health_death else LibSM64.ACT_WATER_IDLE
	elif secret and not health_death:
		exit_action = LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE
	var source_scene := get_tree().current_scene
	if (health_death or not secret) and source_scene != null and source_scene.scene_file_path == "res://assets/peach_castle.tscn":
		target = "res://assets/peach_castle.tscn"
		marker = "DeathLibSM64MarioLoc"
		exit_action = LibSM64.ACT_FALLING_DEATH_EXIT
	if not ResourceLoader.exists(target):
		return
	_exit_in_progress = true
	pending_course_exit = {
		"scene": (load(target) as PackedScene).resource_path,
		"secret": true if star_exit else secret,
		"success": star_exit,
		"falling_exit": star_exit and star_exit_falls_straight(course_number),
		"painting_exit": star_exit and not star_exit_falls_straight(course_number),
		"lives": mario.lives,
		"marker": marker, "use_entry_pose": marker.is_empty(), "pose": exit_pose,
	}
	if not star_exit:
		pending_course_exit["native_action"] = exit_action
	if health_death:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_BOWSER_LAUGH)
	var duration := (48 if health_death else 20) if ticks < 0 else ticks
	if duration == 0:
		pending_reveal = {"shape": "star", "ticks": 16, "color": Color.BLACK}
		get_tree().change_scene_to_file.call_deferred(target)
	else:
		change_scene_with_transition(target, "bowser" if health_death else "circle", duration, Color.BLACK)

func begin_game_over(health_death: bool, ticks := -1) -> void:
	_exit_in_progress = true
	title_game_over = true
	pending_course_exit.clear()
	pending_course_star_landing = false
	# The decomp reloads the last committed save on game over.
	SaveManager.discard_pending_save()
	if health_death:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_BOWSER_LAUGH)
	var duration := (48 if health_death else 20) if ticks < 0 else ticks
	if duration == 0:
		pending_reveal = {"shape": "star", "ticks": 20, "color": Color.BLACK}
		get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)
	else:
		change_scene_with_transition(TITLE_SCENE, "bowser" if health_death else "circle", duration, Color.BLACK, "star", 20)

func star_exit_falls_straight(course: int) -> bool:
	# THI, PSS, TOTWC and VCUTM return through airborne star-collect warps.
	return course in [13, 19, 21, 22]

func remember_course_return(scene_path: String, pose: Transform3D) -> void:
	course_return_scene = scene_path
	course_return_pose = pose

func apply_course_exit(mario: LibSM64Mario) -> void:
	if pending_course_exit.is_empty() or mario.id < 0:
		return
	var scene_root := get_tree().current_scene
	if scene_root == null or scene_root.scene_file_path != pending_course_exit["scene"]:
		return
	var data := pending_course_exit.duplicate()
	pending_course_exit.clear()
	mario.set_meta("course_return", true)
	pending_course_star_landing = bool(data.get("success", false))
	var marker: Node3D = null
	if not String(data["marker"]).is_empty():
		marker = scene_root.find_child(data["marker"], true, false) as Node3D
	var pose: Transform3D = mario.global_transform
	if marker != null:
		pose = marker.global_transform
	elif data["use_entry_pose"]:
		pose = data["pose"]
	# Initialize native floor/action state before starting an exit cutscene.
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	LibSM64.mario_tick(mario.id, inputs)
	# Raise the exit slightly so Mario launches before landing.
	mario.teleport(pose.origin + Vector3.UP * 0.5)
	var facing := pose.basis.orthonormalized()
	if data.get("success", false):
		# Exit markers point along Godot -Z; Mario's native zero-yaw forward is -X.
		facing *= Basis(Vector3.UP, -PI / 2.0)
	mario.set_angle(facing.get_rotation_quaternion())
	mario.lives = data["lives"]
	mario.lives_changed.emit()
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	if data.has("native_action"):
		mario.teleport(pose.origin)
		mario.set_angle((pose.basis.orthonormalized() * Basis(Vector3.UP, -PI / 2.0)).get_rotation_quaternion())
		mario.velocity = Vector3.ZERO
		mario.forward_velocity = 0.0
		mario.health = LibSM64Mario.FULL_HEALTH
		mario.action = data.native_action
		return
	if data.get("painting_exit", false):
		mario.teleport(pose.origin)
		mario.health = LibSM64Mario.FULL_HEALTH
		mario.action = LibSM64.ACT_EXIT_AIRBORNE
		mario.forward_velocity = 0.0
		mario.velocity = Vector3.ZERO
		return
	if data.get("pause_exit", false):
		mario.teleport(pose.origin)
		mario.velocity = Vector3.ZERO
		mario.forward_velocity = 0
		mario.action = LibSM64.ACT_IDLE
		return
	if data.get("success", false) and data.get("falling_exit", false):
		mario.teleport(pose.origin)
		mario.health = LibSM64Mario.FULL_HEALTH
		mario.action = LibSM64.ACT_FALLING_EXIT_AIRBORNE
		mario.forward_velocity = 0.0
		mario.velocity = Vector3.ZERO
		return
	mario.velocity = Vector3(0, 30.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time), 0)
	if data["secret"]:
		# Same backward recovery motion as the secret-course death exit,
		# without its native death action's life decrement.
		mario.health = LibSM64Mario.FULL_HEALTH
		mario.action = LibSM64.ACT_EXIT_AIRBORNE if data.get("success", false) else LibSM64.ACT_HARD_BACKWARD_AIR_KB
		mario.forward_velocity = (0.0 if data.get("success", false) else -24.0) / (LibSM64.scale_factor * LibSM64.tick_delta_time)
	else:
		mario.health = 0x100
		mario.action = LibSM64.ACT_DEATH_EXIT


func finish_course_star_exit(mario: LibSM64Mario) -> void:
	if not pending_course_star_landing or not is_instance_valid(mario) or mario.id < 0:
		return
	pending_course_star_landing = false
	# libsm64 leaves this action waiting for the original save-dialog system.
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0
	mario.action = LibSM64.ACT_IDLE
	if mario._mario_interpolator.mario_state_current != null:
		mario._mario_interpolator.mario_state_current.action = LibSM64.ACT_IDLE
	show_save_prompt(mario, func(option: int) -> void:
		if option < 2 and not SaveManager.commit_pending_save():
			return
		if option == 1:
			get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)
	)
