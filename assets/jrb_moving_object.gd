extends Node3D
## JRB behavior adapter for moving geometry from levels/jrb/script.c.

enum Kind { FLOATING_PLATFORM, SLIDING_BOX, FALLING_PILLAR, PILLAR_BASE }
enum PillarState { IDLE, TURNING, FALLING, FINISHED }

@export var kind: Kind = Kind.FLOATING_PLATFORM
@export var mesh_scene: PackedScene
@export var interpolate := true

const VisualHistory = preload("res://assets/sm64_visual_interpolator.gd")
const PILLAR_TRIGGER_RADIUS := 13.0 # SM64's 1300-unit radius at 100 units per meter.
const PILLAR_TURN_TICKS := 11 # The source transitions after oTimer > 10.
const PILLAR_TURN_STEP := TAU * 1024.0 / 65536.0 # 0x400 angle units per SM64 tick.
const PILLAR_FALL_ACCEL_STEP := TAU * 4.0 / 65536.0
const PILLAR_FALL_PITCH_LIMIT := TAU * 0x3900 / 65536.0
const PILLAR_FORWARD_DRIFT := 0.01 # One SM64 unit per tick, converted to meters.
const PILLAR_FALL_DISTANCE := 5.0 # The source advances 500 SM64 units on impact.

var _home := Vector3.ZERO
var _elapsed := 0.0
var _pillar_state := PillarState.IDLE
var _pillar_ticks := 0
var _pitch_acceleration := 0.0
var _pitch_velocity := 0.0
var _pitch := 0.0
var _forward_drift := 0.0
var _move_yaw := 0.0
var _target_yaw := 0.0
var _mario: LibSM64Mario
var _damaged_mario := false
var _model: Node3D
var _visual_pivot: Node3D
var _visual_previous := Transform3D.IDENTITY
var _visual_current := Transform3D.IDENTITY
var _sm64_tick_accumulator := 0.0
var _platform_ticks := 0
var _platform_sink := 0.0
var _platform_velocity := 0.0
var _platform_pitch := 0.0
var _platform_roll := 0.0
var _sliding_phase := 0.0
var _sliding_offset := 0.0
var _sliding_damage_cooldown := 0
var _ship: Node3D


func _ready() -> void:
	_home = position
	if kind == Kind.FALLING_PILLAR:
		process_priority = -10
		PhysicsInterpolationSetting.apply_to(self, false)
		# SM64's falling pillar is a GENACTOR with no collision surface.
		# Its four moving hitboxes cause damage; only the base is solid.
		if mesh_scene != null:
			_visual_pivot = Node3D.new()
			_visual_pivot.name = "InterpolatedPillarVisual"
			_visual_pivot.top_level = true
			add_child(_visual_pivot)
			PhysicsInterpolationSetting.apply_to(_visual_pivot, false)
			_model = mesh_scene.instantiate() as Node3D
			if _model != null:
				_visual_pivot.add_child(_model)
			_visual_current = _pillar_visual_pose()
			_visual_previous = _visual_current
			_visual_pivot.global_transform = _visual_current
	else:
		PhysicsInterpolationSetting.apply_to(self, interpolate)
		if mesh_scene != null:
			_model = mesh_scene.instantiate() as Node3D
			if _model != null:
				add_child(_model)
				var group := &"libsm64_static_surfaces" if kind == Kind.PILLAR_BASE else &"libsm64_surface_objects"
				_add_meshes_to_group(_model, group)
	if kind == Kind.FALLING_PILLAR or kind == Kind.FLOATING_PLATFORM or kind == Kind.SLIDING_BOX:
		var scene := get_tree().current_scene if get_tree().current_scene != null else get_parent()
		_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario


