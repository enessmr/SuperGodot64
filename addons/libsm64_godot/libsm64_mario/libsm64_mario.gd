@icon("res://addons/libsm64_godot/libsm64_mario/libsm64_mario.svg")
class_name LibSM64Mario
extends Node3D
## Node that instances a Mario into a scenario and provides an interface to control it.

const FULL_HEALTH = 0x0880
const HEALTH_WEDGE = 0x0100

signal simulation_tick_completed

signal action_changed(action: LibSM64.ActionFlags)
signal flags_changed(flags: LibSM64.MarioFlags)
signal particle_flags_changed(particle_flags: LibSM64.ParticleFlags)
signal health_changed(health: int)
signal health_wedges_changed(health_wedges: int)

var vanish_cap: bool = false

@export var camera: Node3D
@export var interpolate: bool = true
@export var spawn_in_air := true
## Override the hand geometry, or let Mario's action choose it automatically.
@export_enum("Automatic:-1", "Fists:0", "Open:1", "Peace Sign:2", "Holding Cap:3", "Holding Wing Cap:4", "Right Open:5")
var hand_state: int = -1:
	set(value):
		if value < -1 or value > 5:
			return
		hand_state = value
		_hand_pose_changed = true
		if _id >= 0 and LibSM64.has_method("set_mario_hand_state"):
			LibSM64.call("set_mario_hand_state", _id, hand_state)

var _hand_pose_changed := false
## Local-space offset applied to the LibSM64 collision/render position.
## Visual node remains at the raw SM64 position; use for riding-shell support.
var collision_position_offset: Vector3 = Vector3.ZERO
var _last_collision_position_offset: Vector3 = Vector3.ZERO

@export_group("Mario Inputs Actions", "mario_inputs_")
@export var mario_inputs_stick_left := &"libsm64_mario_inputs_stick_left"
@export var mario_inputs_stick_right := &"libsm64_mario_inputs_stick_right"
@export var mario_inputs_stick_up := &"libsm64_mario_inputs_stick_up"
@export var mario_inputs_stick_down := &"libsm64_mario_inputs_stick_down"
@export var mario_inputs_button_a := &"libsm64_mario_inputs_button_a"
@export var mario_inputs_button_b := &"libsm64_mario_inputs_button_b"
@export var mario_inputs_button_z := &"libsm64_mario_inputs_button_z"

var _id: int = -1

var id: int:
	get:
		return _id


var _action := LibSM64.ActionFlags.ACT_UNINITIALIZED:
	set(value):
		if value != _action:
			_action = value
			action_changed.emit(_action)


var action: LibSM64.ActionFlags:
	get:
		return _action
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_action(_id, value)
		_action = value
		if _mario_interpolator.mario_state_current != null:
			_mario_interpolator.mario_state_current.action = value
			_mario_interpolator.mario_state_previous.action = value

var coin_count: int = 0
signal coins_changed

func add_coins(amount: int) -> void:
	coin_count = clampi(coin_count + amount, 0, 999)
	coins_changed.emit()

func get_save_coin_count() -> int:
	return clampi(coin_count, 0, 255)

# Lives belong to the running game, not to a scene's Mario instance.
var lives: int:
	get:
		var globals := _session_globals()
		return int(globals.session_lives) if globals != null else _lives_without_session
	set(value):
		_lives_without_session = clampi(value, -127, 100)
		var globals := _session_globals()
		if globals != null:
			globals.session_lives = _lives_without_session

var _lives_without_session := 4

func _session_globals() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("CustomGlobals") if tree != null else null

func add_lives(amount: int) -> void:
	lives += maxi(amount, 0)
	lives_changed.emit()

func remove_lives(amount: int) -> void:
	lives -= maxi(amount, 0)
	lives_changed.emit()

signal lives_changed

var action_name: StringName:
	get:
		return _to_action_name(_action)


var _anim_id := LibSM64.MarioAnimID.MARIO_ANIM_SLOW_LEDGE_GRAB

var anim_id: LibSM64.MarioAnimID:
	get:
		return _anim_id
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_animation(_id, value)
		_anim_id = value


var _anim_frame: int = 0

var anim_frame: int:
	get:
		return _anim_frame
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_anim_frame(_id, value)
		_anim_frame = value


var _flags := 0 as LibSM64.MarioFlags:
	set(value):
		if value != _flags:
			_flags = value
			flags_changed.emit(_flags)


var flags: LibSM64.MarioFlags:
	get:
		return _flags
	set(value):
		if _id < 0:
			return

		if (value & LibSM64.MARIO_SPECIAL_CAPS) != 0:
			value |= LibSM64.MARIO_NORMAL_CAP
		LibSM64.set_mario_state(_id, value)
		_flags = value


var _particle_flags := 0 as LibSM64.ParticleFlags:
	set(value):
		if value != _particle_flags:
			_particle_flags = value
			particle_flags_changed.emit(_particle_flags)


var particle_flags: LibSM64.ParticleFlags:
	get:
		return _particle_flags


var _velocity: Vector3 = Vector3.ZERO

var velocity: Vector3:
	get:
		return _velocity
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_velocity(_id, value)
		_velocity = value

		if _mario_interpolator.mario_state_current:
			_mario_interpolator.mario_state_current.velocity = _velocity
			_mario_interpolator.mario_state_previous.velocity = _velocity


var _forward_velocity: float = 0.0

var forward_velocity: float:
	get:
		return _forward_velocity
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_forward_velocity(_id, value)
		_forward_velocity = value

		if _mario_interpolator.mario_state_current:
			_mario_interpolator.mario_state_current.forward_velocity = _forward_velocity
			_mario_interpolator.mario_state_previous.forward_velocity = _forward_velocity


var _face_angle: float = 0.0:
	set(value):
		global_rotation.y = value
		_face_angle = value


var face_angle: float:
	get:
		return _face_angle
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_face_angle(_id, value)
		_face_angle = value

		if _mario_interpolator.mario_state_current:
			_mario_interpolator.mario_state_current.face_angle = _face_angle
			_mario_interpolator.mario_state_previous.face_angle = _face_angle


var _health: int = FULL_HEALTH:
	set(value):
		if value != _health:
			_health = value
			health_changed.emit(_health)
			health_wedges_changed.emit(health_wedges)


var health: int:
	get:
		return _health
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_health(_id, value)
		_health = value


var health_wedges: int:
	get:
		return _health >> 0x8 if _health > 0 else 0x0
	set(value):
		if _id < 0:
			return

		var new_health: int = value << 0x8 if value > 0 else 0x0

		LibSM64.set_mario_health(_id, new_health)
		_health = new_health


var _invincibility_time: float = 0.0

var invincibility_time: float:
	get:
		return _invincibility_time
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_invincibility(_id, value)
		_invincibility_time = value

		if _mario_interpolator.mario_state_current:
			_mario_interpolator.mario_state_current.invincibility_time = _invincibility_time
			_mario_interpolator.mario_state_previous.invincibility_time = _invincibility_time


var _water_level_in_libsm64: int = -100000

var water_level: float:
	get:
		return float(_water_level_in_libsm64) / LibSM64.scale_factor
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_water_level(_id, value)
		_water_level_in_libsm64 = int(value * LibSM64.scale_factor)


var _gas_level_in_libsm64: int = -100000

var gas_level: float:
	get:
		return float(_gas_level_in_libsm64) / LibSM64.scale_factor
	set(value):
		if _id < 0:
			return

		LibSM64.set_mario_gas_level(_id, value)
		_gas_level_in_libsm64 = int(value * LibSM64.scale_factor)


var _mesh_instance: MeshInstance3D
var _mesh: ArrayMesh

var _mario_interpolator := LibSM64MarioInterpolator.new()

var _default_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_default_material.tres"
).duplicate(true) as StandardMaterial3D

var _vanish_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_vanish_material.tres"
).duplicate(true) as StandardMaterial3D

var _metal_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_metal_material.tres"
).duplicate(true) as StandardMaterial3D

var _wing_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_wing_material.tres"
).duplicate(true) as StandardMaterial3D

