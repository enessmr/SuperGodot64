@icon("res://models/TREE_ICON.svg")
class_name SM64Tree
extends MeshInstance3D
## Godot adapter for bhvTree/interact_pole and mario_actions_automatic.c.
## Pole actions require usedObj in native SM64, so only their animation/pose is
## exposed to Godot. Libsm64's automatic-dialog stub keeps native timers and
## geometry running without attempting movement or dereferencing a pole object.
@export_range(0.1, 3.0, 0.05) var hitbox_radius := 0.8
@export_range(1.0, 20.0, 0.1) var hitbox_height := 5.0
@export var interpolate := true

const STEP := 1.0 / 30.0
const ANGLE := TAU / 65536.0
const NATIVE_HOLD_ACTION := LibSM64.ACT_READING_AUTOMATIC_DIALOG
# Root Y translations from anim_0B_0C, divided by 4 in the decomp.
const HANDSTAND_Y := [200, 244, 307, 374, 431, 478, 522, 560, 594, 625, 651, 669, 678, 684, 689, 692, 694]
enum State { GRAB_SLOW, GRAB_FAST, HOLD, CLIMB, TO_TOP, TOP, FROM_TOP }
var _mario: LibSM64Mario
var _latched := false
var _grab_cooldown := 0.0
var _held_height := 0.0
var _yaw := 0.0
var _yaw_velocity := 0.0
var _state := State.HOLD
var _animation := -1
var _frame := 0.0
var _last_a := false
var _last_z := false
var _floor_height := 0.0
var _leaf_timer := 0
var _exclude: Array[RID] = []
var _wall_shape := SphereShape3D.new()

func _ready() -> void:
	process_physics_priority = -5
	PhysicsInterpolationSetting.apply_to(self, interpolate)
	_mario = _find_mario()
	_wall_shape.radius = 50.0 / LibSM64.scale_factor

func _physics_process(delta: float) -> void:
	_grab_cooldown = maxf(0.0, _grab_cooldown - delta)
	if _latched and (not is_instance_valid(_mario) or _mario.id < 0):
		_release(LibSM64.ACT_FREEFALL)
	if not is_instance_valid(_mario):
		_mario = _find_mario()
	if not _latched and is_instance_valid(_mario):
		_try_grab()

func _find_mario() -> LibSM64Mario:
	var scene := get_tree().current_scene
	return scene.find_child("LibSM64Mario", true, false) as LibSM64Mario if scene else null

func _try_grab() -> void:
	if _grab_cooldown > 0.0 or _mario.id < 0 or _mario.play_mode != LibSM64Mario.PlayMode.NORMAL or _mario.is_collecting_star():
		return
	if is_instance_valid(_mario.external_motion_controller):
		return
	var pose := _mario._mario_interpolator.mario_state_current
	# Original interact_pole accepts action IDs 0x80..0x9F only.
	var action_id := int(pose.action) & 0x1FF
	if action_id < 0x80 or action_id >= 0xA0:
		return
	var relative := pose.position + _mario.collision_position_offset - global_position
	if relative.y < 0.0 or relative.y > hitbox_height or Vector2(relative.x, relative.z).length() > hitbox_radius + 37.0 / LibSM64.scale_factor:
		return
	_latched = true
	_mario.external_motion_controller = self
	_held_height = clampf(relative.y, 0.0, _pole_top())
	_yaw = pose.face_angle
	var fast := pose.forward_velocity * LibSM64.scale_factor * STEP > 10.0
	_yaw_velocity = 4096.0 if fast else 0.0 # Original US fast-grab velocity bug.
	_state = State.GRAB_FAST if fast else State.GRAB_SLOW
	_animation = -1
	_frame = 0.0
	_last_a = Input.is_action_pressed(_mario.mario_inputs_button_a)
	_last_z = Input.is_action_pressed(_mario.mario_inputs_button_z)
	_exclude.clear()
	var own_collision := LibSM64SurfaceHandlerBase.object_collision_rid(self)
	if own_collision.is_valid():
		_exclude.append(own_collision)
	for child in _mario.find_children("*", "CollisionObject3D", true, false):
		_exclude.append((child as CollisionObject3D).get_rid())
	_floor_height = _find_floor()
	_mario.collision_position_offset = Vector3.ZERO
	_mario.velocity = Vector3.ZERO
	_mario.forward_velocity = 0.0
	_mario.action = NATIVE_HOLD_ACTION
	_mario.teleport(_position_on_trunk())
	_mario.set_angle(Quaternion(Vector3.UP, _yaw))
	_mario.reset_interpolation()
	_play_tree_sound(LibSM64.SOUND_MARIO_WHOA)

