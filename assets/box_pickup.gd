extends Node3D
const History = preload("res://assets/sm64_visual_interpolator.gd")

# cap.inc.c / obj_behaviors.c, with Godot queries for the level surfaces.
@export var interpolate := true
var cap := 0
var duration := 20.0
var mario: LibSM64Mario
var _velocity := Vector3.ZERO # SM64 units per native tick
var _forward := Vector3.FORWARD
var _forward_speed := 3.0
var _timer := 0
var _accumulator := 0.0
var _position_sim := Vector3.ZERO
var _yaw := 0.0
var _yaw_units := 0
var _floor_normal := Vector3.UP
var _floor_oriented := false
var _squash_phase := 0
var _squash_active := false
var _squash_y := 1.0
var _previous := Transform3D.IDENTITY
var _current := Transform3D.IDENTITY
var _launched := false
var _visual: Node3D
const STEP := 1.0 / 30.0
const MODEL_SCALE := 0.25 # mario_cap/geo.inc.c: GEO_SCALE(..., 16384)

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)
	if cap != 0:
		var path := "res://models/mario_cap_wing.blend" if cap == LibSM64.MARIO_WING_CAP else ("res://models/mario_metal_cap.blend" if cap == LibSM64.MARIO_METAL_CAP else "res://models/marios_cap.blend")
		if cap == LibSM64.MARIO_VANISH_CAP:
			path = "res://models/marios_cap_vanish.tscn"
		var model: PackedScene = load(path)
		if model != null:
			_visual = model.instantiate() as Node3D
			if cap != LibSM64.MARIO_VANISH_CAP:
				preload("res://assets/cap_logo_material.gd").apply_to(_visual)
			add_child(_visual)
			# Wing/metal exports invert the decomp's Y and Z vertex axes.
			# Restore their upright geometry, rotating about the model origin.
			if cap in [LibSM64.MARIO_WING_CAP, LibSM64.MARIO_METAL_CAP]:
				_visual.rotate_x(PI)
			_visual.scale *= MODEL_SCALE
	else:
		var sprite := Sprite3D.new()
		sprite.texture = preload("res://assets/textures/mushroom_1up/1-up_mushroom.rgba16.png")
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.pixel_size = 0.025
		add_child(sprite)

func launch(forward: Vector3) -> void:
	_forward = Vector3(forward.x, 0.0, forward.z).normalized()
	_forward_speed = 3.0
	_velocity = _forward * _forward_speed + Vector3.UP * 20.0
	_position_sim = global_position
	_previous = Transform3D(Basis.IDENTITY, _position_sim)
	_current = _previous
	_launched = true
	reset_physics_interpolation()

func _physics_process(delta: float) -> void:
	if not _launched:
		return
	_accumulator += delta
	while _accumulator >= STEP:
		_accumulator -= STEP
		_tick()
		if is_queued_for_deletion():
			break