var _metal_wing_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_metal_wing_material.tres"
).duplicate(true) as StandardMaterial3D

var _metal_wing_vanish_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_metal_vanish_wing_material.tres"
).duplicate(true) as StandardMaterial3D

var _wing_vanish_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_vanish_wing_material.tres"
).duplicate(true) as StandardMaterial3D

var _metal_vanish_material := preload(
	"res://addons/libsm64_godot/libsm64_mario/libsm64_mario_vanish_metal_material.tres"
).duplicate(true) as StandardMaterial3D


var _physics_time_since_last_tick: float = 0.0
var _reset_interpolation_next_tick: bool = false


enum PlayMode {
	NORMAL,
	PAUSED,
	FRAME_ADVANCE,
}


var play_mode := PlayMode.NORMAL

## Optional owner of movement at the native 30 Hz tick (for fake pole climbing).
var external_motion_controller: Node


# ============================================================
# TEMPORARY STAR COLLECTION STATE
# ============================================================

var _collecting_star: bool = false
var _cap_timer_ticks := 0
var _visual_tick := 0
var _alpha_multiplier := 1.0
const CAP_FLICKER_FRAMES := 0x4444449249255555

var stars_collected: int = 0


var particle_system: SM64ParticleSystem


func _ready() -> void:
	# Mario's pose and mesh are interpolated manually from LibSM64's tick states.
	# Disable Godot's second interpolation pass to avoid lag/jitter stacking.
	PhysicsInterpolationSetting.apply_to(self, false)
	_mesh_instance = MeshInstance3D.new()
	add_child(_mesh_instance)

	_mesh_instance.top_level = true
	PhysicsInterpolationSetting.apply_to(_mesh_instance, false)
	_mesh_instance.position = Vector3.ZERO
	_mesh_instance.rotation = Vector3.ZERO

	_mesh = ArrayMesh.new()
	_mesh_instance.mesh = _mesh
	_mesh_instance.ignore_occlusion_culling = true
	lives_changed.emit()

	_configure_material_alpha()
	particle_system = preload("res://assets/particles/sm64_particle_system.gd").new()
	particle_system.name = "SM64Particles"
	particle_system.mario = self
	add_child(particle_system)


func _configure_material_alpha() -> void:
	var materials: Array[StandardMaterial3D] = [
		_default_material, _vanish_material, _metal_material, _wing_material,
		_metal_wing_material, _metal_wing_vanish_material,
		_wing_vanish_material, _metal_vanish_material
	]
	for material in materials:
		var is_vanish := material in [
			_vanish_material, _metal_vanish_material,
			_wing_vanish_material, _metal_wing_vanish_material
		]
		var alpha := _alpha_multiplier * (0.5 if is_vanish else 1.0)
		var transparency := BaseMaterial3D.TRANSPARENCY_ALPHA_HASH if is_vanish or _alpha_multiplier < 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.transparency = transparency
		material.albedo_color.a = alpha
		if material.next_pass is BaseMaterial3D:
			var texture_pass := material.next_pass as BaseMaterial3D
			texture_pass.transparency = transparency
			texture_pass.albedo_color.a = alpha


func alpha_set(alpha_mario: float) -> void:
	_alpha_multiplier = clampf(alpha_mario, 0.0, 1.0)
	_configure_material_alpha()


func alpha_reset() -> void:
	_alpha_multiplier = 1.0
	_configure_material_alpha()


func _cap_flickers_normal() -> bool:
	return _cap_timer_ticks > 0 and _cap_timer_ticks < 64 and (CAP_FLICKER_FRAMES & (1 << _cap_timer_ticks)) != 0


func _advance_cap_timer(state_flags: int, state_action: int) -> void:
	if (state_flags & LibSM64.MARIO_SPECIAL_CAPS) == 0:
		_cap_timer_ticks = 0
		return
	# Also cover caps granted directly through the native API.
	if _cap_timer_ticks == 0:
		_cap_timer_ticks = 1800 if (state_flags & LibSM64.MARIO_WING_CAP) != 0 else 600
	# Match mario.c: the final 60 ticks always run, even during dialogue.
	if _cap_timer_ticks <= 60 or state_action not in [
		LibSM64.ACT_READING_AUTOMATIC_DIALOG, LibSM64.ACT_READING_NPC_DIALOG,
		LibSM64.ACT_READING_SIGN, LibSM64.ACT_IN_CANNON
	]:
		_cap_timer_ticks = maxi(0, _cap_timer_ticks - 1)


func _process(delta: float) -> void:
	if _id < 0:
		return

	var lerp_t: float = _calculate_lerp_t()

	vanish_cap = (_flags & LibSM64.MARIO_VANISH_CAP) != 0

	_update_lerped_members_from_mario_state(lerp_t)
	_update_mesh(lerp_t)


func _calculate_lerp_t() -> float:
	if play_mode == PlayMode.PAUSED:
		return 1.0

	var sm64_ticks_per_physics_tick: float = (
		Engine.physics_ticks_per_second * LibSM64.tick_delta_time
	)

	var sm64_tick_fraction: float = (
		_physics_time_since_last_tick / LibSM64.tick_delta_time
	)

	var physics_fraction: float = (
		Engine.get_physics_interpolation_fraction() /
		sm64_ticks_per_physics_tick
	)

	return clampf(sm64_tick_fraction + physics_fraction, 0.0, 1.0)


func _update_lerped_members_from_mario_state(lerp_t: float) -> void:
	var mario_state: LibSM64MarioState

	if interpolate:
		mario_state = _mario_interpolator.interpolate_mario_state(lerp_t)
	else:
		mario_state = _mario_interpolator.mario_state_current

	_set_visual_position_from_state(mario_state.position)
	_velocity = mario_state.velocity
	_forward_velocity = mario_state.forward_velocity

	_face_angle = mario_state.face_angle

	_invincibility_time = mario_state.invincibility_time

signal stars_changed
signal stars_loaded

