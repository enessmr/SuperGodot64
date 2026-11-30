extends Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = 5
var _water_surfaces: Array[MeshInstance3D] = []
var _cave_water: MeshInstance3D
var _in_cave := false
var _outdoor_reflection_source := 2

const NO_WATER_LEVEL := -1000.0
const VIOLIN_CHANNELS := [0, 1]
const DRUM_CHANNELS := [6, 9, 10, 11]
const WATER_LAYER_FADE := 100.0 / 30.0
const JRB_HIDDEN_BLUE_COINS := [
	Vector3(59.0, -29.66, -73.47), Vector3(53.0, -29.66, -73.47),
	Vector3(47.0, -29.66, -73.47), Vector3(41.0, -29.66, -73.47),
	Vector3(35.0, -29.66, -73.47), Vector3(29.0, -29.66, -73.47),
]
const JRB_RED_COINS := [
	Vector3(49.0, 18.0, 47.0), Vector3(-25.35, 21.1, 61.13),
	Vector3(-18.45, -10.03, 35.18), Vector3(-5.46, 5.3, 59.3),
	Vector3(6.48, -4.9, 42.56), Vector3(36.42, -51.03, 31.75),
	Vector3(44.0, 22.0, 13.0), Vector3(54.0, 22.0, 13.0),
]
const JRB_COIN_FORMATIONS := [
	{"position": Vector3(50.60, -44.20, 7.20), "formation": CoinLineSpawner3D.Formation.RING_VERTICAL, "flying": true, "yaw": 0.0},
	{"position": Vector3(-17.80, -6.50, 42.0), "formation": CoinLineSpawner3D.Formation.RING_HORIZONTAL, "flying": true, "yaw": 0.0},
	{"position": Vector3(-24.40, -29.80, -41.20), "formation": CoinLineSpawner3D.Formation.RING_HORIZONTAL, "flying": false, "yaw": 0.0},
	{"position": Vector3(2.55, 11.60, 76.33), "formation": CoinLineSpawner3D.Formation.LINE_VERTICAL, "flying": true, "yaw": 0.0},
	{"position": Vector3(0.51, 9.60, 27.44), "formation": CoinLineSpawner3D.Formation.RING_HORIZONTAL, "flying": true, "yaw": 0.0},
	{"position": Vector3(42.20, 15.36, 57.0), "formation": CoinLineSpawner3D.Formation.LINE_HORIZONTAL, "flying": false, "yaw": 45.0},
	{"position": Vector3(32.80, 15.36, 59.40), "formation": CoinLineSpawner3D.Formation.LINE_HORIZONTAL, "flying": false, "yaw": 45.0},
	{"position": Vector3(32.0, 15.36, 67.20), "formation": CoinLineSpawner3D.Formation.LINE_HORIZONTAL, "flying": false, "yaw": 45.0},
]
const JRB_THREE_COIN_BOX := Vector3(-58.0, 13.40, -7.50)
const JRB_MOVING_OBJECT := preload("res://assets/jrb_moving_object.gd")
const JRB_POPULATION := preload("res://assets/jrb_population.gd")

var _water_music_ready := false
var _water_music_bootstrap_frames := 0
var _force_water_music_frames := 0
var _violin_active := false
var _drums_active := false
var _jrb_hidden_blue_coins: Array[Coin3D] = []
var _jrb_blue_switch_active := false
var _jrb_blue_switch_timer := 0.0