func _add_meshes_to_group(root: Node3D, group: StringName) -> void:
	if root is MeshInstance3D:
		root.add_to_group(group)
	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		mesh.add_to_group(group)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	match kind:
		Kind.FLOATING_PLATFORM:
			_sm64_tick_accumulator += delta
			while _sm64_tick_accumulator + 0.0000001 >= LibSM64.tick_delta_time:
				_sm64_tick_accumulator -= LibSM64.tick_delta_time
				_update_floating_platform_tick()
		Kind.SLIDING_BOX:
			_sm64_tick_accumulator += delta
			while _sm64_tick_accumulator + 0.0000001 >= LibSM64.tick_delta_time:
				_sm64_tick_accumulator -= LibSM64.tick_delta_time
				_update_sliding_box_tick()
		Kind.FALLING_PILLAR:
			if not is_instance_valid(_mario) or _mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
				return
			_sm64_tick_accumulator += delta
			while _sm64_tick_accumulator + 0.0000001 >= LibSM64.tick_delta_time:
				_sm64_tick_accumulator -= LibSM64.tick_delta_time
				_visual_previous = _visual_current
				_update_falling_pillar_tick()
				_visual_current = _pillar_visual_pose()


func _update_floating_platform_tick() -> void:
	# floating_platform.inc.c: the platform follows the water, rocks under
	# Mario's weight, then rises when he leaves it.
	var water := _home.y
	var level := get_tree().current_scene
	if level != null and level.has_method("water_level_at"):
		water = float(level.water_level_at(global_position))
	var home_y := maxf(water + 0.64, _home.y)
	var rider := false
	var offset := Vector3.ZERO
	if is_instance_valid(_mario) and _mario.id >= 0:
		offset = _mario.global_position - global_position
		var local := Basis(Vector3.UP, -rotation.y) * offset
		rider = absf(local.x) < 2.55 and absf(local.z) < 6.4 and absf(offset.y) < 1.8 and _mario.global_position.y >= global_position.y
	if rider:
		var local_offset := Basis(Vector3.UP, -rotation.y) * offset
		_platform_pitch = local_offset.z * 0.02
		_platform_roll = -local_offset.x * 0.02
		_platform_velocity = maxf(_platform_velocity - 0.01, 0.0)
		_platform_sink = minf(_platform_sink + _platform_velocity, 0.9)
	else:
		_platform_pitch *= 0.5
		_platform_roll *= 0.5
		_platform_sink = maxf(_platform_sink - 0.05, 0.0)
		_platform_velocity = 0.1
	position.y = home_y - 0.64 - _platform_sink + sin(float(_platform_ticks) * TAU / 32.0) * 0.1
	rotation = Vector3(_platform_pitch, rotation.y, _platform_roll)
	_platform_ticks = (_platform_ticks + 1) % 32


func _update_sliding_box_tick() -> void:
	if not is_instance_valid(_ship):
		_ship = get_tree().current_scene.find_child("SurfacedShip", true, false) as Node3D if get_tree().current_scene != null else null
	_sliding_offset += sin(_sliding_phase) * 0.2
	_sliding_phase = wrapf(_sliding_phase + TAU * 0x100 / 65536.0, 0.0, TAU)
	if is_instance_valid(_ship):
		var relative := _home - Vector3(48.8, 8.2, 23.75)
		global_position = _ship.global_position + _ship.global_basis * (relative + Vector3(0, 0, _sliding_offset))
		rotation = _ship.rotation
	else:
		position = _home + Vector3(0, 0, _sliding_offset)
	_sliding_damage_cooldown = maxi(0, _sliding_damage_cooldown - 1)
	if _sliding_damage_cooldown == 0 and is_instance_valid(_mario) and _mario.id >= 0:
		var offset := _mario.global_position - global_position
		if Vector2(offset.x, offset.z).length() < 1.3 and absf(offset.y) < 1.5:
			_mario.take_damage(1, 0, global_position)
			_sliding_damage_cooldown = 30


func _process(_delta: float) -> void:
	if kind != Kind.FALLING_PILLAR or _visual_pivot == null or not is_instance_valid(_mario):
		return
	if _mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var alpha := VisualHistory.fraction(_sm64_tick_accumulator, interpolate)
	_visual_pivot.global_transform = VisualHistory.interpolate_pose(_visual_previous, _visual_current, alpha)


