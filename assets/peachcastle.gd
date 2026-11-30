extends Node3D

# Render96ex src/game/mario.c:1922 init_mario_from_save_file sets flags = 0:
# castle courtyard starts capless (Bowser stole it). 0 = no cap; native
# sm64_mario_set_starting_cap ignores capFlag == 0 (libsm64.c interact_cap).
@export var start_cap := 0

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = 3
var _ambience_accumulator := 0.0
var castle_water: Node3D
var castle_population: Node3D


func _ready() -> void:
	# Display-list meshes include decorative and duplicate faces. Use the
	# original collision mesh, with its native surface properties, instead.
	for node in $castleSCALEVERTEX.find_children("*", "MeshInstance3D", true, false):
		node.remove_from_group("libsm64_static_surfaces")
	var extra_mesh := get_node_or_null("Mesh12")
	if extra_mesh != null:
		extra_mesh.remove_from_group("libsm64_static_surfaces")
	var collision := preload("res://assets/castle_collision.gd").new()
	collision.name = "CastleCollision"
	$castleSCALEVERTEX.add_child(collision)
	# Replace the imported snapshots with native moving-texture geometry.
	for name in ["Mesh30","Mesh31","Mesh32"]:
		var old := $castleSCALEVERTEX.find_child(name,true,false) as Node3D
		if old: old.hide()
	castle_water = preload("res://assets/castle_environment/water.gd").new()
	castle_water.name = "CastleWater"
	castle_water.mario = lib_sm_64_mario
	$castleSCALEVERTEX.add_child(castle_water)
	castle_population = preload("res://assets/castle_environment/population.gd").new()
	castle_population.name = "CastlePopulation"
	$castleSCALEVERTEX.add_child(castle_population)
	castle_population.populate(self,lib_sm_64_mario,castle_water)
	var moat_warp := get_node_or_null("MeshInstance3D") as VCUTMWarper
	if moat_warp != null:
		# bhvWarp is a cylindrical trigger, not a platform on top of the grate.
		moat_warp.remove_from_group("libsm64_surface_objects")
		moat_warp.hide()
		moat_warp.global_position = $castleSCALEVERTEX.to_global(Vector3(-33.79,-8.15,-20.25))
		moat_warp.scene_warp_origin_offset.y = -moat_warp.mesh.get_aabb().end.y
		$VCUTMDeath.global_position = moat_warp.scene_warp_origin() + Vector3(0, 3.15, 0)
		$VCUTMSuccess.global_position = $VCUTMDeath.global_position
		$VCUTMFall.global_position = moat_warp.scene_warp_origin() + Vector3(-4.2, -3.84, -37.91)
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
		var rig := lib_sm_64_mario.get_node_or_null("CameraRig")
		if rig == null or int(rig.get("native_mode")) != 3:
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
	if CustomGlobals.new_game_intro:
		var intro := preload("res://assets/new_game_intro/new_game_intro.tscn").instantiate() as NewGameIntro
		add_child(intro)
		intro.play(lib_sm_64_mario)
	if CustomGlobals.never_entered_castle:
		var bridge := preload("res://assets/new_game_intro/bridge_lakitu.gd").new()
		bridge.name = "BridgeLakitu"
		add_child(bridge)
		bridge.configure(lib_sm_64_mario, $castleSCALEVERTEX.global_transform)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	lib_sm_64_mario.set_starting_cap(start_cap)
	lib_sm_64_mario.water_level = castle_water.water_level_at(lib_sm_64_mario.global_position)
	lib_sm_64_mario.particle_system.water_provider = castle_water
	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	if not CustomGlobals.new_game_intro:
		LibSM64.stop_all_music()
		%LevelGlobals.music = musik
		%LevelGlobals.play_musik()
	%LibSM64AudioStreamPlayer.play()
	LibSM64.play_sound_global(LibSM64.SOUND_AIR_CASTLE_OUTDOORS_AMBIENT)


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