func _tick() -> void:
	_previous = _current
	var gravity := 2.4 if cap == LibSM64.MARIO_METAL_CAP else 1.2
	# cap action spins before object_step changes its forward speed.
	_yaw_units = (_yaw_units + int(_forward_speed * 128.0)) & 0xffff
	_yaw = float(_yaw_units) * TAU / 65536.0
	_floor_oriented = false
	var candidate := _position_sim + _forward * (_forward_speed / LibSM64.scale_factor)
	var wall := _wall_at(candidate)
	if not wall.is_empty():
		var normal: Vector3 = wall.normal
		normal.y = 0.0
		normal = normal.normalized()
		_forward = _forward.bounce(normal).normalized()
		candidate = _position_sim + _forward * (_forward_speed / LibSM64.scale_factor)
	var floor_hit := _floor_at(candidate)
	var grounded := false
	if not floor_hit.is_empty():
		var floor_y: float = floor_hit.position.y
		var normal: Vector3 = floor_hit.normal
		if normal.y < 0.5 and floor_y > _position_sim.y:
			var wall_normal := Vector3(normal.x, 0.0, normal.z).normalized()
			_forward = _forward.bounce(wall_normal).normalized()
			candidate = _position_sim
		else:
			_velocity.y = clampf(_velocity.y - gravity, -75.0, 75.0)
			candidate.y = _position_sim.y + _velocity.y / LibSM64.scale_factor
			if candidate.y < floor_y:
				candidate.y = floor_y
				_velocity.y = -_velocity.y * 0.5 if _velocity.y < -17.5 else 0.0
			grounded = int(candidate.y * LibSM64.scale_factor) == int(floor_y * LibSM64.scale_factor)
			if candidate.y >= floor_y and candidate.y < floor_y + 37.0 / LibSM64.scale_factor:
				_floor_normal = normal
				_floor_oriented = true
				var slope := normal.x * normal.x + normal.z * normal.z
				var horizontal := _forward * _forward_speed + Vector3(normal.x, 0.0, normal.z) * slope * gravity * 2.0
				_forward_speed = horizontal.length() * (0.0 if normal.y < 0.2 else 0.999)
				if horizontal.length_squared() > 0.000001:
					_forward = horizontal.normalized()
				candidate.x = _position_sim.x + _forward.x * _forward_speed / LibSM64.scale_factor
				candidate.z = _position_sim.z + _forward.z * _forward_speed / LibSM64.scale_factor
	else:
		# A level edge must not freeze an airborne Godot pickup.
		_velocity.y = clampf(_velocity.y - gravity, -75.0, 75.0)
		candidate.y = _position_sim.y + _velocity.y / LibSM64.scale_factor
	_position_sim = candidate
	_velocity.x = _forward.x * _forward_speed
	_velocity.z = _forward.z * _forward_speed
	if cap != 0 and cap != LibSM64.MARIO_METAL_CAP:
		if grounded and _velocity.y != 0.0:
			_squash_active = true
			_velocity.y = 0.0
		if _squash_active:
			_squash_phase += 0x2000
			_squash_y = cos(float(_squash_phase) * TAU / 65536.0) * 0.3 + 0.7
			if _squash_phase == 0x10000:
				_squash_phase = 0
				_squash_active = false
	var basis := Basis(Vector3.UP, _yaw)
	if _floor_oriented:
		var z := Vector3(sin(_yaw), 0.0, cos(_yaw)).slide(_floor_normal).normalized()
		basis = Basis(_floor_normal.cross(z).normalized(), _floor_normal, z)
	_current = Transform3D(basis.scaled_local(Vector3(1.0, _squash_y, 1.0)), _position_sim)
	global_transform = _current
	if _timer > 20 and _can_collect():
		if cap != 0:
			mario.interact_cap(cap, duration)
		else:
			mario.add_lives(1)
			LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COLLECT_1UP)
		queue_free()
		return
	# cap_despawn calls the flicker routine only after timer 300.
	if _timer > 300:
		visible = _timer % 2 == 0
	if _timer >= 340:
		queue_free()
		return
	_timer += 1

func _floor_at(at: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, _position_sim.y + 0.37, at.z), Vector3(at.x, _position_sim.y - 120.0, at.z))
	return PhysicsSpaceQuery3D.intersect_ray(self, query)

func _wall_at(at: Vector3) -> Dictionary:
	if _forward_speed <= 0.000001:
		return {}
	var center := _position_sim + Vector3.UP * 0.4
	var query := PhysicsRayQueryParameters3D.create(center, at + Vector3.UP * 0.4 + _forward * 0.8)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	return hit if not hit.is_empty() and absf(hit.normal.y) < 0.5 else {}

func _can_collect() -> bool:
	if not is_instance_valid(mario) or mario.id < 0 or mario.action == LibSM64.ACT_GETTING_BLOWN:
		return false
	var state: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	var offset := _position_sim - state.position
	# Original cap radius/height 80, plus Mario's radius/height 37/160.
	return Vector2(offset.x, offset.z).length() <= 117.0 / LibSM64.scale_factor and offset.y >= -80.0 / LibSM64.scale_factor and offset.y <= 160.0 / LibSM64.scale_factor

func _render_pose(fraction: float) -> void:
	global_transform = History.interpolate_pose(_previous, _current, fraction)

func _process(_delta: float) -> void:
	if not _launched:
		return
	var fraction := 1.0
	if interpolate:
		fraction = clampf((_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / STEP, 0.0, 1.0)
	_render_pose(fraction)
