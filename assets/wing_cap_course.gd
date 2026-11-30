@tool
extends Node3D
## TOTWC gameplay uses the terrain and base nodes placed in the scene.
const MACROS = [["macro_box_wing_cap", 0, 0, -1760, -600], ["macro_coin_ring_vertical_flying", 90, 0, -1000, 3000], ["macro_coin_ring_vertical_flying", 0, -3500, -200, 0], ["macro_coin_ring_vertical_flying", 0, 4500, 1400, 0], ["macro_coin_ring_vertical_flying", 90, 0, 600, -4000], ["macro_red_coin", 0, -100, 800, -4000], ["macro_red_coin", 0, -3500, 0, 100], ["macro_red_coin", 0, 100, -800, 3000], ["macro_red_coin", 0, 4500, 1600, -100], ["macro_red_coin", 0, 100, 800, -4000], ["macro_red_coin", 0, -3500, 0, -100], ["macro_red_coin", 0, -100, -800, 3000], ["macro_red_coin", 0, 4500, 1600, 100], ["macro_yellow_coin_1", 0, 2913, 1200, -2941], ["macro_yellow_coin_1", 0, 3954, 1400, -1817], ["macro_yellow_coin_1", 0, 1554, 1000, -3680], ["macro_yellow_coin_1", 0, -2657, 400, -2742], ["macro_yellow_coin_1", 0, -1485, 600, -3628], ["macro_yellow_coin_1", 0, -3231, 200, -1514], ["macro_yellow_coin_1", 0, -2197, -400, 2142], ["macro_yellow_coin_1", 0, -3056, -200, 1310], ["macro_yellow_coin_1", 0, -1144, -600, 2742], ["macro_yellow_coin_1", 0, 3680, 1800, 1439], ["macro_yellow_coin_1", 0, 2080, 2000, 2080], ["macro_yellow_coin_1", 0, 920, 2200, 1920], ["macro_yellow_coin_1", 0, -40, 2400, 1520], ["macro_yellow_coin_1", 0, -960, 2600, 1040], ["macro_yellow_coin_1", 0, -1760, 2800, 600]]
const STAR = "res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn"
var mario: LibSM64Mario
var initialized := false
var red_star_spawned := false
var return_scene := "res://assets/castle_interior.tscn"
var previous_course := 1
var previous_course_name := ""
var red_star: PowerStar3D
var returning := false
var _comet_paused_for_cap = true
var _comet_stopped_for_star = false

func _ready() -> void:
	previous_course = CustomGlobals.course_number
	previous_course_name = CustomGlobals.course_name
	CustomGlobals.course_number = 21
	CustomGlobals.course_name = "TOWER OF THE WING CAP"
	CustomGlobals.red_coin_count = 0
	if CustomGlobals.course_return_scene.is_empty():
		CustomGlobals.remember_course_return(return_scene, Transform3D.IDENTITY)
	mario = $LibSM64Mario
	mario.camera = $LibSM64Mario/CameraRig
	%DebugHUD.mario = mario
	%HUD._mario = mario
	var terrain := MeshInstance3D.new()
	terrain.name = "DecompCollision"
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = preload("res://assets/totwc_collision.gd").faces()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	terrain.mesh = mesh
	terrain.visible = false
	terrain.transform = $Area1.transform * Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3.ZERO)
	add_child(terrain)
	terrain.add_to_group("libsm64_static_surfaces")
	var fall := DeathPlane3D.new()
	fall.name = "WarpFloor"
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(400, 0.1, 400)
	fall.mesh = floor_mesh
	fall.position = _course_position(Vector3(0, -8190, 0))
	fall.secret_course = true
	fall.destination_scene = CustomGlobals.course_return_scene
	fall.spawn_marker_name = "TOTWCReturn"
	add_child(fall)
	fall.visible = false
	var cap_switch := CapSwitch3D.new()
	cap_switch.position = _course_position(Vector3(0, -2047, 10))
	cap_switch.mario = mario
	add_child(cap_switch)
	for data in MACROS:
		_spawn_macro(data)
	if SaveManager.purple_switch_enabled() and CustomGlobals.selected_star_id == 8:
		var purple_mission := preload("res://assets/purple_coin_mission.gd").new()
		purple_mission.name = "PurpleCoinMission"
		add_child(purple_mission)
		purple_mission.configure(
			self,
			mario,
			8,
			"Purple Coins in the Tower"
		)
		_comet_paused_for_cap = false
		_comet_stopped_for_star = false
		$purple_comet.play()
	else:
		%LevelGlobals.play_musik(LibSM64.MARIO_WING_CAP)

	if not %RomPickerDialog.rom_loaded.is_connected(_init_libsm64):
		%RomPickerDialog.rom_loaded.connect(_init_libsm64)
	if LibSM64Global.rom.is_empty() and not SaveManager.has_cached_rom():
		%RomPickerDialog.pick_rom()
	else:
		_init_libsm64()

