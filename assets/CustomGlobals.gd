extends Node

const SCENE_LOADER = preload("res://assets/scene_loader.gd")
signal scene_swap_completed(path: String, error: int)
var scene_loader: Node
var _scene_swap_pending := false

const TITLE_SCENE := "res://assets/title_screen/title_screen.tscn"
enum Character { MARIO, LUIGI }
signal character_changed
var selected_character := Character.MARIO

## Called by Character Select. The choice also applies to players in later scenes.
func select_character(character: Character, persist := true) -> void:
	if character == selected_character:
		return
	if persist and not SaveManager.set_selected_character(character):
		push_error("Could not save the selected character")
	selected_character = character
	character_changed.emit()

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
var purple_coin_count: int = 0


# Captured before entering a painting or secret-course warp.
var course_return_scene := ""
var course_return_pose := Transform3D.IDENTITY
var pending_course_exit: Dictionary = {}
var pending_course_star_landing := false
var transition: CanvasLayer
var pending_reveal: Dictionary = {}
var pending_pipe_arrival_scene := ""
var pending_door_entry := false
var pending_door_origin := ""
var pending_door_second_panel := false
var _exit_in_progress := false
var _save_prompt_open := false
var last_star_result: Dictionary = {}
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
	scene_loader = SCENE_LOADER.new()
	scene_loader.name = "SceneLoader"
	add_child(scene_loader)
	transition = preload("res://assets/warp_transition.gd").new()
	add_child(transition)

func change_scene_with_transition(target: String, shape: String, ticks: int, color: Color, reveal_shape := "star", reveal_ticks := 16, reveal_color := Color.BLACK) -> void:
	var request_error := prepare_scene(target)
	if request_error != OK:
		push_error("Scene warp request failed: " + target + ": " + error_string(request_error))
		_notify_scene_warp_failed(get_tree().current_scene)
		scene_swap_completed.emit(canonical_scene_path(target), request_error)
		return
	pending_reveal = {"shape": reveal_shape, "ticks": reveal_ticks, "color": reveal_color}
	transition.start(shape, ticks, color)
	await transition.completed
	_change_scene.call_deferred(target, shape, ticks, color)

func prepare_scene(target: String) -> Error:
	return scene_loader.request(target)

static func canonical_scene_path(path: String) -> String:
	return SCENE_LOADER.canonical_path(path)

func change_scene_async(target: String) -> void:
	_change_scene.call_deferred(target, "circle", 16, Color.BLACK)

func _change_scene(target: String, shape: String, ticks: int, color: Color) -> void:
	if _scene_swap_pending: return
	_scene_swap_pending = true
	var source := get_tree().current_scene
	var source_id := source.get_instance_id() if is_instance_valid(source) else 0
	var source_mode := source.process_mode if is_instance_valid(source) else Node.PROCESS_MODE_INHERIT
	if is_instance_valid(source): source.process_mode = Node.PROCESS_MODE_DISABLED
	var packed: PackedScene = await scene_loader.fetch(target)
	# An unrelated direct scene change must not be overwritten by a late load.
	var current := get_tree().current_scene
	if (current.get_instance_id() if is_instance_valid(current) else 0) != source_id:
		_scene_swap_pending = false
		return
	var result := ERR_CANT_OPEN if packed == null else get_tree().change_scene_to_packed(packed)
	if result == OK:
		await get_tree().scene_changed
		_open_pending_reveal()
	else:
		if is_instance_valid(source): source.process_mode = source_mode
		pending_reveal.clear()
		transition.start(shape, ticks, color, true)
		_exit_in_progress = false
		pending_door_entry = false
		pending_door_origin = ""
		_notify_scene_warp_failed(source)
		push_error("Scene warp failed: " + target + ": " + error_string(result))
	_scene_swap_pending = false
	scene_swap_completed.emit(canonical_scene_path(target), result)

