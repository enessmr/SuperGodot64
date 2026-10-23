extends AnimatableBody3D
## bhvCheckerboardPlatformSub from SM64 checkerboard_platform.inc.c.

const SM64_TICK := 1.0 / 30.0
const ANGLE_UNIT := TAU / 65536.0
@export var movement_ticks := 40
@export_range(0, 1, 1) var starting_phase := 0
@export var arc_speed := 7.0
@export var interpolate := true
@export var movement_sound_enabled := true
var _mario: LibSM64Mario

var _action := 0
var _timer := 0
var _move_pitch := 0
var _face_pitch := 0
var _angle_velocity := 0
var _forward_velocity := 0.0
var _vertical_velocity := 0.0
var _accumulator := 0.0
var _rest_basis: Basis
var _forward_direction: Vector3
var _handler: LibSM64SurfaceObjectsHandler
var _previous_pose := Transform3D.IDENTITY
var _current_pose := Transform3D.IDENTITY
var _model_transform := Transform3D.IDENTITY
@onready var _surface: MeshInstance3D = $Surface
@onready var _model: Node3D = $Model

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)
	process_physics_priority = -20
	sync_to_physics = false
	_rest_basis = global_basis.orthonormalized()
	_forward_direction = _rest_basis.z
	# Interpolate the 30 Hz behavior, rather than alternating moving and
	# stationary 60 Hz physics frames. Match Mario's render-time fraction.
	_model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_model_transform = _model.transform
	reset_visual_interpolation()
	reset_physics_interpolation()

func reset_visual_interpolation() -> void:
	_previous_pose = global_transform
	_current_pose = global_transform
	_render_visual(1.0)

func _process(_delta: float) -> void:
	var fraction := Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
	var alpha := clampf((_accumulator + fraction) / SM64_TICK, 0.0, 1.0) if interpolate else 1.0
	_render_visual(alpha)

func _render_visual(alpha: float) -> void:
	_model.global_transform = preload("res://assets/sm64_visual_interpolator.gd").interpolate_pose(_previous_pose, _current_pose, alpha) * _model_transform

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_handler) and get_tree().current_scene:
		_handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	_accumulator += delta
	while _accumulator + 0.0000001 >= SM64_TICK:
		_accumulator -= SM64_TICK
		_sm64_update()
	if is_instance_valid(_handler):
		_handler.move_surface_object_now(_surface)

func _sm64_update() -> void:
	_play_movement_sound()
	_previous_pose = _current_pose
	var previous_action := _action
	var transition_action := 0
	match _action:
		0:
			_action = 1 if starting_phase == 0 else 3
		1, 3:
			_move_pitch = 0
			_angle_velocity = 0
			_forward_velocity = 0.0
			_vertical_velocity = 10.0 if _action == 1 else -10.0
			if _timer > movement_ticks:
				_action += 1
		2, 4:
			_vertical_velocity = 0.0
			_angle_velocity = 512 if _action == 2 else -512
			transition_action = 3 if _action == 2 else 1
			if _timer + 1 == 64:
				_action = transition_action
	_move_pitch = (_move_pitch + absi(_angle_velocity)) & 0xFFFF
	_face_pitch = (_face_pitch + absi(_angle_velocity)) & 0xFFFF
	if _move_pitch != 0:
		var direction := -1.0 if _angle_velocity < 0 else 1.0
		_forward_velocity = direction * sin(_move_pitch * ANGLE_UNIT) * arc_speed
		_vertical_velocity = direction * cos(_move_pitch * ANGLE_UNIT) * arc_speed
	if transition_action == 1:
		_angle_velocity = 0
		_face_pitch &= ~0x7FFF
	global_position += (_forward_direction * _forward_velocity + Vector3.UP * _vertical_velocity) / LibSM64.scale_factor
	global_basis = _rest_basis * Basis(Vector3.RIGHT, _face_pitch * ANGLE_UNIT)
	_current_pose = global_transform
	_timer = _timer + 1 if _action == previous_action else 0

func _play_movement_sound() -> void:
	if not movement_sound_enabled:
		return
	if not is_instance_valid(_mario):
		var scene := get_tree().current_scene
		if scene != null:
			_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(_mario) or _mario.id < 0:
		return
	# checkerboard_platform.inc.c: refresh the continuous environment sound
	# each native tick within 1000 units. A shared source keeps the mixer loop
	# alive instead of restarting it with a fresh positional source each frame.
	if global_position.distance_to(_mario.global_position) < 1000.0 / LibSM64.scale_factor:
		LibSM64.play_sound(LibSM64.SOUND_ENV_ELEVATOR4, global_position, 1.0, get_instance_id())