func _pole_top() -> float:
	return maxf(0.0, hitbox_height - 100.0 / LibSM64.scale_factor)

func _position_on_trunk(offset := 0.0) -> Vector3:
	# SM64 uses the trunk center; the grab animations provide the arm/body offset.
	return global_position + Vector3.UP * (_held_height + offset)

func _find_floor() -> float:
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.2, global_position + Vector3.DOWN * 100.0, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER, _exclude)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	return float(hit.position.y) if not hit.is_empty() else global_position.y

func tick_mario(inputs: LibSM64MarioInputs) -> Array:
	var jump := inputs.button_a and not _last_a
	var drop := inputs.button_z and not _last_z
	_last_a = inputs.button_a
	_last_z = inputs.button_z
	if not _latched or _mario.is_collecting_star():
		_release(LibSM64.ACT_FREEFALL)
		return LibSM64.mario_tick(_mario.id, inputs)
	var animation: int = LibSM64.MarioAnimID.MARIO_ANIM_IDLE_ON_POLE
	var rate := 1.0
	var offset := 0.0
	var stick_y := -inputs.stick.y * 64.0
	var stick_x := -inputs.stick.x * 64.0
	var grabbing := _state == State.GRAB_FAST or _state == State.GRAB_SLOW
	if _mario.health < 0x100 or (drop and _state == State.HOLD):
		_release(LibSM64.ACT_SOFT_BONK)
		return LibSM64.mario_tick(_mario.id, LibSM64MarioInputs.new())
	if jump and not grabbing and _state not in [State.TO_TOP, State.FROM_TOP]:
		_jump_off_trunk(_state == State.TOP)
		# The native leap controls height with A and direction with the stick.
		# Preserve both on the release tick instead of simulating an A release.
		return LibSM64.mario_tick(_mario.id, inputs)
	match _state:
		State.GRAB_SLOW:
			animation = LibSM64.MarioAnimID.MARIO_ANIM_GRAB_POLE_SHORT
			if _frame >= 11.0:
				_state = State.HOLD
		State.GRAB_FAST:
			_yaw += _yaw_velocity * ANGLE
			_yaw_velocity = float(int(_yaw_velocity * 8.0 / 10.0))
			animation = LibSM64.MarioAnimID.MARIO_ANIM_GRAB_POLE_SWING_PART1 if _yaw_velocity > 2048.0 else LibSM64.MarioAnimID.MARIO_ANIM_GRAB_POLE_SWING_PART2
			if animation == LibSM64.MarioAnimID.MARIO_ANIM_GRAB_POLE_SWING_PART2 and _animation == animation and _frame >= 19.0:
				_yaw_velocity = 0.0
				_state = State.HOLD
		State.HOLD:
			if stick_y > 16.0:
				if _held_height < _pole_top() - 0.4 / LibSM64.scale_factor:
					_state = State.CLIMB
				elif stick_y > 50.0:
					_state = State.TO_TOP
			elif stick_y < -16.0:
				_yaw_velocity = minf(4096.0, _yaw_velocity - stick_y * 2.0)
				_yaw += _yaw_velocity * ANGLE
				_held_height -= _yaw_velocity / 256.0 / LibSM64.scale_factor
				_play_tree_sound(LibSM64.SOUND_MOVING_SLIDE_DOWN_TREE)
			else:
				_yaw_velocity = 0.0
				_yaw -= stick_x * 16.0 * ANGLE
		State.CLIMB:
			if stick_y < 8.0:
				_state = State.HOLD
			else:
				_held_height = minf(_pole_top(), _held_height + stick_y / 8.0 / LibSM64.scale_factor)
				_yaw_velocity = 0.0
				var camera_yaw := atan2(inputs.cam_look.x, inputs.cam_look.y)
				_yaw = rotate_toward(_yaw, camera_yaw, 1024.0 * ANGLE)
				animation = LibSM64.MarioAnimID.MARIO_ANIM_CLIMB_UP_POLE
				rate = stick_y / 4.0
				if _held_height >= _pole_top():
					_state = State.HOLD
		State.TO_TOP:
			animation = LibSM64.MarioAnimID.MARIO_ANIM_START_HANDSTAND
			offset = HANDSTAND_Y[clampi(int(_frame), 0, 16)] / 4.0 / LibSM64.scale_factor
			if _frame >= 16.0:
				_state = State.TOP
		State.TOP:
			animation = LibSM64.MarioAnimID.MARIO_ANIM_HANDSTAND_IDLE
			offset = 174.0 / LibSM64.scale_factor
			_yaw -= stick_x * 16.0 * ANGLE
			if stick_y < -16.0:
				_state = State.FROM_TOP
		State.FROM_TOP:
			animation = LibSM64.MarioAnimID.MARIO_ANIM_RETURN_FROM_HANDSTAND
			offset = HANDSTAND_Y[clampi(int(_frame), 0, 16)] / 4.0 / LibSM64.scale_factor
			if _animation == animation and _frame <= 0.0:
				_state = State.HOLD
	_leaf_timer += 1
	_emit_leaves(grabbing or _state == State.CLIMB or stick_y < -16.0)
	if _held_height < 0.0 or _position_on_trunk().y < _floor_height:
		_release(LibSM64.ACT_IDLE)
		return LibSM64.mario_tick(_mario.id, LibSM64MarioInputs.new())
	if animation != _animation:
		_animation = animation
		_frame = 16.0 if animation == LibSM64.MarioAnimID.MARIO_ANIM_RETURN_FROM_HANDSTAND else 0.0
		if _state == State.TO_TOP:
			offset = HANDSTAND_Y[0] / 4.0 / LibSM64.scale_factor
		elif animation == LibSM64.MarioAnimID.MARIO_ANIM_RETURN_FROM_HANDSTAND:
			offset = HANDSTAND_Y[16] / 4.0 / LibSM64.scale_factor
	if animation == LibSM64.MarioAnimID.MARIO_ANIM_CLIMB_UP_POLE:
		# play_climbing_sounds checks crossing animation frame 1, including loops.
		if (_frame <= 1.0 and _frame + rate > 1.0) or (_frame + rate >= 90.0 and fmod(_frame + rate, 90.0) > 1.0):
			_play_tree_sound(LibSM64.SOUND_ACTION_CLIMB_UP_TREE)
	var destination := _position_on_trunk(offset)
	# Match set_pole_position's head clearance and wall release using the
	# project's shared Godot/libsm64 collision geometry, excluding this tree.
	var ceiling_query := PhysicsRayQueryParameters3D.create(destination + Vector3.UP * 0.3, destination + Vector3.UP * 1.6, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER, _exclude)
	var ceiling: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, ceiling_query)
	if not ceiling.is_empty() and ceiling.normal.y < -0.5:
		destination.y = float(ceiling.position.y) - 1.6
		_held_height = destination.y - global_position.y - offset
	var wall_query := PhysicsShapeQueryParameters3D.new()
	wall_query.shape = _wall_shape
	wall_query.transform = Transform3D(Basis.IDENTITY, destination + Vector3.UP * 0.6)
	wall_query.collision_mask = 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
	wall_query.exclude = _exclude
	if not PhysicsSpaceQuery3D.intersect_shape(self, wall_query, 1).is_empty():
		_release(LibSM64.ACT_SOFT_BONK if destination.y > _floor_height + 0.2 else LibSM64.ACT_IDLE)
		return LibSM64.mario_tick(_mario.id, LibSM64MarioInputs.new())
	LibSM64.set_mario_position(_mario.id, destination)
	LibSM64.set_mario_angle(_mario.id, Quaternion(Vector3.UP, _yaw))
	_mario.anim_id = animation as LibSM64.MarioAnimID
	_mario.anim_frame = int(_frame)
	# No native pole action, no usedObj dereference, no native gravity or walking.
	var output := LibSM64.mario_tick(_mario.id, LibSM64MarioInputs.new())
	var pose: LibSM64MarioState = output[0]
	if int(pose.action) != NATIVE_HOLD_ACTION:
		# Damage or another native interaction has taken over; preserve its action.
		_latched = false
		_grab_cooldown = 0.45
		_mario.external_motion_controller = null
		return output
	pose.action = _display_action()
	pose.velocity = Vector3.ZERO
	pose.forward_velocity = 0.0
	if animation == LibSM64.MarioAnimID.MARIO_ANIM_RETURN_FROM_HANDSTAND:
		_frame = maxf(0.0, _frame - rate)
	elif animation == LibSM64.MarioAnimID.MARIO_ANIM_CLIMB_UP_POLE:
		_frame = fmod(_frame + rate, 90.0)
	elif animation == LibSM64.MarioAnimID.MARIO_ANIM_IDLE_ON_POLE:
		_frame = fmod(_frame + rate, 112.0)
	elif animation == LibSM64.MarioAnimID.MARIO_ANIM_HANDSTAND_IDLE:
		_frame = fmod(_frame + rate, 52.0)
	else:
		_frame += rate
	return output

