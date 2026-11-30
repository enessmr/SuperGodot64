extends Node3D

const MARIO_SCENE := preload("res://assets/character_select_mario.tscn")
const PIPE_SCENE := preload("res://assets/character_select_pipe.tscn")
const PIPE_EXIT_HIDDEN_TICKS := 12
const COURTYARD_SCENE := "res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Courtyard/Peach's Castle Courtyard/castle_courtyard.tscn"
const CHARACTER_SELECT_SCENE := "res://assets/character_select.tscn"

const PIPE_TINTS := {
	"mario": Color(0.95, 0.08, 0.04, 1.0),
	"luigi": Color(0.08, 0.82, 0.12, 1.0),
	"spawn": Color(0.05, 0.32, 1.0, 1.0),
}

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP
@export var fall_unlock_height := -30.0
@export_enum("Warp Pipe", "Warp", "Fading Warp") var decomp_pipe_behavior := 0
@export_range(0, 255, 1) var decomp_pipe_radius_param := 0
@export var disappear_mario_on_pipe_entry := true
@export var enable_character_pipe_triggers := true

var lib_sm_64_mario: LibSM64Mario

var _libsm64_was_init := false
var _previous_course_number := 1
var _previous_course_name := ""
var _pipe_transition_active := false
var _pipes_ready := false
var _spawn_pipe: CharacterSelectPipe3D
var _luigi_wall_visual: Node3D
var _luigi_wall_collision: Node3D


func _ready() -> void:
	_previous_course_number = CustomGlobals.course_number
	_previous_course_name = CustomGlobals.course_name
	CustomGlobals.course_number = 28
	CustomGlobals.course_name = "CHARACTER SELECT"
	_setup_luigi_barrier()
	_build_character_pipes()
	if %RomPickerDialog and not %RomPickerDialog.rom_loaded.is_connected(_on_rom_picker_dialog_rom_loaded):
		%RomPickerDialog.rom_loaded.connect(_on_rom_picker_dialog_rom_loaded)
	
	if LibSM64Global.rom.is_empty() and not SaveManager.has_cached_rom():
		%RomPickerDialog.pick_rom()
	else:
		if LibSM64Global.rom.is_empty():
			LibSM64Global.load_rom_file(SaveManager.get_rom_path())
		_init_libsm64() 

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_toggle_mouse_lock()

func _physics_process(_delta: float) -> void:
	if not _libsm64_was_init or not is_instance_valid(lib_sm_64_mario) or lib_sm_64_mario.id < 0:
		return


func _build_character_pipes() -> void:
	var model := get_node_or_null("Character Select - Model") as Node3D
	if model == null:
		push_warning("Character Select model is missing; pipe actors were not created")
		return
	var mario_marker := model.find_child("MarioPipe_OriginCentered", true, false) as Node3D
	# Godot's glTF importer normalizes the Blender .001 suffix to _001.
	var luigi_marker := model.find_child("MarioPipe_OriginCentered_001", true, false) as Node3D
	var spawn_marker := model.find_child("MarioSpawn_1_BluePipe", true, false) as Node3D
	if mario_marker == null or luigi_marker == null or spawn_marker == null:
		push_warning("Character Select pipe marker nodes are incomplete")
		return
	_add_character_pipe(mario_marker, PIPE_TINTS.mario, CustomGlobals.Character.MARIO)
	_add_character_pipe(luigi_marker, PIPE_TINTS.luigi, CustomGlobals.Character.LUIGI)
	_spawn_pipe = _add_character_pipe(spawn_marker, PIPE_TINTS.spawn, CustomGlobals.selected_character)
	_pipes_ready = true


func _setup_luigi_barrier() -> void:
	var model := get_node_or_null("Character Select - Model")
	if model == null:
		return
	_luigi_wall_visual = model.find_child("Luigi_Locked_Wall", true, false) as Node3D
	_luigi_wall_collision = model.find_child("Luigi_Locked_Wall_Collision", true, false) as Node3D
	if not LuigiUnlock.unlocked.is_connected(_on_luigi_unlocked):
		LuigiUnlock.unlocked.connect(_on_luigi_unlocked)
	if not SaveManager.save_selected.is_connected(_on_luigi_save_selected):
		SaveManager.save_selected.connect(_on_luigi_save_selected)
	_update_luigi_barrier(LuigiUnlock.unlocked_already(), false)


func _on_luigi_unlocked() -> void:
	_update_luigi_barrier(true, true)


func _on_luigi_save_selected() -> void:
	# The character-select scene can be active before a save is chosen. Recheck
	# the selected slot so its unlock state drives both the visible and native wall.
	_update_luigi_barrier(LuigiUnlock.unlocked_already(), true)