func _notify_scene_warp_failed(source: Node) -> void:
	if is_instance_valid(source) and source.has_method("on_scene_warp_failed"):
		source.call("on_scene_warp_failed")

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
	if not returning and not new_game_intro and pending_pipe_arrival_scene != path and (pending_door_entry or path == "res://assets/peach_castle.tscn" or path == "res://assets/castle_interior.tscn" or path.ends_with("/castle_courtyard.tscn")):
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
			if node is SM64Door3D and node.is_visible_in_tree() and not node.destination_scene.is_empty():
				if canonical_scene_path(node.destination_scene) == canonical_scene_path(pending_door_origin):
					candidates.append(node)
		if not candidates.is_empty():
			var door := candidates[mini(1 if pending_door_second_panel else 0, candidates.size() - 1)]
			door.arrive_from_warp(mario)
	pending_door_entry = false
	pending_door_origin = ""
	_open_pending_reveal()

func _open_pending_reveal() -> void:
	if pending_reveal.is_empty():
		return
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
		if callback.is_valid():
			callback.call(option)
	)
	prompt.tree_exiting.connect(func() -> void: _save_prompt_open = false)
	prompt.open(mario, last_star_result)

func show_star_save_prompt(mario: LibSM64Mario, callback: Callable, star_id := 1) -> void:
	if _save_prompt_open or not is_instance_valid(mario):
		return
	var dialog := preload("res://assets/sm64_dialog.gd").new()
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(dialog)
	if not dialog.show_dialog(mario, 13 if star_id == 7 else 14, {"response": true, "preserve_action": true, "star_save": true}):
		dialog.queue_free()
		return
	_save_prompt_open = true
	dialog.response_chosen.connect(func(response: int) -> void:
		if callback.is_valid():
			callback.call(0 if response == 1 else 2)
	)
	dialog.tree_exiting.connect(func() -> void: _save_prompt_open = false)

func remember_star_result(mario: LibSM64Mario, star_id: int, score: int) -> void:
	var title := "ONE OF THE CASTLE'S SECRET STARS!"
	if course_number == 1 and star_id == 8:
		title = "PURPLE COINS IN BOB-OMB BATTLEFIELD"
	elif course_number == 21 and star_id == 2:
		title = "PURPLE COINS IN THE WING CAP COURSE"
	elif course_number >= 1 and course_number <= 15:
		title = "" if star_id == 7 else String(preload("res://assets/star_select/native_data.json").data.courses[course_number - 1].acts[clampi(star_id - 1, 0, 5)])
	last_star_result = {"course": course_number, "star": star_id, "coins": mario.coin_count, "name": title,
		"high_score": score > SaveManager.get_course_coin_score(SaveManager.active_slot, course_number),
		"new_star": not SaveManager.is_star_collected(SaveManager.active_slot, course_number, star_id)}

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
	elif course_number == 19:
		target = "res://assets/castle_interior.tscn"
		marker = "TOTWCReturn"
		exit_action = LibSM64.ACT_FALLING_DEATH_EXIT if health_death else LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE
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
		"scene": canonical_scene_path(target),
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
		change_scene_async(target)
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
		change_scene_async(TITLE_SCENE)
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
	# The castle starts with Mario's normal cap, including after a course exit.
	if scene_root.scene_file_path == "res://assets/castle_interior.tscn" and not SaveManager.no_hat():
		mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	else:
		mario.flags = 0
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
	# Wait for the native landing animation before starting the score tally.
	if LibSM64.mario_save_dialog_state(mario.id) != 1:
		return
	pending_course_star_landing = false
	show_save_prompt(mario, func(option: int) -> void:
		if (option == 0 or option == 1 or option == 3) and not SaveManager.commit_pending_save():
			return
		LibSM64.mario_save_dialog_state(mario.id, 1)
		if option == 1:
			change_scene_with_transition(TITLE_SCENE, "color", 16, Color.BLACK)
		elif option == 3:
			get_tree().quit.call_deferred()
	)