func _ready() -> void:
	# The pause menu and course score use the active course in CustomGlobals.
	# Set it here as well as on painting entry so direct scene launches work.
	var was_jrb := CustomGlobals.course_number == 3 and CustomGlobals.scene == scene_file_path
	CustomGlobals.course_id = 3
	CustomGlobals.course_number = 3
	CustomGlobals.course_name = "JOLLY ROGER BAY"
	CustomGlobals.scene = scene_file_path
	CustomGlobals.star_amount = 6
	CustomGlobals.star_ids = [1, 2, 3, 4, 5, 6]
	CustomGlobals.star_names = []
	if not was_jrb or CustomGlobals.selected_star_id == null or not CustomGlobals.star_ids.has(int(CustomGlobals.selected_star_id)):
		CustomGlobals.selected_star_id = 1
	if int(CustomGlobals.selected_star_id) == 1:
		var environment := $WorldEnvironment.environment as Environment
		$WorldEnvironment.environment = environment
		var sky := environment.sky as Sky
		environment.sky = sky
		var original := sky.sky_material as PanoramaSkyMaterial
		var tint := ShaderMaterial.new()
		tint.shader = preload("res://assets/jrb_mission_sky.gdshader")
		tint.set_shader_parameter("panorama", original.panorama)
		sky.sky_material = tint
	for rock_mesh in $StaticRocks.find_children("*", "MeshInstance3D", true, false):
		rock_mesh.add_to_group(&"libsm64_static_surfaces")
		_set_rock_roughness(rock_mesh)
	# The imported model retained the author's test formations. The macro
	# placements below are the sole source of JRB coins.
	for authored in $Area1.find_children("*", "CoinLineSpawner3D", true, false):
		authored.queue_free()
	_populate_jrb_coins()
	_populate_jrb_moving_objects()
	JRB_POPULATION.new().populate(self, lib_sm_64_mario)
	for node in get_tree().get_nodes_in_group(&"water_group"):
		if node is MeshInstance3D and is_ancestor_of(node) and node.mesh != null:
			_water_surfaces.append(node)
			if node.name == "Mesh20":
				_cave_water = node
				node.visible = true
	_outdoor_reflection_source = $WorldEnvironment.environment.reflected_light_source
	if _water_surfaces.is_empty():
		push_warning("Jolly Roger Bay has no water surface")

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


func _physics_process(_delta: float) -> void:
	if _libsm64_was_init and lib_sm_64_mario.id >= 0:
		lib_sm_64_mario.water_level = water_level_at(lib_sm_64_mario.global_position)
		_update_cave_lighting()
		_update_jrb_blue_coins(_delta)
		if _water_music_ready:
			_update_water_music()


func _set_rock_roughness(rock_mesh: MeshInstance3D) -> void:
	if rock_mesh.mesh == null:
		return
	for surface in range(rock_mesh.mesh.get_surface_count()):
		var source := rock_mesh.get_surface_override_material(surface)
		if source == null:
			source = rock_mesh.mesh.surface_get_material(surface)
		if source is BaseMaterial3D:
			var material := source.duplicate() as BaseMaterial3D
			material.roughness = 1.0
			rock_mesh.set_surface_override_material(surface, material)


func _populate_jrb_coins() -> void:
	CustomGlobals.red_coin_count = 0
	CustomGlobals.red_coin_amount = 8
	for index in JRB_RED_COINS.size():
		var coin := preload("res://assets/coin.tscn").instantiate() as Coin3D
		coin.red_coin = true
		coin.yellow_coin = false
		coin.coin_amount = 2
		coin.give_radius = 0.87
		coin.position = JRB_RED_COINS[index]
		coin.name = "JRBRedCoin%02d" % (index + 1)
		add_child(coin)
	for index in JRB_COIN_FORMATIONS.size():
		var entry: Dictionary = JRB_COIN_FORMATIONS[index]
		var spawner := CoinLineSpawner3D.new()
		spawner.name = "JRBCoinFormation%02d" % (index + 1)
		spawner.formation = entry.formation
		spawner.flying = entry.flying
		# The scene keeps SM64's X/Z axes, while the shared spawner maps them
		# through the quarter-turn used by the other converted courses.
		spawner.rotation.y = deg_to_rad(float(entry.yaw)) + PI / 2.0
		spawner.position = entry.position
		add_child(spawner)
	var coin_box := EBox3D.new()
	coin_box.mesh = preload("res://models/EBox.tres")
	var contents := ExclamationBoxSpawnableObjects.new()
	contents.object_type = "Triple Coins"
	coin_box.object_spawnable = contents
	coin_box.position = JRB_THREE_COIN_BOX
	coin_box.name = "JRBThreeCoinBox"
	add_child(coin_box)


func _update_jrb_blue_coins(delta: float) -> void:
	if _jrb_blue_switch_active:
		_jrb_blue_switch_timer += delta
		var any_coin_left := false
		for coin in _jrb_hidden_blue_coins:
			if is_instance_valid(coin) and not coin.is_queued_for_deletion():
				any_coin_left = true
				break
		if _jrb_blue_switch_timer >= 8.0 or not any_coin_left:
			_finish_jrb_blue_switch_cycle()

	# The purple switch owns the contact/press logic; no separate ground-pound
	# proximity trigger is needed here.