func _update_luigi_barrier(is_unlocked: bool, reload_surfaces: bool) -> void:
	if is_instance_valid(_luigi_wall_visual):
		_luigi_wall_visual.visible = not is_unlocked
	if not is_instance_valid(_luigi_wall_collision):
		return
	if is_unlocked:
		_luigi_wall_collision.remove_from_group(&"libsm64_static_surfaces")
		LibSM64SurfaceHandlerBase.disable_object_collision(_luigi_wall_collision)
	else:
		_luigi_wall_collision.add_to_group(&"libsm64_static_surfaces")
	if reload_surfaces and _libsm64_was_init:
		%LibSM64StaticSurfacesHandler.load_static_surfaces()


func _add_character_pipe(marker: Node3D, tint: Color, character: int) -> CharacterSelectPipe3D:
	# The blue pipe starts as an exit; it becomes an entrance after Mario clears it.
	var can_enter := tint != PIPE_TINTS.spawn
	var pipe := PIPE_SCENE.instantiate() as CharacterSelectPipe3D
	pipe.name = "%sPipe3D" % ("Enterable" if can_enter else "Spawn")
	pipe.decomp_behavior = decomp_pipe_behavior
	pipe.behavior_radius_param = decomp_pipe_radius_param
	pipe.disappear_on_enter = disappear_mario_on_pipe_entry
	add_child(pipe)
	pipe.configure(self, marker, tint, character, can_enter)
	if can_enter:
		pipe.trigger_enabled = false
	return pipe


func enter_character_pipe(pipe: CharacterSelectPipe3D, mario: LibSM64Mario) -> void:
	if _pipe_transition_active or not _libsm64_was_init or mario.id < 0 \
			or mario.action == LibSM64.ACT_EMERGE_FROM_PIPE:
		return
	_pipe_transition_active = true
	_set_character_pipe_triggers(false)
	if pipe == _spawn_pipe:
		CustomGlobals.pending_pipe_arrival_scene = COURTYARD_SCENE
		mario.visual_hidden = true
		mario.action = LibSM64.ACT_DISAPPEARED
		LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_DISAPPEARED, 0)
		CustomGlobals.change_scene_with_transition(COURTYARD_SCENE, "circle", 16, Color.BLACK, "circle", 16, Color.BLACK)
		return
	var transition := CustomGlobals.transition
	mario.visual_hidden = true
	if pipe.disappear_on_enter:
		mario.action = LibSM64.ACT_DISAPPEARED
		LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_DISAPPEARED, 0)
	transition.start("circle", 16, Color.BLACK)
	await transition.completed
	CustomGlobals.select_character(pipe.character)
	_emerge_from_pipe(pipe, mario)
	transition.start("circle", 16, Color.BLACK, true)
	await _reveal_mario_after_pipe_exit(mario)
	# Keep the interaction lock until the native emergence action has ended,
	# including the visible part of the jump and its landing.
	while is_inside_tree() and is_instance_valid(mario) and mario.id >= 0 \
			and mario.action == LibSM64.ACT_EMERGE_FROM_PIPE:
		await mario.simulation_tick_completed
	if is_inside_tree() and is_instance_valid(mario) and mario.id >= 0:
		_set_character_pipe_triggers(true)
	_pipe_transition_active = false


func _set_character_pipe_triggers(enabled: bool) -> void:
	for child in get_children():
		if child is CharacterSelectPipe3D and child.enterable:
			if enabled and enable_character_pipe_triggers:
				child.enable_trigger_after_exit()
			else:
				child.trigger_enabled = false


func _emerge_from_pipe(pipe: CharacterSelectPipe3D, mario: LibSM64Mario) -> void:
	mario.visual_hidden = true
	mario.teleport(pipe.emergence_position())
	mario.face_angle = pipe.emergence_angle()
	mario.velocity = Vector3.ZERO
	mario.action = LibSM64.ACT_EMERGE_FROM_PIPE
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_EMERGE_FROM_PIPE, 0)


func _reveal_mario_after_pipe_exit(mario: LibSM64Mario) -> void:
	# Native act_emerge_from_pipe suppresses drawing for its first 11 ticks.
	# Wait for the launch tick before showing Godot's separate model renderer.
	for tick in PIPE_EXIT_HIDDEN_TICKS:
		if not is_inside_tree() or not is_instance_valid(mario) or mario.id < 0:
			return
		await mario.simulation_tick_completed
	if is_instance_valid(mario):
		mario.visual_hidden = false

func _toggle_mouse_lock() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	_on_tree_exiting()


func _on_tree_exiting() -> void:
	CustomGlobals.course_number = _previous_course_number
	CustomGlobals.course_name = _previous_course_name
	if not _libsm64_was_init:
		return
	_libsm64_was_init = false
	set_physics_process(false)
	LibSM64.stop_all_music()
	# Stop playback too, discarding audio already buffered for this scene.
	var audio := get_node_or_null("LibSM64AudioStreamPlayer") as AudioStreamPlayer
	if audio != null:
		audio.stop()
	if is_instance_valid(lib_sm_64_mario):
		lib_sm_64_mario.delete()
	LibSM64Global.terminate()