func _update_mesh(lerp_t: float) -> void:
	var material: StandardMaterial3D
	var caps := _flags & LibSM64.MARIO_SPECIAL_CAPS
	if (caps & LibSM64.MARIO_VANISH_CAP) != 0 and _cap_flickers_normal():
		caps = 0

	if caps == (LibSM64.MARIO_METAL_CAP | LibSM64.MARIO_WING_CAP):
		material = _metal_wing_material

	elif caps == (
		LibSM64.MARIO_METAL_CAP |
		LibSM64.MARIO_VANISH_CAP |
		LibSM64.MARIO_WING_CAP
	):
		material = _metal_wing_vanish_material

	elif caps == (
		LibSM64.MARIO_WING_CAP |
		LibSM64.MARIO_VANISH_CAP
	):
		material = _wing_vanish_material

	elif caps == (
		LibSM64.MARIO_METAL_CAP |
		LibSM64.MARIO_VANISH_CAP
	):
		material = _metal_vanish_material

	elif caps == LibSM64.MARIO_VANISH_CAP:
		material = _vanish_material

	elif caps == LibSM64.MARIO_METAL_CAP:
		material = _metal_material

	elif caps == LibSM64.MARIO_WING_CAP:
		material = _wing_material

	else:
		material = _default_material

	var final_material: StandardMaterial3D = material
	var state := _mario_interpolator.mario_state_current
	_mesh_instance.visible = state == null or int(round(state.invincibility_time / LibSM64.tick_delta_time)) < 3 or (_visual_tick & 1) == 0

	# A newly created Mario can render before its first simulation tick.
	if _mario_interpolator.array_mesh_triangles_current.size() != ArrayMesh.ARRAY_MAX:
		return
	var array_mesh_triangles: Array

	if interpolate:
		array_mesh_triangles = (
			_mario_interpolator.interpolate_array_mesh_triangles(lerp_t)
		)
	else:
		array_mesh_triangles = (
			_mario_interpolator.array_mesh_triangles_current
		)

	if (
		not array_mesh_triangles.is_empty()
		and not array_mesh_triangles[ArrayMesh.ARRAY_VERTEX].is_empty()
	):
		var visual_state: LibSM64MarioState = (
			_mario_interpolator.interpolate_mario_state(lerp_t)
			if interpolate
			else _mario_interpolator.mario_state_current
		)
		# The native star exit action turns Mario's rendered model away from
		# the entrance while he falls. Course exits already set the desired
		# marker-facing yaw, so remove that cutscene-only half turn visually.
		if visual_state.action == LibSM64.ACT_FALLING_EXIT_AIRBORNE:
			var rotation := Basis(Vector3.UP, PI)
			var vertices: PackedVector3Array = array_mesh_triangles[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = array_mesh_triangles[Mesh.ARRAY_NORMAL]
			for i in vertices.size():
				vertices[i] = visual_state.position + rotation * (vertices[i] - visual_state.position)
			for i in normals.size():
				normals[i] = rotation * normals[i]
			array_mesh_triangles[Mesh.ARRAY_VERTEX] = vertices
			array_mesh_triangles[Mesh.ARRAY_NORMAL] = normals

		_mesh.clear_surfaces()

		_mesh.add_surface_from_arrays(
			Mesh.PRIMITIVE_TRIANGLES,
			array_mesh_triangles
		)

		_mesh_instance.set_surface_override_material(
			0,
			final_material
		)


func _physics_process(delta: float) -> void:
	if _id < 0:
		return

	if play_mode == PlayMode.PAUSED:
		return

	if play_mode == PlayMode.FRAME_ADVANCE:
		_update_collision_position_offset()
		_tick()
		if not is_inside_tree() or _id < 0:
			return
		_update_non_lerped_members_from_mario_state()

		play_mode = PlayMode.PAUSED
		_physics_time_since_last_tick = 0.0

		return

	_physics_time_since_last_tick += delta

	# Apply changes made to the rider offset to LibSM64 before its next sim tick.
	_update_collision_position_offset()

	while _physics_time_since_last_tick >= LibSM64.tick_delta_time:
		_tick()
		if not is_inside_tree() or _id < 0:
			return

		_physics_time_since_last_tick -= LibSM64.tick_delta_time

		_update_non_lerped_members_from_mario_state()


func _set_visual_position_from_state(position: Vector3) -> void:
	global_position = position + collision_position_offset
	_last_collision_position_offset = collision_position_offset


func _update_collision_position_offset() -> void:
	if collision_position_offset == _last_collision_position_offset:
		return
	if _id < 0 or _mario_interpolator.mario_state_current == null:
		return
	var previous_offset: Vector3 = _last_collision_position_offset
	var raw_position: Vector3 = _mario_interpolator.mario_state_current.position
	var adjusted_position: Vector3 = raw_position + previous_offset - collision_position_offset
	LibSM64.set_mario_position(_id, adjusted_position)
	_mario_interpolator.mario_state_current.position = adjusted_position
	_mario_interpolator.mario_state_previous.position = adjusted_position
	global_position = raw_position + previous_offset
	_last_collision_position_offset = collision_position_offset


func pause_game() -> void:
	if _id < 0:
		return

	_update_collision_position_offset()
	_mario_interpolator.mario_state_previous = (
		_mario_interpolator.mario_state_current
	)

	_mario_interpolator.array_mesh_triangles_previous = (
		_mario_interpolator.array_mesh_triangles_current
	)

	_set_visual_position_from_state(_mario_interpolator.mario_state_current.position)
	_face_angle = _mario_interpolator.mario_state_current.face_angle

	_physics_time_since_last_tick = 0.0
	play_mode = PlayMode.PAUSED

	reset_interpolation()


func resume_game() -> void:
	if _id < 0:
		return

	_update_collision_position_offset()
	_mario_interpolator.mario_state_previous = (
		_mario_interpolator.mario_state_current
	)

	_mario_interpolator.array_mesh_triangles_previous = (
		_mario_interpolator.array_mesh_triangles_current
	)

	_set_visual_position_from_state(_mario_interpolator.mario_state_current.position)
	_face_angle = _mario_interpolator.mario_state_current.face_angle

	_physics_time_since_last_tick = 0.0
	play_mode = PlayMode.NORMAL

	reset_interpolation()


func advance_one_frame() -> void:
	if _id < 0:
		return

	_update_collision_position_offset()
	if play_mode == PlayMode.PAUSED:
		_mario_interpolator.mario_state_previous = (
			_mario_interpolator.mario_state_current
		)

		_mario_interpolator.array_mesh_triangles_previous = (
			_mario_interpolator.array_mesh_triangles_current
		)

		_set_visual_position_from_state(_mario_interpolator.mario_state_current.position)
		_face_angle = _mario_interpolator.mario_state_current.face_angle

		_physics_time_since_last_tick = 0.0

		reset_interpolation()

		play_mode = PlayMode.FRAME_ADVANCE


func toggle_pause() -> void:
	if play_mode == PlayMode.PAUSED:
		resume_game()
	else:
		pause_game()


func _update_non_lerped_members_from_mario_state() -> void:
	var previous_action := _action
	_set_visual_position_from_state(_mario_interpolator.mario_state_current.position)
	_health = _mario_interpolator.mario_state_current.health
	_action = _mario_interpolator.mario_state_current.action
	_anim_id = _mario_interpolator.mario_state_current.anim_id
	_anim_frame = _mario_interpolator.mario_state_current.anim_frame
	_flags = _mario_interpolator.mario_state_current.flags
	_particle_flags = _mario_interpolator.mario_state_current.particle_flags
	if previous_action in [LibSM64.ACT_DEATH_EXIT, LibSM64.ACT_UNUSED_DEATH_EXIT, LibSM64.ACT_FALLING_DEATH_EXIT, LibSM64.ACT_SPECIAL_DEATH_EXIT] and _action in [LibSM64.ACT_DEATH_EXIT_LAND, LibSM64.ACT_FREEFALL_LAND_STOP, LibSM64.ACT_HARD_BACKWARD_GROUND_KB]:
		remove_lives(1)


func create() -> void:
	_cap_timer_ticks = 0
	_visual_tick = 0
	collision_position_offset = Vector3.ZERO
	_last_collision_position_offset = Vector3.ZERO
	if _id >= 0:
		delete()

	_id = LibSM64.mario_create(global_position)

	if _id < 0:
		return

	if LibSM64.has_method("set_mario_hand_state"):
		LibSM64.call("set_mario_hand_state", _id, hand_state)
	face_angle = global_rotation.y

	_mario_interpolator.mario_state_current = LibSM64MarioState.new()

	_mario_interpolator.mario_state_current.position = global_position
	_mario_interpolator.mario_state_current.face_angle = _face_angle
	_mario_interpolator.mario_state_current.health = FULL_HEALTH

	_mario_interpolator.array_mesh_triangles_current = [
		PackedVector3Array(),
		PackedVector3Array(),
		null,
		PackedColorArray(),
		PackedVector2Array(),
		null,
		null,
		null,
		null,
		null,
		null,
		null
	]

	_mario_interpolator.mario_state_previous = (
		_mario_interpolator.mario_state_current
	)

	_mario_interpolator.array_mesh_triangles_previous = (
		_mario_interpolator.array_mesh_triangles_current
	)

	reset_interpolation()

	_default_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	var saves := get_node_or_null("/root/SaveManager")
	# Running a level directly skips file select, but an existing active slot
	# still contains progress that must be loaded before the HUD renders.
	if saves != null and saves.active_save.is_empty() and saves.file_exists(saves.active_slot):
		saves.select_file(saves.active_slot)
	if saves != null and not saves.active_save.is_empty():
		load_star_count(int(saves.active_save.get("stars", 0)))
	_wing_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	_metal_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	_vanish_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	_metal_wing_material.next_pass.albedo_texture = LibSM64Global.mario_metal_wing_texture
	_metal_wing_vanish_material.next_pass.albedo_texture = LibSM64Global.mario_metal_wing_texture
	_wing_vanish_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	_metal_vanish_material.next_pass.albedo_texture = LibSM64Global.mario_texture
	if not spawn_in_air:
		action = LibSM64.ACT_IDLE
		velocity = Vector3.ZERO
		forward_velocity = 0.0
		var inputs := LibSM64MarioInputs.new()
		inputs.cam_look = Vector2(0, 1)
		var output := LibSM64.mario_tick(_id, inputs)
		_mario_interpolator.mario_state_current = output[0]
		_mario_interpolator.mario_state_previous = output[0]
		_mario_interpolator.array_mesh_triangles_current = output[1]
		_mario_interpolator.array_mesh_triangles_previous = output[1]
		_update_non_lerped_members_from_mario_state()
	var globals := get_node_or_null("/root/CustomGlobals")
	if globals != null:
		globals.apply_scene_entry.call_deferred(self)


func delete() -> void:
	if is_instance_valid(particle_system):
		particle_system.clear()
	if _id < 0:
		return

	LibSM64.mario_delete(_id)

	_id = -1


## Apply contact displacement without resetting Mario's render interpolation.
func push_by(displacement: Vector3) -> void:
	if _id < 0 or _mario_interpolator.mario_state_current == null:
		return
	var position: Vector3 = _mario_interpolator.mario_state_current.position + displacement
	LibSM64.set_mario_position(_id, position)
	_mario_interpolator.mario_state_current.position = position


func teleport(to_global_position: Vector3) -> void:
	if is_instance_valid(particle_system):
		particle_system.clear()
	if _id < 0:
		return

	LibSM64.set_mario_position(_id, to_global_position)

	global_position = to_global_position + collision_position_offset
	_last_collision_position_offset = collision_position_offset

	_mario_interpolator.mario_state_current.position = to_global_position
	_mario_interpolator.mario_state_previous.position = to_global_position

	reset_interpolation()


func set_angle(to_global_rotation: Quaternion) -> void:
	if _id < 0:
		return

	LibSM64.set_mario_angle(_id, to_global_rotation)

	_face_angle = to_global_rotation.get_euler().y

	_mario_interpolator.mario_state_current.face_angle = _face_angle
	_mario_interpolator.mario_state_previous.face_angle = _face_angle

	reset_interpolation()


func face_toward_global_position(target_position: Vector3) -> void:
	if _id < 0:
		return

	var direction: Vector3 = target_position - global_position
	direction.y = 0.0

	if direction.length_squared() <= 0.0001:
		return

	direction = direction.normalized()

	var angle: float = atan2(
		direction.x,
		direction.z
	)

	face_angle = angle


func take_damage(
	damage: int,
	subtype: int,
	source_position: Vector3
) -> void:
	if _id < 0:
		return

	LibSM64.mario_take_damage(
		_id,
		damage,
		subtype,
		source_position
	)


func heal(wedges: int) -> void:
	if _id < 0:
		return

	LibSM64.mario_heal(_id, wedges)

func _is_mario_dead() -> bool:
	return _action in [LibSM64.ACT_DEATH_EXIT, LibSM64.ACT_UNUSED_DEATH_EXIT,
		LibSM64.ACT_FALLING_DEATH_EXIT, LibSM64.ACT_SPECIAL_DEATH_EXIT]

func kill() -> void:
	if _id < 0:
		return

	LibSM64.mario_kill(_id)


## Play a normal cap pickup, including its sounds and putting-on animation.
func interact_cap(cap_flag: LibSM64.MarioFlags, cap_time: float = 0.0, play_music: bool = true) -> void:
	_apply_cap(cap_flag, cap_time, play_music, false)


## Equip a level's starting cap without pickup sounds or a pickup animation.
func set_starting_cap(cap_flag: LibSM64.MarioFlags, cap_time: float = 0.0, play_music: bool = true) -> void:
	_apply_cap(cap_flag, cap_time, play_music, true)


func _apply_cap(
	cap_flag: LibSM64.MarioFlags,
	cap_time: float,
	play_music: bool,
	starting: bool
) -> void:
	if _id < 0:
		return

	# A cap pickup still applies its power and timer while riding; its music
	# must not replace or queue behind the shell track.
	var level_globals := get_tree().get_first_node_in_group("level_globals") as LevelGlobals
	if is_instance_valid(level_globals) and level_globals.shell_riding_music_active:
		play_music = false

	if (cap_flag & LibSM64.MARIO_SPECIAL_CAPS) != 0:
		flags = _flags | LibSM64.MARIO_NORMAL_CAP
		var seconds := cap_time if cap_time > 0.0 else (60.0 if (cap_flag & LibSM64.MARIO_WING_CAP) != 0 else 20.0)
		_cap_timer_ticks = maxi(_cap_timer_ticks, int(round(seconds / LibSM64.tick_delta_time)))

	if starting:
		LibSM64.mario_set_starting_cap(_id, cap_flag, cap_time, play_music)
	else:
		LibSM64.mario_interact_cap(_id, cap_flag, cap_time, play_music)


func extend_cap(cap_time: float) -> void:
	if _id < 0:
		return

	_cap_timer_ticks += int(round(cap_time / LibSM64.tick_delta_time))
	LibSM64.mario_extend_cap(_id, cap_time)


func reset_interpolation() -> void:
	_reset_interpolation_next_tick = true


func _make_mario_inputs() -> LibSM64MarioInputs:
	var mario_inputs: LibSM64MarioInputs = LibSM64MarioInputs.new()

	mario_inputs.stick = Input.get_vector(
		mario_inputs_stick_left,
		mario_inputs_stick_right,
		mario_inputs_stick_up,
		mario_inputs_stick_down
	)

	var look_direction: Vector3 = camera.global_transform.basis.z

	mario_inputs.cam_look = Vector2(
		look_direction.x,
		look_direction.z
	)

	mario_inputs.button_a = Input.is_action_pressed(
		mario_inputs_button_a
	)

	mario_inputs.button_b = Input.is_action_pressed(
		mario_inputs_button_b
	)

	mario_inputs.button_z = Input.is_action_pressed(
		mario_inputs_button_z
	)

	return mario_inputs


func _tick() -> void:
	if _id < 0 or not is_inside_tree():
		return
	# yoshi.inc.c enables the native special triple jump for this game session.
	if CustomGlobals.get_meta("special_triple_jump",false) and action == LibSM64.ACT_TRIPLE_JUMP:
		action = LibSM64.ACT_SPECIAL_TRIPLE_JUMP

	var mario_inputs: LibSM64MarioInputs = _make_mario_inputs()

	_mario_interpolator.mario_state_previous = (
		_mario_interpolator.mario_state_current
	)

	_mario_interpolator.array_mesh_triangles_previous = (
		_mario_interpolator.array_mesh_triangles_current
	)

	var mario_tick_output: Array
	if is_instance_valid(external_motion_controller):
		mario_tick_output = external_motion_controller.tick_mario(mario_inputs)
	else:
		mario_tick_output = LibSM64.mario_tick(_id, mario_inputs)

	_mario_interpolator.mario_state_current = mario_tick_output[0]
	_visual_tick += 1
	_advance_cap_timer(mario_tick_output[0].flags, mario_tick_output[0].action)
	var level_globals := get_tree().get_first_node_in_group("level_globals") as LevelGlobals
	if is_instance_valid(level_globals) and not _collecting_star:
		level_globals.update_cap_music(_cap_timer_ticks, mario_tick_output[0].flags)
	_mario_interpolator.array_mesh_triangles_current = mario_tick_output[1]

	# Hand meshes have different topology. Keep the new pose for both
	# endpoints, but preserve movement between their world-space positions.
	if _hand_pose_changed:
		var previous_mesh: Array = _mario_interpolator.array_mesh_triangles_current.duplicate()
		var vertices: PackedVector3Array = previous_mesh[Mesh.ARRAY_VERTEX].duplicate()
		var offset: Vector3 = _mario_interpolator.mario_state_previous.position - _mario_interpolator.mario_state_current.position
		for i in vertices.size():
			vertices[i] += offset
		previous_mesh[Mesh.ARRAY_VERTEX] = vertices
		_mario_interpolator.array_mesh_triangles_previous = previous_mesh
		_hand_pose_changed = false

	if _reset_interpolation_next_tick:
		_mario_interpolator.mario_state_previous = (
			_mario_interpolator.mario_state_current
		)

		_mario_interpolator.array_mesh_triangles_previous = (
			_mario_interpolator.array_mesh_triangles_current
		)

		_reset_interpolation_next_tick = false

	if is_instance_valid(particle_system):
		var particle_state := _mario_interpolator.mario_state_current
		particle_system.tick(particle_state.particle_flags, particle_state.position + collision_position_offset, particle_state.face_angle - PI / 2.0)
	simulation_tick_completed.emit()
	if not is_inside_tree() or _id < 0:
		return
	var globals := get_node_or_null("/root/CustomGlobals")
	if globals == null:
		return
	globals.poll_native_warp(self)
	if not is_inside_tree() or _id < 0:
		return
	if _mario_interpolator.mario_state_current.action == LibSM64.ACT_EXIT_LAND_SAVE_DIALOG:
		globals.finish_course_star_exit(self)


var _was_airborne: bool = false


func _is_mario_airborne() -> bool:
	match _action:
		LibSM64.ACT_JUMP:
			return true
		LibSM64.ACT_DOUBLE_JUMP:
			return true
		LibSM64.ACT_TRIPLE_JUMP:
			return true
		LibSM64.ACT_BACKFLIP:
			return true
		LibSM64.ACT_STEEP_JUMP:
			return true
		LibSM64.ACT_WALL_KICK_AIR:
			return true
		LibSM64.ACT_SIDE_FLIP:
			return true
		LibSM64.ACT_LONG_JUMP:
			return true
		LibSM64.ACT_WATER_JUMP:
			return true
		LibSM64.ACT_DIVE:
			return true
		LibSM64.ACT_FREEFALL:
			return true
		LibSM64.ACT_TOP_OF_POLE_JUMP:
			return true
		LibSM64.ACT_BUTT_SLIDE_AIR:
			return true
		LibSM64.ACT_FLYING_TRIPLE_JUMP:
			return true
		LibSM64.ACT_SHOT_FROM_CANNON:
			return true
		LibSM64.ACT_FLYING:
			return true
		LibSM64.ACT_RIDING_SHELL_JUMP:
			return true
		LibSM64.ACT_RIDING_SHELL_FALL:
			return true
		LibSM64.ACT_VERTICAL_WIND:
			return true
		LibSM64.ACT_HOLD_JUMP:
			return true
		LibSM64.ACT_HOLD_FREEFALL:
			return true
		LibSM64.ACT_HOLD_BUTT_SLIDE_AIR:
			return true
		LibSM64.ACT_HOLD_WATER_JUMP:
			return true
		LibSM64.ACT_TWIRLING:
			return true
		LibSM64.ACT_FORWARD_ROLLOUT:
			return true
		LibSM64.ACT_AIR_HIT_WALL:
			return true
		LibSM64.ACT_GROUND_POUND:
			return true
		LibSM64.ACT_SLIDE_KICK:
			return true
		LibSM64.ACT_AIR_THROW:
			return true
		LibSM64.ACT_JUMP_KICK:
			return true
		LibSM64.ACT_BACKWARD_ROLLOUT:
			return true
		LibSM64.ACT_CRAZY_BOX_BOUNCE:
			return true
		LibSM64.ACT_SPECIAL_TRIPLE_JUMP:
			return true
		LibSM64.ACT_BACKWARD_AIR_KB:
			return true
		LibSM64.ACT_FORWARD_AIR_KB:
			return true
		LibSM64.ACT_HARD_FORWARD_AIR_KB:
			return true
		LibSM64.ACT_HARD_BACKWARD_AIR_KB:
			return true
		LibSM64.ACT_BURNING_JUMP:
			return true
		LibSM64.ACT_BURNING_FALL:
			return true
		LibSM64.ACT_SOFT_BONK:
			return true
		LibSM64.ACT_LAVA_BOOST:
			return true
		LibSM64.ACT_GETTING_BLOWN:
			return true
		LibSM64.ACT_THROWN_FORWARD:
			return true
		LibSM64.ACT_THROWN_BACKWARD:
			return true

	return false


## Start native star actions. The collectible owns its visual and scene exit.
func collect_star(no_exit := false, course := 0, star := 1) -> bool:
	if _id < 0 or _collecting_star:
		return false
	if not LibSM64.mario_collect_star(_id, no_exit, course, star):
		return false
	_collecting_star = true
	hand_state = -1
	return true


func load_star_count(count: int) -> void:
	stars_collected = clampi(count, 0, 999)
	stars_loaded.emit()
	stars_changed.emit()


func _get_power_star(star_id: int, coin_score := -1) -> void:
	var saves := get_node_or_null("/root/SaveManager")
	var globals := get_node_or_null("/root/CustomGlobals")
	if saves == null or globals == null:
		# The addon also runs in projects without this game's save autoloads.
		stars_collected += 1
		stars_changed.emit()
		return
	if coin_score < 0:
		coin_score = get_save_coin_count()
	if not saves.stage_star_collected(saves.active_slot, globals.course_number, star_id, coin_score):
		push_error("Could not save collected star to File " + saves.active_slot.to_upper())
		return
	stars_collected = int(saves.active_save.get("stars", 0))
	stars_changed.emit()


func is_collecting_star() -> bool:
	return _collecting_star


static func _to_action_name(action: int) -> StringName:
	match action:
		LibSM64.ACT_IDLE:
			return &"ACT_IDLE"
		LibSM64.ACT_START_SLEEPING:
			return &"ACT_START_SLEEPING"
		LibSM64.ACT_SLEEPING:
			return &"ACT_SLEEPING"
		LibSM64.ACT_WAKING_UP:
			return &"ACT_WAKING_UP"
		LibSM64.ACT_PANTING:
			return &"ACT_PANTING"
		LibSM64.ACT_HOLD_PANTING_UNUSED:
			return &"ACT_HOLD_PANTING_UNUSED"
		LibSM64.ACT_HOLD_IDLE:
			return &"ACT_HOLD_IDLE"
		LibSM64.ACT_HOLD_HEAVY_IDLE:
			return &"ACT_HOLD_HEAVY_IDLE"
		LibSM64.ACT_STANDING_AGAINST_WALL:
			return &"ACT_STANDING_AGAINST_WALL"
		LibSM64.ACT_COUGHING:
			return &"ACT_COUGHING"
		LibSM64.ACT_SHIVERING:
			return &"ACT_SHIVERING"
		LibSM64.ACT_IN_QUICKSAND:
			return &"ACT_IN_QUICKSAND"
		LibSM64.ACT_UNKNOWN_0002020E:
			return &"ACT_UNKNOWN_0002020E"
		LibSM64.ACT_CROUCHING:
			return &"ACT_CROUCHING"
		LibSM64.ACT_START_CROUCHING:
			return &"ACT_START_CROUCHING"
		LibSM64.ACT_STOP_CROUCHING:
			return &"ACT_STOP_CROUCHING"
		LibSM64.ACT_START_CRAWLING:
			return &"ACT_START_CRAWLING"
		LibSM64.ACT_STOP_CRAWLING:
			return &"ACT_STOP_CRAWLING"
		LibSM64.ACT_SLIDE_KICK_SLIDE_STOP:
			return &"ACT_SLIDE_KICK_SLIDE_STOP"
		LibSM64.ACT_SHOCKWAVE_BOUNCE:
			return &"ACT_SHOCKWAVE_BOUNCE"
		LibSM64.ACT_FIRST_PERSON:
			return &"ACT_FIRST_PERSON"
		LibSM64.ACT_BACKFLIP_LAND_STOP:
			return &"ACT_BACKFLIP_LAND_STOP"
		LibSM64.ACT_JUMP_LAND_STOP:
			return &"ACT_JUMP_LAND_STOP"
		LibSM64.ACT_DOUBLE_JUMP_LAND_STOP:
			return &"ACT_DOUBLE_JUMP_LAND_STOP"
		LibSM64.ACT_FREEFALL_LAND_STOP:
			return &"ACT_FREEFALL_LAND_STOP"
		LibSM64.ACT_SIDE_FLIP_LAND_STOP:
			return &"ACT_SIDE_FLIP_LAND_STOP"
		LibSM64.ACT_HOLD_JUMP_LAND_STOP:
			return &"ACT_HOLD_JUMP_LAND_STOP"
		LibSM64.ACT_HOLD_FREEFALL_LAND_STOP:
			return &"ACT_HOLD_FREEFALL_LAND_STOP"
		LibSM64.ACT_AIR_THROW_LAND:
			return &"ACT_AIR_THROW_LAND"
		LibSM64.ACT_TWIRL_LAND:
			return &"ACT_TWIRL_LAND"
		LibSM64.ACT_LAVA_BOOST_LAND:
			return &"ACT_LAVA_BOOST_LAND"
		LibSM64.ACT_TRIPLE_JUMP_LAND_STOP:
			return &"ACT_TRIPLE_JUMP_LAND_STOP"
		LibSM64.ACT_LONG_JUMP_LAND_STOP:
			return &"ACT_LONG_JUMP_LAND_STOP"
		LibSM64.ACT_GROUND_POUND_LAND:
			return &"ACT_GROUND_POUND_LAND"
		LibSM64.ACT_BRAKING_STOP:
			return &"ACT_BRAKING_STOP"
		LibSM64.ACT_BUTT_SLIDE_STOP:
			return &"ACT_BUTT_SLIDE_STOP"
		LibSM64.ACT_HOLD_BUTT_SLIDE_STOP:
			return &"ACT_HOLD_BUTT_SLIDE_STOP"
		LibSM64.ACT_WALKING:
			return &"ACT_WALKING"
		LibSM64.ACT_HOLD_WALKING:
			return &"ACT_HOLD_WALKING"
		LibSM64.ACT_TURNING_AROUND:
			return &"ACT_TURNING_AROUND"
		LibSM64.ACT_FINISH_TURNING_AROUND:
			return &"ACT_FINISH_TURNING_AROUND"
		LibSM64.ACT_BRAKING:
			return &"ACT_BRAKING"
		LibSM64.ACT_RIDING_SHELL_GROUND:
			return &"ACT_RIDING_SHELL_GROUND"
		LibSM64.ACT_HOLD_HEAVY_WALKING:
			return &"ACT_HOLD_HEAVY_WALKING"
		LibSM64.ACT_CRAWLING:
			return &"ACT_CRAWLING"
		LibSM64.ACT_BURNING_GROUND:
			return &"ACT_BURNING_GROUND"
		LibSM64.ACT_DECELERATING:
			return &"ACT_DECELERATING"
		LibSM64.ACT_HOLD_DECELERATING:
			return &"ACT_HOLD_DECELERATING"
		LibSM64.ACT_BEGIN_SLIDING:
			return &"ACT_BEGIN_SLIDING"
		LibSM64.ACT_HOLD_BEGIN_SLIDING:
			return &"ACT_HOLD_BEGIN_SLIDING"
		LibSM64.ACT_BUTT_SLIDE:
			return &"ACT_BUTT_SLIDE"
		LibSM64.ACT_STOMACH_SLIDE:
			return &"ACT_STOMACH_SLIDE"
		LibSM64.ACT_HOLD_BUTT_SLIDE:
			return &"ACT_HOLD_BUTT_SLIDE"
		LibSM64.ACT_HOLD_STOMACH_SLIDE:
			return &"ACT_HOLD_STOMACH_SLIDE"
		LibSM64.ACT_DIVE_SLIDE:
			return &"ACT_DIVE_SLIDE"
		LibSM64.ACT_MOVE_PUNCHING:
			return &"ACT_MOVE_PUNCHING"
		LibSM64.ACT_CROUCH_SLIDE:
			return &"ACT_CROUCH_SLIDE"
		LibSM64.ACT_SLIDE_KICK_SLIDE:
			return &"ACT_SLIDE_KICK_SLIDE"
		LibSM64.ACT_HARD_BACKWARD_GROUND_KB:
			return &"ACT_HARD_BACKWARD_GROUND_KB"
		LibSM64.ACT_HARD_FORWARD_GROUND_KB:
			return &"ACT_HARD_FORWARD_GROUND_KB"
		LibSM64.ACT_BACKWARD_GROUND_KB:
			return &"ACT_BACKWARD_GROUND_KB"
		LibSM64.ACT_FORWARD_GROUND_KB:
			return &"ACT_FORWARD_GROUND_KB"
		LibSM64.ACT_SOFT_BACKWARD_GROUND_KB:
			return &"ACT_SOFT_BACKWARD_GROUND_KB"
		LibSM64.ACT_SOFT_FORWARD_GROUND_KB:
			return &"ACT_SOFT_FORWARD_GROUND_KB"
		LibSM64.ACT_GROUND_BONK:
			return &"ACT_GROUND_BONK"
		LibSM64.ACT_DEATH_EXIT_LAND:
			return &"ACT_DEATH_EXIT_LAND"
		LibSM64.ACT_JUMP_LAND:
			return &"ACT_JUMP_LAND"
		LibSM64.ACT_FREEFALL_LAND:
			return &"ACT_FREEFALL_LAND"
		LibSM64.ACT_DOUBLE_JUMP_LAND:
			return &"ACT_DOUBLE_JUMP_LAND"
		LibSM64.ACT_SIDE_FLIP_LAND:
			return &"ACT_SIDE_FLIP_LAND"
		LibSM64.ACT_HOLD_JUMP_LAND:
			return &"ACT_HOLD_JUMP_LAND"
		LibSM64.ACT_HOLD_FREEFALL_LAND:
			return &"ACT_HOLD_FREEFALL_LAND"
		LibSM64.ACT_QUICKSAND_JUMP_LAND:
			return &"ACT_QUICKSAND_JUMP_LAND"
		LibSM64.ACT_HOLD_QUICKSAND_JUMP_LAND:
			return &"ACT_HOLD_QUICKSAND_JUMP_LAND"
		LibSM64.ACT_TRIPLE_JUMP_LAND:
			return &"ACT_TRIPLE_JUMP_LAND"
		LibSM64.ACT_LONG_JUMP_LAND:
			return &"ACT_LONG_JUMP_LAND"
		LibSM64.ACT_BACKFLIP_LAND:
			return &"ACT_BACKFLIP_LAND"
		LibSM64.ACT_JUMP:
			return &"ACT_JUMP"
		LibSM64.ACT_DOUBLE_JUMP:
			return &"ACT_DOUBLE_JUMP"
		LibSM64.ACT_TRIPLE_JUMP:
			return &"ACT_TRIPLE_JUMP"
		LibSM64.ACT_BACKFLIP:
			return &"ACT_BACKFLIP"
		LibSM64.ACT_STEEP_JUMP:
			return &"ACT_STEEP_JUMP"
		LibSM64.ACT_WALL_KICK_AIR:
			return &"ACT_WALL_KICK_AIR"
		LibSM64.ACT_SIDE_FLIP:
			return &"ACT_SIDE_FLIP"
		LibSM64.ACT_LONG_JUMP:
			return &"ACT_LONG_JUMP"
		LibSM64.ACT_WATER_JUMP:
			return &"ACT_WATER_JUMP"
		LibSM64.ACT_DIVE:
			return &"ACT_DIVE"
		LibSM64.ACT_FREEFALL:
			return &"ACT_FREEFALL"
		LibSM64.ACT_TOP_OF_POLE_JUMP:
			return &"ACT_TOP_OF_POLE_JUMP"
		LibSM64.ACT_BUTT_SLIDE_AIR:
			return &"ACT_BUTT_SLIDE_AIR"
		LibSM64.ACT_FLYING_TRIPLE_JUMP:
			return &"ACT_FLYING_TRIPLE_JUMP"
		LibSM64.ACT_SHOT_FROM_CANNON:
			return &"ACT_SHOT_FROM_CANNON"
		LibSM64.ACT_FLYING:
			return &"ACT_FLYING"
		LibSM64.ACT_RIDING_SHELL_JUMP:
			return &"ACT_RIDING_SHELL_JUMP"
		LibSM64.ACT_RIDING_SHELL_FALL:
			return &"ACT_RIDING_SHELL_FALL"
		LibSM64.ACT_VERTICAL_WIND:
			return &"ACT_VERTICAL_WIND"
		LibSM64.ACT_HOLD_JUMP:
			return &"ACT_HOLD_JUMP"
		LibSM64.ACT_HOLD_FREEFALL:
			return &"ACT_HOLD_FREEFALL"
		LibSM64.ACT_HOLD_BUTT_SLIDE_AIR:
			return &"ACT_HOLD_BUTT_SLIDE_AIR"
		LibSM64.ACT_HOLD_WATER_JUMP:
			return &"ACT_HOLD_WATER_JUMP"
		LibSM64.ACT_TWIRLING:
			return &"ACT_TWIRLING"
		LibSM64.ACT_FORWARD_ROLLOUT:
			return &"ACT_FORWARD_ROLLOUT"
		LibSM64.ACT_AIR_HIT_WALL:
			return &"ACT_AIR_HIT_WALL"
		LibSM64.ACT_RIDING_HOOT:
			return &"ACT_RIDING_HOOT"
		LibSM64.ACT_GROUND_POUND:
			return &"ACT_GROUND_POUND"
		LibSM64.ACT_SLIDE_KICK:
			return &"ACT_SLIDE_KICK"
		LibSM64.ACT_AIR_THROW:
			return &"ACT_AIR_THROW"
		LibSM64.ACT_JUMP_KICK:
			return &"ACT_JUMP_KICK"
		LibSM64.ACT_BACKWARD_ROLLOUT:
			return &"ACT_BACKWARD_ROLLOUT"
		LibSM64.ACT_CRAZY_BOX_BOUNCE:
			return &"ACT_CRAZY_BOX_BOUNCE"
		LibSM64.ACT_SPECIAL_TRIPLE_JUMP:
			return &"ACT_SPECIAL_TRIPLE_JUMP"
		LibSM64.ACT_BACKWARD_AIR_KB:
			return &"ACT_BACKWARD_AIR_KB"
		LibSM64.ACT_FORWARD_AIR_KB:
			return &"ACT_FORWARD_AIR_KB"
		LibSM64.ACT_HARD_FORWARD_AIR_KB:
			return &"ACT_HARD_FORWARD_AIR_KB"
		LibSM64.ACT_HARD_BACKWARD_AIR_KB:
			return &"ACT_HARD_BACKWARD_AIR_KB"
		LibSM64.ACT_BURNING_JUMP:
			return &"ACT_BURNING_JUMP"
		LibSM64.ACT_BURNING_FALL:
			return &"ACT_BURNING_FALL"
		LibSM64.ACT_SOFT_BONK:
			return &"ACT_SOFT_BONK"
		LibSM64.ACT_LAVA_BOOST:
			return &"ACT_LAVA_BOOST"
		LibSM64.ACT_GETTING_BLOWN:
			return &"ACT_GETTING_BLOWN"
		LibSM64.ACT_THROWN_FORWARD:
			return &"ACT_THROWN_FORWARD"
		LibSM64.ACT_THROWN_BACKWARD:
			return &"ACT_THROWN_BACKWARD"
		LibSM64.ACT_WATER_IDLE:
			return &"ACT_WATER_IDLE"
		LibSM64.ACT_HOLD_WATER_IDLE:
			return &"ACT_HOLD_WATER_IDLE"
		LibSM64.ACT_WATER_ACTION_END:
			return &"ACT_WATER_ACTION_END"
		LibSM64.ACT_HOLD_WATER_ACTION_END:
			return &"ACT_HOLD_WATER_ACTION_END"
		LibSM64.ACT_DROWNING:
			return &"ACT_DROWNING"
		LibSM64.ACT_BACKWARD_WATER_KB:
			return &"ACT_BACKWARD_WATER_KB"
		LibSM64.ACT_FORWARD_WATER_KB:
			return &"ACT_FORWARD_WATER_KB"
		LibSM64.ACT_WATER_DEATH:
			return &"ACT_WATER_DEATH"
		LibSM64.ACT_WATER_SHOCKED:
			return &"ACT_WATER_SHOCKED"
		LibSM64.ACT_BREASTSTROKE:
			return &"ACT_BREASTSTROKE"
		LibSM64.ACT_SWIMMING_END:
			return &"ACT_SWIMMING_END"
		LibSM64.ACT_FLUTTER_KICK:
			return &"ACT_FLUTTER_KICK"
		LibSM64.ACT_HOLD_BREASTSTROKE:
			return &"ACT_HOLD_BREASTSTROKE"
		LibSM64.ACT_HOLD_SWIMMING_END:
			return &"ACT_HOLD_SWIMMING_END"
		LibSM64.ACT_HOLD_FLUTTER_KICK:
			return &"ACT_HOLD_FLUTTER_KICK"
		LibSM64.ACT_WATER_SHELL_SWIMMING:
			return &"ACT_WATER_SHELL_SWIMMING"
		LibSM64.ACT_WATER_THROW:
			return &"ACT_WATER_THROW"
		LibSM64.ACT_WATER_PUNCH:
			return &"ACT_WATER_PUNCH"
		LibSM64.ACT_WATER_PLUNGE:
			return &"ACT_WATER_PLUNGE"
		LibSM64.ACT_CAUGHT_IN_WHIRLPOOL:
			return &"ACT_CAUGHT_IN_WHIRLPOOL"
		LibSM64.ACT_METAL_WATER_STANDING:
			return &"ACT_METAL_WATER_STANDING"
		LibSM64.ACT_HOLD_METAL_WATER_STANDING:
			return &"ACT_HOLD_METAL_WATER_STANDING"
		LibSM64.ACT_METAL_WATER_WALKING:
			return &"ACT_METAL_WATER_WALKING"
		LibSM64.ACT_HOLD_METAL_WATER_WALKING:
			return &"ACT_HOLD_METAL_WATER_WALKING"
		LibSM64.ACT_METAL_WATER_FALLING:
			return &"ACT_METAL_WATER_FALLING"
		LibSM64.ACT_HOLD_METAL_WATER_FALLING:
			return &"ACT_HOLD_METAL_WATER_FALLING"
		LibSM64.ACT_METAL_WATER_FALL_LAND:
			return &"ACT_METAL_WATER_FALL_LAND"
		LibSM64.ACT_HOLD_METAL_WATER_FALL_LAND:
			return &"ACT_HOLD_METAL_WATER_FALL_LAND"
		LibSM64.ACT_METAL_WATER_JUMP:
			return &"ACT_METAL_WATER_JUMP"
		LibSM64.ACT_HOLD_METAL_WATER_JUMP:
			return &"ACT_HOLD_METAL_WATER_JUMP"
		LibSM64.ACT_METAL_WATER_JUMP_LAND:
			return &"ACT_METAL_WATER_JUMP_LAND"
		LibSM64.ACT_HOLD_METAL_WATER_JUMP_LAND:
			return &"ACT_HOLD_METAL_WATER_JUMP_LAND"
		LibSM64.ACT_DISAPPEARED:
			return &"ACT_DISAPPEARED"
		LibSM64.ACT_INTRO_CUTSCENE:
			return &"ACT_INTRO_CUTSCENE"
		LibSM64.ACT_STAR_DANCE_EXIT:
			return &"ACT_STAR_DANCE_EXIT"
		LibSM64.ACT_STAR_DANCE_WATER:
			return &"ACT_STAR_DANCE_WATER"
		LibSM64.ACT_FALL_AFTER_STAR_GRAB:
			return &"ACT_FALL_AFTER_STAR_GRAB"
		LibSM64.ACT_READING_AUTOMATIC_DIALOG:
			return &"ACT_READING_AUTOMATIC_DIALOG"
		LibSM64.ACT_READING_NPC_DIALOG:
			return &"ACT_READING_NPC_DIALOG"
		LibSM64.ACT_STAR_DANCE_NO_EXIT:
			return &"ACT_STAR_DANCE_NO_EXIT"
		LibSM64.ACT_READING_SIGN:
			return &"ACT_READING_SIGN"
		LibSM64.ACT_JUMBO_STAR_CUTSCENE:
			return &"ACT_JUMBO_STAR_CUTSCENE"
		LibSM64.ACT_WAITING_FOR_DIALOG:
			return &"ACT_WAITING_FOR_DIALOG"
		LibSM64.ACT_DEBUG_FREE_MOVE:
			return &"ACT_DEBUG_FREE_MOVE"
		LibSM64.ACT_STANDING_DEATH:
			return &"ACT_STANDING_DEATH"
		LibSM64.ACT_QUICKSAND_DEATH:
			return &"ACT_QUICKSAND_DEATH"
		LibSM64.ACT_ELECTROCUTION:
			return &"ACT_ELECTROCUTION"
		LibSM64.ACT_SUFFOCATION:
			return &"ACT_SUFFOCATION"
		LibSM64.ACT_DEATH_ON_STOMACH:
			return &"ACT_DEATH_ON_STOMACH"
		LibSM64.ACT_DEATH_ON_BACK:
			return &"ACT_DEATH_ON_BACK"
		LibSM64.ACT_EATEN_BY_BUBBA:
			return &"ACT_EATEN_BY_BUBBA"
		LibSM64.ACT_END_PEACH_CUTSCENE:
			return &"ACT_END_PEACH_CUTSCENE"
		LibSM64.ACT_CREDITS_CUTSCENE:
			return &"ACT_CREDITS_CUTSCENE"
		LibSM64.ACT_END_WAVING_CUTSCENE:
			return &"ACT_END_WAVING_CUTSCENE"
		LibSM64.ACT_PULLING_DOOR:
			return &"ACT_PULLING_DOOR"
		LibSM64.ACT_PUSHING_DOOR:
			return &"ACT_PUSHING_DOOR"
		LibSM64.ACT_WARP_DOOR_SPAWN:
			return &"ACT_WARP_DOOR_SPAWN"
		LibSM64.ACT_EMERGE_FROM_PIPE:
			return &"ACT_EMERGE_FROM_PIPE"
		LibSM64.ACT_SPAWN_SPIN_AIRBORNE:
			return &"ACT_SPAWN_SPIN_AIRBORNE"
		LibSM64.ACT_SPAWN_SPIN_LANDING:
			return &"ACT_SPAWN_SPIN_LANDING"
		LibSM64.ACT_EXIT_AIRBORNE:
			return &"ACT_EXIT_AIRBORNE"
		LibSM64.ACT_EXIT_LAND_SAVE_DIALOG:
			return &"ACT_EXIT_LAND_SAVE_DIALOG"
		LibSM64.ACT_DEATH_EXIT:
			return &"ACT_DEATH_EXIT"
		LibSM64.ACT_UNUSED_DEATH_EXIT:
			return &"ACT_UNUSED_DEATH_EXIT"
		LibSM64.ACT_FALLING_DEATH_EXIT:
			return &"ACT_FALLING_DEATH_EXIT"
		LibSM64.ACT_SPECIAL_EXIT_AIRBORNE:
			return &"ACT_SPECIAL_EXIT_AIRBORNE"
		LibSM64.ACT_SPECIAL_DEATH_EXIT:
			return &"ACT_SPECIAL_DEATH_EXIT"
		LibSM64.ACT_FALLING_EXIT_AIRBORNE:
			return &"ACT_FALLING_EXIT_AIRBORNE"
		LibSM64.ACT_UNLOCKING_KEY_DOOR:
			return &"ACT_UNLOCKING_KEY_DOOR"
		LibSM64.ACT_UNLOCKING_STAR_DOOR:
			return &"ACT_UNLOCKING_STAR_DOOR"
		LibSM64.ACT_ENTERING_STAR_DOOR:
			return &"ACT_ENTERING_STAR_DOOR"
		LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE:
			return &"ACT_SPAWN_NO_SPIN_AIRBORNE"
		LibSM64.ACT_SPAWN_NO_SPIN_LANDING:
			return &"ACT_SPAWN_NO_SPIN_LANDING"
		LibSM64.ACT_BBH_ENTER_JUMP:
			return &"ACT_BBH_ENTER_JUMP"
		LibSM64.ACT_BBH_ENTER_SPIN:
			return &"ACT_BBH_ENTER_SPIN"
		LibSM64.ACT_TELEPORT_FADE_OUT:
			return &"ACT_TELEPORT_FADE_OUT"
		LibSM64.ACT_TELEPORT_FADE_IN:
			return &"ACT_TELEPORT_FADE_IN"
		LibSM64.ACT_SHOCKED:
			return &"ACT_SHOCKED"
		LibSM64.ACT_SQUISHED:
			return &"ACT_SQUISHED"
		LibSM64.ACT_HEAD_STUCK_IN_GROUND:
			return &"ACT_HEAD_STUCK_IN_GROUND"
		LibSM64.ACT_BUTT_STUCK_IN_GROUND:
			return &"ACT_BUTT_STUCK_IN_GROUND"
		LibSM64.ACT_FEET_STUCK_IN_GROUND:
			return &"ACT_FEET_STUCK_IN_GROUND"
		LibSM64.ACT_PUTTING_ON_CAP:
			return &"ACT_PUTTING_ON_CAP"
		LibSM64.ACT_HOLDING_POLE:
			return &"ACT_HOLDING_POLE"
		LibSM64.ACT_GRAB_POLE_SLOW:
			return &"ACT_GRAB_POLE_SLOW"
		LibSM64.ACT_GRAB_POLE_FAST:
			return &"ACT_GRAB_POLE_FAST"
		LibSM64.ACT_CLIMBING_POLE:
			return &"ACT_CLIMBING_POLE"
		LibSM64.ACT_TOP_OF_POLE_TRANSITION:
			return &"ACT_TOP_OF_POLE_TRANSITION"
		LibSM64.ACT_TOP_OF_POLE:
			return &"ACT_TOP_OF_POLE"
		LibSM64.ACT_START_HANGING:
			return &"ACT_START_HANGING"
		LibSM64.ACT_HANGING:
			return &"ACT_HANGING"
		LibSM64.ACT_HANG_MOVING:
			return &"ACT_HANG_MOVING"
		LibSM64.ACT_LEDGE_GRAB:
			return &"ACT_LEDGE_GRAB"
		LibSM64.ACT_LEDGE_CLIMB_SLOW_1:
			return &"ACT_LEDGE_CLIMB_SLOW_1"
		LibSM64.ACT_LEDGE_CLIMB_SLOW_2:
			return &"ACT_LEDGE_CLIMB_SLOW_2"
		LibSM64.ACT_LEDGE_CLIMB_DOWN:
			return &"ACT_LEDGE_CLIMB_DOWN"
		LibSM64.ACT_LEDGE_CLIMB_FAST:
			return &"ACT_LEDGE_CLIMB_FAST"
		LibSM64.ACT_GRABBED:
			return &"ACT_GRABBED"
		LibSM64.ACT_IN_CANNON:
			return &"ACT_IN_CANNON"
		LibSM64.ACT_TORNADO_TWIRLING:
			return &"ACT_TORNADO_TWIRLING"
		LibSM64.ACT_PUNCHING:
			return &"ACT_PUNCHING"
		LibSM64.ACT_PICKING_UP:
			return &"ACT_PICKING_UP"
		LibSM64.ACT_DIVE_PICKING_UP:
			return &"ACT_DIVE_PICKING_UP"
		LibSM64.ACT_STOMACH_SLIDE_STOP:
			return &"ACT_STOMACH_SLIDE_STOP"
		LibSM64.ACT_PLACING_DOWN:
			return &"ACT_PLACING_DOWN"
		LibSM64.ACT_THROWING:
			return &"ACT_THROWING"
		LibSM64.ACT_HEAVY_THROW:
			return &"ACT_HEAVY_THROW"
		LibSM64.ACT_PICKING_UP_BOWSER:
			return &"ACT_PICKING_UP_BOWSER"
		LibSM64.ACT_HOLDING_BOWSER:
			return &"ACT_HOLDING_BOWSER"
		LibSM64.ACT_RELEASING_BOWSER:
			return &"ACT_RELEASING_BOWSER"
		_:
			return &"ACT_UNKNOWN"