func _display_action() -> int:
	match _state:
		State.GRAB_SLOW: return LibSM64.ACT_GRAB_POLE_SLOW
		State.GRAB_FAST: return LibSM64.ACT_GRAB_POLE_FAST
		State.CLIMB: return LibSM64.ACT_CLIMBING_POLE
		State.TO_TOP, State.FROM_TOP: return LibSM64.ACT_TOP_OF_POLE_TRANSITION
		State.TOP: return LibSM64.ACT_TOP_OF_POLE
	return LibSM64.ACT_HOLDING_POLE

func _jump_off_trunk(from_top := false) -> void:
	_emit_leaves(true, true)
	if not from_top:
		_yaw += PI
	_release(LibSM64.ACT_TOP_OF_POLE_JUMP if from_top else LibSM64.ACT_WALL_KICK_AIR)
	_mario.face_angle = _yaw
	var speed := 24.0 / LibSM64.scale_factor / STEP
	_mario.forward_velocity = speed
	_mario.velocity = Vector3(sin(_yaw) * speed, 62.0 / LibSM64.scale_factor / STEP, cos(_yaw) * speed)

func _release(action: int) -> void:
	_latched = false
	_grab_cooldown = 0.45
	if is_instance_valid(_mario) and _mario.external_motion_controller == self:
		_mario.external_motion_controller = null
		if _mario.id >= 0:
			_mario.action = action
			if action == LibSM64.ACT_SOFT_BONK:
				_mario.forward_velocity = -2.0 / LibSM64.scale_factor / STEP

func _exit_tree() -> void:
	if _latched:
		_release(LibSM64.ACT_FREEFALL)

func _emit_leaves(moving: bool, force := false) -> void:
	if not moving or _position_on_trunk().y - _floor_height <= 100.0 / LibSM64.scale_factor or (not force and _leaf_timer % 6 != 0):
		return
	var particles := SM64ParticleSystem.for_node(self)
	if particles:
		particles.emit_tree_leaf(_position_on_trunk(1.0), particles.snowy_trees or CustomGlobals.course_number in [4, 10])

func _play_tree_sound(sound: int) -> void:
	LibSM64.play_sound_global(sound)