func _init_libsm64() -> void:
	_libsm64_was_init = LibSM64Global.init()
	if not _libsm64_was_init:
		push_error("Failed to initialize LibSM64Global")
		return
	if _pipes_ready and _spawn_pipe != null:
		CustomGlobals.transition.cover_immediately(Color.BLACK)
	var from_courtyard := CustomGlobals.pending_pipe_arrival_scene == CHARACTER_SELECT_SCENE
	if from_courtyard and _spawn_pipe != null:
		_spawn_pipe.show_at_surface()
	
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()
	%LibSM64StaticSurfacesHandler.load_static_surfaces()
	# Build the player only after the character select scene and its collision
	# surfaces are present, then keep the reference for all spawn callbacks.
	lib_sm_64_mario = MARIO_SCENE.instantiate() as LibSM64Mario
	if lib_sm_64_mario == null:
		push_error("Character Select Mario scene failed to instantiate")
		return
	lib_sm_64_mario.name = "LibSM64Mario"
	if _spawn_pipe != null:
		lib_sm_64_mario.global_position = _spawn_pipe.global_position
	add_child(lib_sm_64_mario)

	print("LibSM64: ROM size=", LibSM64Global.rom.size())
	print("LibSM64: mario_texture is null?", LibSM64Global.mario_texture == null)

	# create Mario
	# The selected save determines which native model starts in this room.
	lib_sm_64_mario.create()
	lib_sm_64_mario.visual_hidden = true
	SaveManager.apply_to_mario(lib_sm_64_mario)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	lib_sm_64_mario.set_starting_cap(start_cap)
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario
	if _pipes_ready and _spawn_pipe != null:
		# Hold native simulation until the blue pipe finishes rising. Hiding the
		# renderer alone lets Mario fall and land before the exit action begins.
		lib_sm_64_mario.set_physics_process(false)
		$DeathPlane.set_physics_process(false)
		if from_courtyard:
			_emerge_from_pipe(_spawn_pipe, lib_sm_64_mario)
		_spawn_from_blue_pipe.call_deferred(from_courtyard)

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	LibSM64.stop_all_music()
	%LibSM64AudioStreamPlayer.play()


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()


func _spawn_from_blue_pipe(from_courtyard := false) -> void:
	if not _libsm64_was_init or not is_instance_valid(lib_sm_64_mario) or lib_sm_64_mario.id < 0 or _spawn_pipe == null:
		return
	_pipe_transition_active = true
	var transition := CustomGlobals.transition
	# Keep character pipe triggers inert through spawn. Mario must clear the
	# blue pipe before falling into either character pipe can be considered.
	if not from_courtyard:
		_emerge_from_pipe(_spawn_pipe, lib_sm_64_mario)
		await _spawn_pipe.rise_from_below()
		CustomGlobals.select_character(_spawn_pipe.character)
	# ACT_EMERGE_FROM_PIPE has not ticked yet; its first simulated frame now
	# supplies the upward launch from the position inside the pipe.
	lib_sm_64_mario.set_physics_process(true)
	if not from_courtyard:
		transition.start("circle", 16, Color.BLACK, true)
	await _reveal_mario_after_pipe_exit(lib_sm_64_mario)
	# Keep character entrances inactive through the entire emergence jump.
	var landed := await _wait_for_spawn_landing()
	if not landed or not is_inside_tree():
		return
	_set_character_pipe_triggers(true)
	if from_courtyard:
		CustomGlobals.pending_pipe_arrival_scene = ""
	_pipe_transition_active = false
	$DeathPlane.set_physics_process(true)
	_enable_spawn_pipe_collision_when_clear.call_deferred()


func on_scene_warp_failed() -> void:
	CustomGlobals.pending_pipe_arrival_scene = ""
	_pipe_transition_active = false
	if is_instance_valid(lib_sm_64_mario):
		lib_sm_64_mario.visual_hidden = false
		lib_sm_64_mario.action = LibSM64.ACT_IDLE
	_set_character_pipe_triggers(true)


func _enable_spawn_pipe_collision_when_clear() -> void:
	while is_inside_tree() and is_instance_valid(lib_sm_64_mario) and lib_sm_64_mario.id >= 0:
		if _spawn_pipe.is_clear_of_collision(lib_sm_64_mario):
			_spawn_pipe.activate_spawn_collision(%LibSM64SurfaceObjectsHandler)
			return
		await get_tree().physics_frame


func _wait_for_spawn_landing() -> bool:
	while is_inside_tree() and is_instance_valid(lib_sm_64_mario) and lib_sm_64_mario.id >= 0:
		# The spawn pipe rim is above the floor. Only arm entrances once Mario
		# has reached the floor landing height, so landing on the pipe cannot
		# accidentally count as the intro's initial landing.
		var floor_landing_y := _spawn_pipe.global_position.y + 0.25
		if lib_sm_64_mario.action == LibSM64.ACT_JUMP_LAND_STOP \
				and lib_sm_64_mario.global_position.y <= floor_landing_y:
			return true
		await get_tree().physics_frame
	return false