func _update_falling_pillar_tick() -> void:
	if _pillar_state == PillarState.IDLE:
		if not is_instance_valid(_mario) or _mario.id < 0:
			return
		if global_position.distance_to(_mario.global_position) >= PILLAR_TRIGGER_RADIUS:
			return
		_forward_drift = PILLAR_FORWARD_DRIFT
		var toward_mario := _mario.global_position - global_position
		_move_yaw = atan2(toward_mario.x, toward_mario.z)
		_pillar_state = PillarState.TURNING
		_pillar_ticks = 0
		LibSM64.play_sound(LibSM64.SOUND_GENERAL_POUND_ROCK, global_position)
		_check_pillar_hitboxes()
	elif _pillar_state == PillarState.TURNING:
		_pillar_ticks += 1
		_advance_pillar_by_yaw(_move_yaw, _forward_drift)
		_forward_drift *= 0.91 # SM64 applies object friction while turning.
		_target_yaw = _get_yaw_toward_mario_front()
		rotation.y = _approach_yaw(rotation.y, _target_yaw, PILLAR_TURN_STEP)
		_check_pillar_hitboxes()
		if _pillar_ticks > PILLAR_TURN_TICKS:
			_pillar_state = PillarState.FALLING
	elif _pillar_state == PillarState.FALLING:
		_advance_pillar_by_yaw(_move_yaw, _forward_drift)
		_forward_drift *= 0.91
		_pitch_acceleration += PILLAR_FALL_ACCEL_STEP
		_pitch_velocity += _pitch_acceleration
		_pitch += _pitch_velocity
		_check_pillar_hitboxes()
		if _pitch > PILLAR_FALL_PITCH_LIMIT:
			position += _fall_direction(rotation.y) * PILLAR_FALL_DISTANCE
			_emit_impact_effects()
			_finish_falling_pillar()


func _get_yaw_toward_mario_front() -> float:
	# In these converted levels Mario's local forward axis is -X.
	var mario_forward := _mario.global_basis * Vector3.LEFT
	mario_forward.y = 0.0
	mario_forward = mario_forward.normalized()
	var target := _mario.global_position + mario_forward * 5.0
	var direction := target - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		return rotation.y
	return atan2(direction.z, -direction.x)


func _fall_direction(yaw: float) -> Vector3:
	# Positive local Z pitch tilts the pillar's +Y axis toward local -X.
	return Vector3.LEFT.rotated(Vector3.UP, yaw)


func _advance_pillar_by_yaw(yaw: float, speed: float) -> void:
	var direction := Vector3(sin(yaw), 0.0, cos(yaw))
	global_position += direction * speed


func _pillar_visual_pose() -> Transform3D:
	var basis := Basis(Vector3.UP, rotation.y) * Basis(Vector3.BACK, _pitch)
	return Transform3D(basis, global_position)


func _check_pillar_hitboxes() -> void:
	if _damaged_mario or not is_instance_valid(_mario) or _mario.id < 0:
		return
	if (int(_mario.action) & (LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE)) != 0:
		return
	var pillar_basis := Basis(Vector3.UP, rotation.y) * Basis(Vector3.BACK, _pitch)
	# SM64 uses a 150-unit radius, a 300-unit height and a 150-unit
	# down-offset for each hitbox. Mario adds a 50-unit radius and a
	# 160-unit height (100 in short-hitbox actions).
	var mario_height := 1.0 if (int(_mario.action) & LibSM64.ACT_FLAG_SHORT_HITBOX) != 0 else 1.6
	for index in 4:
		var hitbox_center := global_position + pillar_basis * Vector3.UP * (float(index) * 4.0 + 3.0)
		var mario_delta := _mario.global_position - hitbox_center
		var horizontal_distance := Vector2(mario_delta.x, mario_delta.z).length()
		if horizontal_distance < 2.0 and _mario.global_position.y < hitbox_center.y + 1.5 and _mario.global_position.y + mario_height > hitbox_center.y - 1.5:
			_damaged_mario = true
			_mario.take_damage(3, 0, hitbox_center)
			return


func _approach_yaw(from: float, to: float, max_step: float) -> float:
	var difference := wrapf(to - from, -PI, PI)
	return from + clampf(difference, -max_step, max_step)


func _emit_impact_effects() -> void:
	var particles := SM64ParticleSystem.ensure_for_node(self)
	# spawn_mist_particles_variable(0, 0, 92): 20 object mist
	# particles with size 92, not 92 Mario pound-mist particles.
	particles.emit_object_mist(global_position, 92.0, 20)
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_BIG_POUND, global_position)


func _finish_falling_pillar() -> void:
	_pillar_state = PillarState.FINISHED
	hide()
	if _visual_pivot != null:
		_visual_pivot.hide()
