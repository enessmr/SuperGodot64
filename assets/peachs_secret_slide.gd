extends Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = LibSM64.SEQ_LEVEL_SLIDE


func _ready() -> void:
	var was_slide := CustomGlobals.course_number == 19 and CustomGlobals.scene == scene_file_path
	CustomGlobals.course_id = 19
	CustomGlobals.course_number = 19
	CustomGlobals.course_name = "THE PRINCESS'S SECRET SLIDE"
	CustomGlobals.scene = scene_file_path
	CustomGlobals.star_amount = 2
	CustomGlobals.star_ids = [1, 2]
	CustomGlobals.star_names = []
	if not was_slide or CustomGlobals.selected_star_id == null or not CustomGlobals.star_ids.has(int(CustomGlobals.selected_star_id)):
		CustomGlobals.selected_star_id = 1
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


func _toggle_mouse_lock() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	_on_tree_exiting()


func _on_tree_exiting() -> void:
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

	%LevelGlobals.music_index = musik
	%LevelGlobals.play_musik()
	%LibSM64AudioStreamPlayer.play()
	# LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
