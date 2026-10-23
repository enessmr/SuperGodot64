extends Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = 3
var _ambience_accumulator := 0.0


func _ready() -> void:
	# DiscordRPC.app_id = 1544689931560026183
	# DiscordRPC.large_image = "game"
	# DiscordRPC.start_timestamp = int(Time.get_unix_time_from_system())
	# DiscordRPC.refresh()
	if %RomPickerDialog and not %RomPickerDialog.rom_loaded.is_connected(_on_rom_picker_dialog_rom_loaded):
		%RomPickerDialog.rom_loaded.connect(_on_rom_picker_dialog_rom_loaded)
	
	if LibSM64Global.rom.is_empty() and not SaveManager.has_cached_rom():
		%RomPickerDialog.pick_rom()
	else:
		if LibSM64Global.rom.is_empty():
			LibSM64Global.load_rom_file(SaveManager.get_rom_path())
		_init_libsm64() 


func _physics_process(delta: float) -> void:
	if not _libsm64_was_init:
		return
	_ambience_accumulator += delta
	while _ambience_accumulator >= LibSM64.tick_delta_time:
		_ambience_accumulator -= LibSM64.tick_delta_time
		# Continuous sounds must be refreshed every 30 Hz SM64 game tick.
		LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)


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

	lib_sm_64_mario.interact_cap(start_cap)
	lib_sm_64_mario.water_level = -14.0
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario
	LibSM64.stop_all_music()

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LevelGlobals.music = musik
	%LevelGlobals.play_musik()
	%LibSM64AudioStreamPlayer.play()
	LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
