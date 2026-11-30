extends AnimatableBody3D

signal sound_played(sound_id: int)

const SOUND_TICK := 1.0 / 30.0
const ANGLE_UNIT := TAU / 65536.0

@export var interpolate: bool = true

var rest_rotation: Basis
var _face_pitch := 0.0
var _pitch_vel := 0.0
var _tilt_axis := Vector3.RIGHT
var _length_direction := Vector3.BACK
var _mario: LibSM64Mario
var _handler: LibSM64SurfaceObjectsHandler
var _sound_accumulator := 0.0
var _mario_was_on := false
@onready var _surface: MeshInstance3D = $meshMesh0_1


func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, interpolate)
	process_physics_priority = -20
	sync_to_physics = false
	rest_rotation = global_basis.orthonormalized()
	var surface_basis := rest_rotation * _surface.basis.orthonormalized()
	_tilt_axis = surface_basis.x.normalized()
	_length_direction = surface_basis.z.normalized()


func _physics_process(delta: float) -> void:
	PhysicsInterpolationSetting.apply_to(self, interpolate)
	_find_dependencies()
	_sound_accumulator += delta
	while _sound_accumulator + 0.0000001 >= SOUND_TICK:
		_sound_accumulator -= SOUND_TICK
		_tick_seesaw()
		if absf(_pitch_vel) > 10.0:
			if LibSM64Global.mario_texture != null:
				LibSM64.play_sound(LibSM64.SOUND_ENV_BOAT_ROCKING1, global_position, 1.0, get_instance_id())
			sound_played.emit(LibSM64.SOUND_ENV_BOAT_ROCKING1)
	global_basis = Basis(_tilt_axis, _face_pitch * ANGLE_UNIT) * rest_rotation
	if is_instance_valid(_handler):
		_handler.move_surface_object_now(_surface)


func _tick_seesaw() -> void:
	var mario_on := _platform_has_mario()
	_mario_was_on = mario_on
	if mario_on:
		var state: LibSM64MarioState = _mario._mario_interpolator.mario_state_current
		if state != null:
			var feet := state.position + _mario.collision_position_offset
			var offset := feet - global_position
			var dist := Vector2(offset.x, offset.z).length()
			var ang := atan2(offset.x, offset.z) - rotation.y
			var rotation_input := dist * cos(ang)
			if _pitch_vel * rotation_input < 0.0:
				rotation_input *= 0.04
			else:
				rotation_input *= 0.02
			_pitch_vel = clampf(_pitch_vel + rotation_input, -50.0, 50.0)
	else:
		_oscillate_toward_zero(6.0, 3.0, 3.0)
	_face_pitch = wrap_angle_units(_face_pitch + _pitch_vel)


func _oscillate_toward_zero(vel_close: float, accel: float, slowdown: float) -> void:
	var start_value := _face_pitch
	var next_value := wrap_angle_units(_face_pitch + _pitch_vel)
	if next_value == 0.0 or ((next_value * start_value < 0.0 and _pitch_vel > -vel_close and _pitch_vel < vel_close)):
		_face_pitch = 0.0
		_pitch_vel = 0.0
		return
	if next_value > 0.0:
		accel = -accel
	if _pitch_vel * accel < 0.0:
		accel *= slowdown
	_pitch_vel += accel


func wrap_angle_units(v: float) -> float:
	return wrapf(v, -32768.0, 32768.0)


func _platform_has_mario() -> bool:
	if not is_instance_valid(_mario) or _mario.id < 0:
		return false
	if _mario.global_position.y < global_position.y - 2.0:
		return false
	var state: LibSM64MarioState = _mario._mario_interpolator.mario_state_current
	if state == null:
		return false
	var feet := state.position + _mario.collision_position_offset
	var query := PhysicsRayQueryParameters3D.create(
		feet + Vector3.UP * 0.1, feet + Vector3.DOWN * 0.25,
		collision_layer | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if hit.is_empty() or hit.normal.y < 0.5:
		return false
	var collider := hit.collider as Node
	return collider == self or collider.get_parent() == _surface


func _find_dependencies() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	if not is_instance_valid(_mario):
		_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(_handler):
		_handler = scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
