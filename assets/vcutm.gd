extends Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var _previous_course := 1
@export var musik: int = 3


func _ready() -> void:
	_previous_course = CustomGlobals.course_number
	CustomGlobals.course_number = 22
	var cap_switch := CapSwitch3D.new()
	cap_switch.kind = 2
	cap_switch.position = Vector3(45.06, 0.26, -62.46)
	add_child(cap_switch)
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_toggle_mouse_lock()


func _toggle_mouse_lock() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_tree_exiting():
	CustomGlobals.course_number = _previous_course
	if _libsm64_was_init:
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
	lib_sm_64_mario.action = LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE
	lib_sm_64_mario.velocity = Vector3.ZERO
	lib_sm_64_mario.forward_velocity = 0.0
	SaveManager.apply_to_mario(lib_sm_64_mario)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	# Starting with a cap is not a pickup: avoid its voice and equip animation.
	lib_sm_64_mario.flags = start_cap | LibSM64.MARIO_CAP_ON_HEAD
	if (start_cap & LibSM64.MARIO_SPECIAL_CAPS) != 0:
		lib_sm_64_mario.extend_cap(60.0 if (start_cap & LibSM64.MARIO_WING_CAP) != 0 else 20.0)
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LevelGlobals.music = musik
	%LevelGlobals.play_musik(start_cap)
	%LibSM64AudioStreamPlayer.play()


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