func _start_jrb_blue_switch_cycle() -> void:
	if _jrb_blue_switch_active:
		return
	_jrb_blue_switch_active = true
	_jrb_blue_switch_timer = 0.0
	_jrb_hidden_blue_coins.clear()
	for index in JRB_HIDDEN_BLUE_COINS.size():
		var coin := preload("res://assets/coin.tscn").instantiate() as Coin3D
		coin.blue_coin = true
		coin.yellow_coin = false
		coin.coin_amount = 5
		coin.give_radius = 0.87
		coin.position = JRB_HIDDEN_BLUE_COINS[index]
		coin.name = "JRBHiddenBlueCoin%02d" % (index + 1)
		add_child(coin)
		PhysicsInterpolationSetting.apply_to(coin, false) # Coin3D owns render interpolation.
		_jrb_hidden_blue_coins.append(coin)

func _finish_jrb_blue_switch_cycle() -> void:
	for coin in _jrb_hidden_blue_coins:
		if is_instance_valid(coin):
			coin.queue_free()
	_jrb_hidden_blue_coins.clear()
	_jrb_blue_switch_active = false
	_jrb_blue_switch_timer = 0.0


func _populate_jrb_moving_objects() -> void:
	var platform := JRB_MOVING_OBJECT.new()
	platform.kind = JRB_MOVING_OBJECT.Kind.FLOATING_PLATFORM
	platform.mesh_scene = preload("res://assets/jrb_floating_bridge.tscn")
	platform.position = Vector3(-10.59, 10.25, 70.72)
	platform.rotation.y = deg_to_rad(247.0)
	platform.name = "JRBFloatingPlatform"
	add_child(platform)
	if int(CustomGlobals.selected_star_id) > 1:
		var sliding_box := JRB_MOVING_OBJECT.new()
		sliding_box.kind = JRB_MOVING_OBJECT.Kind.SLIDING_BOX
		sliding_box.mesh_scene = preload("res://assets/jrb_pirate_box.tscn")
		sliding_box.position = Vector3(46.68, 14.34, 29.16)
		sliding_box.name = "JRBSlidingBox"
		add_child(sliding_box)
	var pillars := [
		Vector3(20.78, -28.63, -46.96), Vector3(-14.03, -28.63, -46.96),
		Vector3(-10.96, -28.63, -32.62), Vector3(3.37, -28.63, -51.06),
		Vector3(20.78, -28.63, -62.32), Vector3(43.30, -28.63, -56.18),
	]
	for index in pillars.size():
		var base := JRB_MOVING_OBJECT.new()
		base.kind = JRB_MOVING_OBJECT.Kind.PILLAR_BASE
		base.mesh_scene = preload("res://assets/jrb_pillar_base.tscn")
		base.position = pillars[index] + Vector3.DOWN * 1.03
		base.rotation.y = PI / 2.0
		base.name = "JRBPillarBase%02d" % (index + 1)
		add_child(base)
		var pillar := JRB_MOVING_OBJECT.new()
		pillar.kind = JRB_MOVING_OBJECT.Kind.FALLING_PILLAR
		pillar.mesh_scene = preload("res://assets/jrb_falling_pillar.tscn")
		pillar.position = pillars[index]
		# SM64 starts these at face yaw 90 degrees (+X). The Godot
		# pillar tilts toward local -X, so its yaw needs a 90-degree offset.
		pillar.rotation.y = PI
		pillar.name = "JRBFallingPillar%02d" % (index + 1)
		add_child(pillar)