func _course_position(point: Vector3) -> Vector3:
	# The editor course uses the imported model's original X/Y/Z axes.
	return to_local($Area1.to_global(point / 100.0))

func _init_libsm64() -> void:
	if initialized:
		return
	if LibSM64Global.rom.is_empty():
		LibSM64Global.load_rom_file(SaveManager.get_rom_path())
	initialized = LibSM64Global.init()
	if not initialized:
		push_error("Tower of the Wing Cap requires the selected SM64 ROM.")
		return
	%LibSM64StaticSurfacesHandler.load_static_surfaces()
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()
	mario.create()
	SaveManager.apply_to_mario(mario)
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	LibSM64.mario_tick(mario.id, inputs)
	mario.set_starting_cap(LibSM64.MARIO_WING_CAP, 40.0, false)
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_WING_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.action = LibSM64.ACT_FLYING
	mario.forward_velocity = 25.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)
	# Use the shared cap music lifecycle so the theme fades with the cap
	# and returns to the course music when it expires.
	$LevelGlobals.play_musik(LibSM64.MARIO_WING_CAP)
	%LibSM64AudioStreamPlayer.play()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _spawn_macro(data: Array) -> void:
	var at := _course_position(Vector3(data[2], data[3], data[4]))
	match data[0]:
		"macro_box_wing_cap":
			var box := preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/WCBox.gd").new()
			box.mesh = BoxMesh.new()
			box.mesh.size = Vector3(0.8, 0.8, 0.8)
			var material := StandardMaterial3D.new()
			material.albedo_texture = preload("res://models/WCBox_wing_cap_box_front.rgba16.png")
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			box.material_override = material
			box.position = at
			add_child(box)
		"macro_coin_ring_vertical_flying":
			var ring := CoinLineSpawner3D.new()
			ring.formation = CoinLineSpawner3D.Formation.RING_VERTICAL
			ring.flying = true
			ring.position = at
			ring.rotation.y = $Area1.rotation.y + PI / 2.0 - deg_to_rad(data[1])
			ring.mario = mario
			add_child(ring)
		"macro_red_coin", "macro_yellow_coin_1":
			var coin := preload("res://assets/coin.tscn").instantiate() as Coin3D
			coin.position = at
			coin.red_coin = data[0] == "macro_red_coin"
			coin.yellow_coin = not coin.red_coin
			coin.coin_amount = 2 if coin.red_coin else 1
			coin.give_radius = 1.6
			# Native coin vertices rise from the macro origin, rather than hanging
			# below it like the generic editor coin. Red coins are 70 units high;
			# yellow coins are 64 (actors/coin/model.inc.c).
			var height := (70.0 if coin.red_coin else 64.0) / LibSM64.scale_factor
			coin.sprite_offset_y = height * 0.5
			coin.coin_half_height = height * 0.5
			var texture := coin.sprite_frames_file.get_frame_texture(coin.animationname, 0)
			coin.sprite_pixel_size = height / texture.get_height()
			add_child(coin)

func _process(_delta: float) -> void:
	if not initialized:
		return
	if CustomGlobals.red_coin_count == 8 and not red_star_spawned:
		red_star_spawned = true
		var star := load(STAR).instantiate() as PowerStar3D
		star.position = _course_position(Vector3(800, -1700, 0))
		red_star = star
		star.star_id = 1
		star.star_name = "Tower of the Wing Cap"
		star.spawn_with_animation = false
		add_child(star)
		star.owner = self
		LibSM64.play_sound_global(LibSM64.SOUND_GENERAL2_STAR_APPEARS)


func return_after_star() -> void:
	if returning:
		return
	returning = true
	CustomGlobals.pending_course_exit = {
		"scene": CustomGlobals.course_return_scene, "secret": true, "success": true,
		"falling_exit": true,
		"lives": mario.lives, "marker": "TOTWCSuccess", "use_entry_pose": true,
		"pose": CustomGlobals.course_return_pose,
	}
	CustomGlobals.change_scene_async(CustomGlobals.course_return_scene)

func _exit_tree() -> void:
	var previous: Variant = CustomGlobals.get_meta("wing_cap_selection_previous", {})
	if previous is Dictionary and not previous.is_empty():
		CustomGlobals.course_number = int(previous.course_number)
		CustomGlobals.course_name = String(previous.course_name)
		CustomGlobals.scene = String(previous.scene)
		CustomGlobals.star_amount = previous.star_amount
		CustomGlobals.star_ids = previous.star_ids
		CustomGlobals.star_names = previous.star_names
		CustomGlobals.remove_meta("wing_cap_selection_previous")
	else:
		CustomGlobals.course_number = previous_course
		CustomGlobals.course_name = previous_course_name
	if initialized:
		mario.delete()
		LibSM64Global.terminate()
