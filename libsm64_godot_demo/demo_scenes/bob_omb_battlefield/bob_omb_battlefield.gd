
extends Node3D


const BombOmbBattlefieldSurfaces = preload("res://libsm64_godot_demo/levels/bob_omb_battlefield/bob_omb_battlefield_surfaces.gd")
const BattlefieldObjects = preload("res://assets/bob_objects/battlefield_objects.gd")

var battlefield_objects: Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = 3

var _comet_paused_for_cap := false
var _comet_stopped_for_star := false


func _ready() -> void:
	%BattlefieldMesh.mesh = BombOmbBattlefieldSurfaces.generate_godot_mesh()
	LibSM64SurfaceHandlerBase.register_object_collision(
		%BattlefieldMesh,
		%BattlefieldMesh.mesh.get_faces(),
		%BattlefieldMesh.global_transform
	)
	%BattlefieldMesh.mesh.surface_set_material(
		0,
		preload("res://libsm64_godot_demo/resources/bob_omb_battlefield_material.tres")
	)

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
	if not SaveManager.purple_switch_enabled() or CustomGlobals.selected_star_id != 8:
		return

	# Stop the comet music when Mario performs the star-get exit action.
	if lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_STAR_DANCE_EXIT:
		_comet_stopped_for_star = true
		$purple_comet.stop()
		return

	# Do not restart the music after collecting a star.
	if _comet_stopped_for_star:
		return

	if lib_sm_64_mario.is_collecting_star():
		_comet_paused_for_cap = true
		$purple_comet.stop()
		return

	# Check whether Mario currently has a special cap.
	var has_special_cap: bool = (
		(lib_sm_64_mario.flags & LibSM64.MarioFlags.MARIO_WING_CAP) != 0
		or (lib_sm_64_mario.flags & LibSM64.MarioFlags.MARIO_METAL_CAP) != 0
		or (lib_sm_64_mario.flags & LibSM64.MarioFlags.MARIO_VANISH_CAP) != 0
	)

	if has_special_cap or %LevelGlobals.shell_riding_music_active:
		_comet_paused_for_cap = true
		$purple_comet.stop()
	elif _comet_paused_for_cap:
		_comet_paused_for_cap = false
		$purple_comet.play()


func _on_tree_exiting() -> void:
	if _libsm64_was_init:
		LibSM64.stop_background_music(LibSM64.SEQ_LEVEL_GRASS)
		lib_sm_64_mario.delete()
		LibSM64Global.terminate()


func _init_libsm64() -> void:
	_libsm64_was_init = LibSM64Global.init()
	if not _libsm64_was_init:
		push_error("Failed to initialize LibSM64Global")
		return

	%LibSM64StaticSurfacesHandler.load_static_surfaces()
	BombOmbBattlefieldSurfaces.load_static_surfaces()
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()

	# Allow one physics frame so surface nodes are fully registered.
	await get_tree().physics_frame

	print("LibSM64: ROM size=", LibSM64Global.rom.size())
	print("LibSM64: mario_texture is null?", LibSM64Global.mario_texture == null)

	lib_sm_64_mario.create()
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)

	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	lib_sm_64_mario.set_starting_cap(start_cap, 0, false)

	%DebugHUD.mario = lib_sm_64_mario
	%HUD._mario = lib_sm_64_mario

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LibSM64AudioStreamPlayer.play()
	lib_sm_64_mario.lives_changed.emit()

	battlefield_objects = BattlefieldObjects.new()
	battlefield_objects.name = "BattlefieldObjects"
	add_child(battlefield_objects)
	battlefield_objects.populate(self, lib_sm_64_mario)

	if SaveManager.purple_switch_enabled() and CustomGlobals.selected_star_id == 8:
		var purple_mission := preload("res://assets/purple_coin_mission.gd").new()
		purple_mission.name = "PurpleCoinMission"
		add_child(purple_mission)
		purple_mission.configure(
			self,
			lib_sm_64_mario,
			8,
			"Purple Coins on the Battlefield"
		)
		_comet_paused_for_cap = false
		_comet_stopped_for_star = false
		$purple_comet.play()
	else:
		%LevelGlobals.music = musik
		%LevelGlobals.play_musik()


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()


func return_after_star() -> void:
	var target := "res://assets/castle_interior.tscn"

	CustomGlobals.pending_course_exit = {
		"scene": target,
		"secret": true,
		"success": true,
		"lives": lib_sm_64_mario.lives,
		"marker": "BOBSuccess",
		"use_entry_pose": false,
		"painting_exit": true,
	}

	CustomGlobals.change_scene_async(target)