func _update_water_music() -> void:
	if not LibSM64.has_method("set_music_channel_volume"):
		return
	var point := lib_sm_64_mario.global_position
	# Match SM64's JRB music dynamics from src/audio/external.c (scaled by 100).
	# The high ledge and out-of-bounds shelf use dynamic 0, which mutes both layers.
	var muted_by_height := point.y >= 10.0 or (point.y >= 9.45 and point.x < -52.6)
	var violin := not muted_by_height
	# JRB's drum dynamic (dynamic 2) is selected at Y >= -3100 and Z < -900.
	var drums := not muted_by_height and point.y >= -31.0 and point.z < -9.0
	if _water_music_bootstrap_frames > 0:
		_water_music_bootstrap_frames -= 1
		if not violin:
			_set_water_channels(VIOLIN_CHANNELS, false, 0.0)
		if not drums:
			_set_water_channels(DRUM_CHANNELS, false, 0.0)
	if _force_water_music_frames > 0:
		# Restarting SEQ_LEVEL_WATER after shell music recreates the sequence
		# channels without resetting our cached layer state. Reapply the active
		# JRB mix briefly so the violin/drums return on the new sequence too.
		_violin_active = violin
		_drums_active = drums
		_set_water_channels(VIOLIN_CHANNELS, violin, 0.0)
		_set_water_channels(DRUM_CHANNELS, drums, 0.0)
		_force_water_music_frames -= 1
		return
	if violin != _violin_active:
		_violin_active = violin
		_set_water_channels(VIOLIN_CHANNELS, violin, WATER_LAYER_FADE)
	if drums != _drums_active:
		_drums_active = drums
		_set_water_channels(DRUM_CHANNELS, drums, WATER_LAYER_FADE)


func restore_water_music_after_shell() -> void:
	_force_water_music_frames = 8
	_update_water_music()


func _set_water_channels(channels: Array, active: bool, fade: float) -> void:
	for channel in channels:
		LibSM64.call("set_music_channel_volume", LibSM64.SEQ_PLAYER_LEVEL, int(channel), 1.0 if active else 0.0, fade)


func _update_cave_lighting() -> void:
	if _cave_water == null or _cave_water.mesh == null:
		return
	var view := get_viewport().get_camera_3d()
	if view == null:
		return
	var local := _cave_water.to_local(view.global_position)
	var bounds := _cave_water.mesh.get_aabb().grow(12.0)
	var cave := bounds.has_point(local) and view.global_position.y < 8.0
	if cave == _in_cave:
		return
	_in_cave = cave
	$WorldEnvironment.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if cave else _outdoor_reflection_source
	$WorldEnvironment.reflection_suppressed = cave
	$DirectionalLight3D.visible = not cave


func water_level_at(world_position: Vector3) -> float:
	for surface in _water_surfaces:
		if not is_instance_valid(surface) or surface.mesh == null:
			continue
		var local_position := surface.to_local(world_position)
		var bounds := surface.mesh.get_aabb()
		if local_position.x >= bounds.position.x and local_position.x <= bounds.end.x \
		and local_position.z >= bounds.position.z and local_position.z <= bounds.end.z:
			return surface.global_position.y
	return NO_WATER_LEVEL


func _on_tree_exiting():
	if _libsm64_was_init:
		LibSM64.stop_background_music(LibSM64.SEQ_LEVEL_WATER)
		lib_sm_64_mario.delete()
		LibSM64Global.terminate()


func _init_libsm64() -> void:
	if _libsm64_was_init:
		return
	_libsm64_was_init = LibSM64Global.init()
	if not _libsm64_was_init:
		push_error("Failed to initialize LibSM64Global")
		return
	
	%LibSM64StaticSurfacesHandler.load_static_surfaces()
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()
	await get_tree().physics_frame
	if not is_inside_tree():
		return

	print("LibSM64: ROM size=", LibSM64Global.rom.size())
	print("LibSM64: mario_texture is null?", LibSM64Global.mario_texture == null)

	# create Mario
	lib_sm_64_mario.create()
	SaveManager.apply_to_mario(lib_sm_64_mario)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
		return
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	%HUD._mario = lib_sm_64_mario
	
	lib_sm_64_mario.set_starting_cap(start_cap, 0.0, false)
	lib_sm_64_mario.water_level = water_level_at(lib_sm_64_mario.global_position)
	lib_sm_64_mario.particle_system.water_provider = self

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LevelGlobals.music_index = musik
	%LevelGlobals.play_musik(start_cap)
	%LibSM64AudioStreamPlayer.play()
	# The sequence creates its channels during the first audio update.
	await get_tree().process_frame
	if is_inside_tree() and LibSM64.has_method("set_music_channel_volume"):
		_set_water_channels(VIOLIN_CHANNELS, false, 0.0)
		_set_water_channels(DRUM_CHANNELS, false, 0.0)
		_water_music_bootstrap_frames = 12
		_water_music_ready = true
		_update_water_music()

	CustomGlobals.apply_course_exit(lib_sm_64_mario)


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
