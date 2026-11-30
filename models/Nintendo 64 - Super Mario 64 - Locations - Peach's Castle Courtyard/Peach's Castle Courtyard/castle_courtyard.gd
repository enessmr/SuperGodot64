extends Node3D

const CHARACTER_SELECT_SCENE := "res://assets/character_select.tscn"
const COURTYARD_SCENE := "res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Courtyard/Peach's Castle Courtyard/castle_courtyard.tscn"
const PIPE_EXIT_HIDDEN_TICKS := 12
const PIPE_TINT := Color(0.05, 0.32, 1.0, 1.0)
const PIPE_SCENE := preload("res://assets/character_select_pipe.tscn")
const LUIGI_FOUNTAIN_POSITION := Vector3(0.0, 0.51, -10.0)

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario
@onready var _courtyard_pipe: CharacterSelectPipe3D = get_node_or_null("BluePipe/CourtyardPipe3D")

var _libsm64_was_init := false
var musik: int = 3
var _ambience_accumulator := 0.0
var _objects_populated := false
var _luigi: Node3D
var _pipe_transition_active := false
var _arriving_from_pipe := false

const SIGN_DATA := [
	[Vector3(3180, 20, 330), 225.0, 158],
	[Vector3(-3180, 20, 330), 135.0, 159],
	[Vector3(300, 0, -3600), 0.0, 102],
	[Vector3(-300, 0, -3600), 0.0, 160],
]
const BOO_TRIPLETS := [
	Vector3(-3217, 100, -101),
	Vector3(3317, 100, -1701),
	Vector3(-71, 1, -1387),
]
const BOO_OFFSETS := [
	Vector3(0, 50, 0),
	Vector3(210, 110, 210),
	Vector3(-210, 70, -210),
]
const FOUNTAIN_WATER_BOUNDS := Rect2(-6.56, -24.05, 13.3, 13.31)
const FOUNTAIN_WATER_HEIGHT := 0.51

static func _sm64_position(native: Vector3) -> Vector3:
	return native * 0.01

func _populate_courtyard() -> void:
	if _objects_populated or lib_sm_64_mario.id < 0:
		return
	_objects_populated = true
	for index in SIGN_DATA.size():
		var info: Array = SIGN_DATA[index]
		var sign := preload("res://assets/bob_objects/prop.gd").new()
		sign.name = "CourtyardSign%d" % index
		sign.kind = sign.Kind.SIGN
		sign.dialog_id = int(info[2])
		sign.mario = lib_sm_64_mario
		sign.position = _sm64_position(info[0])
		sign.rotation.y = deg_to_rad(float(info[1]))
		add_child(sign)
	if int(SaveManager.active_save.get("stars", 0)) < 12:
		return
	for group in BOO_TRIPLETS.size():
		for member in BOO_OFFSETS.size():
			var boo := preload("res://assets/courtyard_objects/boo.gd").new()
			boo.name = "CourtyardBoo%d_%d" % [group, member]
			boo.mario = lib_sm_64_mario
			boo.position = _sm64_position(BOO_TRIPLETS[group] + BOO_OFFSETS[member])
			add_child(boo)
	var cage_boo := preload("res://assets/courtyard_objects/boo.gd").new()
	cage_boo.name = "CageBoo"
	cage_boo.carries_cage = true
	cage_boo.mario = lib_sm_64_mario
	cage_boo.position = _sm64_position(Vector3(-2360, -100, -2712))
	add_child(cage_boo)


func _ready() -> void:
	if _courtyard_pipe == null:
		var marker := get_node_or_null("BluePipe") as Node3D
		if marker == null:
			push_error("Courtyard BluePipe marker is missing")
			return
		_courtyard_pipe = PIPE_SCENE.instantiate() as CharacterSelectPipe3D
		_courtyard_pipe.name = "CourtyardPipe3D"
		_courtyard_pipe.scale = Vector3.ONE * 0.6
		marker.add_child(_courtyard_pipe)
	_arriving_from_pipe = CustomGlobals.pending_pipe_arrival_scene == COURTYARD_SCENE
	_courtyard_pipe.configure(self, _courtyard_pipe, PIPE_TINT, CustomGlobals.selected_character, not _arriving_from_pipe)
	_courtyard_pipe.trigger_enabled = false
	if _arriving_from_pipe:
		_courtyard_pipe.show_at_surface()
	LuigiUnlock.unlocked.connect(_spawn_luigi)
	_spawn_luigi()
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

func _spawn_luigi() -> void:
	if _luigi != null or not LuigiUnlock.unlocked_already():
		return
	_luigi = preload("res://assets/characters/b3313_luigi/luigi_courtyard.gd").new()
	_luigi.name = "Luigi"
	# Put Luigi on the dry near side of the fountain.
	_luigi.position = LUIGI_FOUNTAIN_POSITION
	add_child(_luigi)


