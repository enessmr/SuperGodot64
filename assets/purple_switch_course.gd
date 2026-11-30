extends Node3D

const SWITCH_MESSAGE := "Congratulations! You have just pressed the Purple Switch. This will enable Purple Coin stars.\n\nOh! And also here is a message from enessmr:\n\n\"Thank you for playing Super Godot 64! We wanted you to have 18 more stars, and more fun even after 120 stars! We also gave you a special move, just exit out of this level. Enjoy!!!\"\n\n- enessmr"

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP
@export var fall_unlock_height := -30.0

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var _ambience_accumulator := 0.0
var castle_water: Node3D
var castle_population: Node3D
var _purple_switch_pressed := false
var _purple_prompt_pending := false
var _purple_prompt_closed := false
var _purple_exit_started := false
var _purple_switch_node: Node3D
var _previous_course_number := 1
var _previous_course_name := ""


func _ready() -> void:
	_previous_course_number = CustomGlobals.course_number
	_previous_course_name = CustomGlobals.course_name
	CustomGlobals.course_number = 23
	CustomGlobals.course_name = "PURPLE SWITCH STAGE"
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

## Called when Mario stands on the purple switch's top surface.
func press_purple_switch(switch_node: Node3D = null) -> void:
	if _purple_switch_pressed or SaveManager.purple_switch_enabled():
		return
	_purple_switch_pressed = true
	_purple_switch_node = switch_node
	LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_ACTIVATE_CAP_SWITCH)

func purple_switch_ready_for_dialog() -> void:
	if _purple_switch_pressed and not _purple_prompt_closed:
		_purple_prompt_pending = true

func _physics_process(_delta: float) -> void:
	if not _libsm64_was_init or lib_sm_64_mario.id < 0 or _purple_exit_started:
		return
	if _purple_prompt_pending:
		var dialog := preload("res://assets/sm64_dialog.gd").new()
		add_child(dialog)
		if dialog.show_message(lib_sm_64_mario, SWITCH_MESSAGE, {"preserve_action": true}):
			_purple_prompt_pending = false
			dialog.closed.connect(func() -> void: _purple_prompt_closed = true)
		else:
			dialog.queue_free()
	if _purple_switch_pressed and _purple_prompt_closed and lib_sm_64_mario.global_position.y < fall_unlock_height:
		_purple_exit_started = true
		_finish_purple_switch()

func _finish_purple_switch() -> void:
	if not SaveManager.enable_purple_switch():
		_purple_exit_started = false
		return
	var shot := preload("res://assets/purple_switch_exit_camera.gd").new()
	add_child(shot)
	var focus := _purple_switch_node if is_instance_valid(_purple_switch_node) else $PurpleSwitch
	if shot.begin(focus, lib_sm_64_mario):
		await shot.finished
		if not is_inside_tree():
			return
	shot.queue_free()
	CustomGlobals.begin_course_exit(lib_sm_64_mario, false, "", "", true, 0)
	# The saved return pose comes from the eventual painting warper.
	if not CustomGlobals.pending_course_exit.is_empty():
		CustomGlobals.pending_course_exit["native_action"] = LibSM64.ACT_SPECIAL_TRIPLE_JUMP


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
	lib_sm_64_mario.delete()
	LibSM64Global.terminate()


func _init_libsm64() -> void:
	_libsm64_was_init = LibSM64Global.init()
	if not _libsm64_was_init:
		push_error("Failed to initialize LibSM64Global")
		return
	
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()
	%LibSM64StaticSurfacesHandler.load_static_surfaces()

	print("LibSM64: ROM size=", LibSM64Global.rom.size())
	print("LibSM64: mario_texture is null?", LibSM64Global.mario_texture == null)

	# create Mario
	lib_sm_64_mario.create()
	SaveManager.apply_to_mario(lib_sm_64_mario)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	lib_sm_64_mario.set_starting_cap(start_cap)
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	LibSM64.stop_all_music()
	%LibSM64AudioStreamPlayer.play()


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