func _physics_process(delta: float) -> void:
	if not _libsm64_was_init:
		return
	lib_sm_64_mario.water_level = water_level_at(lib_sm_64_mario.global_position)
	_ambience_accumulator += delta
	while _ambience_accumulator >= LibSM64.tick_delta_time:
		_ambience_accumulator -= LibSM64.tick_delta_time
		# Continuous sounds must be refreshed every 30 Hz SM64 game tick.
		LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)
		LibSM64.play_sound(LibSM64.SOUND_OBJ2_BIRD_CHIRP1, _sm64_position(Vector3(-2700, 0, -1652)), 1.0, get_instance_id() + 1)
		LibSM64.play_sound(LibSM64.SOUND_GENERAL2_BIRD_CHIRP2, _sm64_position(Vector3(2700, 0, -1652)), 1.0, get_instance_id() + 2)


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
	if _arriving_from_pipe and lib_sm_64_mario.id >= 0:
		_pipe_transition_active = true
		lib_sm_64_mario.set_physics_process(false)
		_emerge_from_courtyard_pipe()
		lib_sm_64_mario.set_physics_process(true)
		_finish_pipe_arrival.call_deferred()
	elif lib_sm_64_mario.id >= 0:
		_courtyard_pipe.enable_trigger_after_exit()
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	lib_sm_64_mario.set_starting_cap(start_cap)
	lib_sm_64_mario.water_level = water_level_at(lib_sm_64_mario.global_position)
	_populate_courtyard()
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario
	LibSM64.stop_all_music()

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LevelGlobals.music = musik
	%LevelGlobals.play_musik()
	%LibSM64AudioStreamPlayer.play()
	LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)


func water_level_at(world_position: Vector3) -> float:
	var local_position := to_local(world_position)
	if FOUNTAIN_WATER_BOUNDS.has_point(Vector2(local_position.x, local_position.z)):
		return to_global(Vector3(0, FOUNTAIN_WATER_HEIGHT, 0)).y
	return -1000000.0


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()


func enter_character_pipe(pipe: CharacterSelectPipe3D, mario: LibSM64Mario) -> void:
	if pipe != _courtyard_pipe or _pipe_transition_active or not _libsm64_was_init \
			or mario.id < 0 or mario.action == LibSM64.ACT_EMERGE_FROM_PIPE:
		return
	_pipe_transition_active = true
	_courtyard_pipe.trigger_enabled = false
	CustomGlobals.pending_pipe_arrival_scene = CHARACTER_SELECT_SCENE
	mario.visual_hidden = true
	mario.action = LibSM64.ACT_DISAPPEARED
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_DISAPPEARED, 0)
	CustomGlobals.change_scene_with_transition(CHARACTER_SELECT_SCENE, "circle", 16, Color.BLACK, "circle", 16, Color.BLACK)


func _emerge_from_courtyard_pipe() -> void:
	lib_sm_64_mario.visual_hidden = true
	lib_sm_64_mario.teleport(_courtyard_pipe.emergence_position())
	lib_sm_64_mario.face_angle = _courtyard_pipe.emergence_angle()
	lib_sm_64_mario.velocity = Vector3.ZERO
	lib_sm_64_mario.action = LibSM64.ACT_EMERGE_FROM_PIPE
	LibSM64.set_mario_action_arg(lib_sm_64_mario.id, LibSM64.ACT_EMERGE_FROM_PIPE, 0)


func _finish_pipe_arrival() -> void:
	for tick in PIPE_EXIT_HIDDEN_TICKS:
		if not is_inside_tree() or lib_sm_64_mario.id < 0:
			return
		await lib_sm_64_mario.simulation_tick_completed
	lib_sm_64_mario.visual_hidden = false
	while is_inside_tree() and lib_sm_64_mario.id >= 0 and lib_sm_64_mario.action == LibSM64.ACT_EMERGE_FROM_PIPE:
		await lib_sm_64_mario.simulation_tick_completed
	while is_inside_tree() and lib_sm_64_mario.id >= 0 and not _courtyard_pipe.is_clear_of_collision(lib_sm_64_mario):
		await get_tree().physics_frame
	if not is_inside_tree() or lib_sm_64_mario.id < 0:
		return
	_courtyard_pipe.activate_spawn_collision(%LibSM64SurfaceObjectsHandler)
	CustomGlobals.pending_pipe_arrival_scene = ""
	_pipe_transition_active = false


func on_scene_warp_failed() -> void:
	CustomGlobals.pending_pipe_arrival_scene = ""
	_pipe_transition_active = false
	if is_instance_valid(lib_sm_64_mario):
		lib_sm_64_mario.visual_hidden = false
		lib_sm_64_mario.action = LibSM64.ACT_IDLE
	_courtyard_pipe.enable_trigger_after_exit()
