class_name BridgeLakitu
extends Node3D
## camera_lakitu.inc.c: first-visit bridge tutorial and Lakitu's descending orbit.
const ACTOR = preload("res://assets/new_game_intro/native_actor.gd")
const DIALOG = preload("res://assets/sm64_dialog.gd")
const STEP := 1.0 / 30.0
const ANGLE := TAU / 65536.0
const LOOK_UP_TICKS := 8
const DIALOG_LAKITU_OFFSET := Vector3(-2.8, 2.0, -2.4)
const SHOULDER_OFFSET := PI / 4.0
enum State { WAIT, LOOK_UP, APPROACH, DIALOG, LEAVE, DONE }
var state := State.WAIT
var mario: LibSM64Mario
var rig: Node3D
var geometry_transform := Transform3D.IDENTITY
var actor: Node3D
var clouds: Array[MeshInstance3D] = []
var dialog: CanvasLayer
var _accumulator := 0.0
var _timer := 0
var _tick_count := 0
var _blink_timer := 0
var _speed := 0.6
var _radius := 10.0
var _move_pitch := PI / 2.0
var _move_yaw := 0.0
var _pitch_velocity := 0.0
var _yaw_velocity := 0.0
var _music_started := false
var _owns_player := false
var _previous_mode := LibSM64Mario.PlayMode.NORMAL
var _eye := Vector3.ZERO
var _focus := Vector3.ZERO
var _saved_eye := Vector3.ZERO
var _saved_focus := Vector3.ZERO
var _return_eye := Vector3.ZERO
var _return_focus := Vector3.ZERO
var _return_timer := 0
var _shoulder_yaw := 0.0
var _previous_pose: Dictionary = {}
var _current_pose: Dictionary = {}

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)

func configure(player: LibSM64Mario, course_transform: Transform3D) -> void:
	mario = player
	rig = mario.get_node_or_null("CameraRig")
	geometry_transform = course_transform
	process_priority = 100
	if not CustomGlobals.never_entered_castle or rig == null:
		state = State.DONE
		queue_free()

static func inside_bridge(position_sm64: Vector3) -> bool:
	# Preserve the original strict bounds, including the route used by Lakitu skip.
	return position_sm64.x > -544 and position_sm64.x < 545 and position_sm64.y > 800 and position_sm64.z > -2000 and position_sm64.z < -177

func can_trigger() -> bool:
	if not is_instance_valid(mario) or mario.id < 0 or not CustomGlobals.never_entered_castle or CustomGlobals.new_game_intro:
		return false
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL or is_instance_valid(mario.external_motion_controller):
		return false
	if get_tree().get_first_node_in_group("sm64_dialog") != null:
		return false
	var action := int(mario.action)
	var group := action & LibSM64.ACT_GROUP_MASK
	var ready := group in [LibSM64.ACT_GROUP_STATIONARY, LibSM64.ACT_GROUP_MOVING] or action == LibSM64.ACT_WAITING_FOR_DIALOG
	if not ready or action == LibSM64.ACT_FIRST_PERSON or (action & (LibSM64.ACT_FLAG_RIDING_SHELL | LibSM64.ACT_FLAG_INVULNERABLE)) != 0:
		return false
	return inside_bridge((geometry_transform.affine_inverse() * mario.global_position) * 100.0)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(mario) or mario.id < 0:
		return
	_accumulator += delta
	while _accumulator >= STEP and state != State.DONE:
		_accumulator -= STEP
		tick()

func _process(_delta: float) -> void:
	if not _current_pose.is_empty():
		var fraction := _accumulator / STEP + Engine.get_physics_interpolation_fraction() * 30.0 / Engine.physics_ticks_per_second
		render_pose(clampf(fraction, 0.0, 1.0))

func _load_actor() -> void:
	actor = Node3D.new()
	actor.set_script(ACTOR)
	add_child(actor)
	actor.call("load_actor", "lakitu_cameraman")
	actor.visible = false
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = preload("res://assets/new_game_intro/mist.ia16.png")
	for i in 5:
		var cloud := MeshInstance3D.new()
		var mist := QuadMesh.new()
		mist.size = Vector2.ONE * (2.0 / 3.0)
		mist.material = material
		cloud.mesh = mist
		cloud.visible = false
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cloud)
		clouds.append(cloud)

func _begin() -> void:
	_load_actor()
	actor.global_position = geometry_transform * Vector3(18, 24, -24)
	_previous_mode = mario.play_mode
	var camera: Camera3D = rig.get("camera")
	_saved_eye = camera.global_position
	var native_view: Dictionary = rig.get("_current_view")
	var distance := _saved_eye.distance_to(native_view.focus) if not native_view.is_empty() else 5.0
	_saved_focus = _saved_eye - camera.global_basis.z * maxf(1.0, distance)
	_eye = _saved_eye
	_focus = _saved_focus
	rig.call("set_locked", true)
	mario.pause_for_dialog()
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0.0
	# Hold the stationary dialog pose while its rendered head looks toward Lakitu.
	mario.action = LibSM64.ACT_WAITING_FOR_DIALOG
	mario.dialog_look_up = true
	_face_mario_toward_lakitu()
	_owns_player = true
	state = State.LOOK_UP
	_timer = 0
	_current_pose = _capture()
	_previous_pose = _current_pose.duplicate(true)

func tick() -> void:
	if state == State.DONE:
		return
	if state == State.WAIT:
		if can_trigger():
			_begin()
		return
	render_pose(1.0)
	_previous_pose = _current_pose
	_tick_count += 1
	match state:
		State.LOOK_UP:
			var look_fraction := smoothstep(0.0, 1.0, minf(1.0, float(_timer + 1) / LOOK_UP_TICKS))
			_focus = _saved_focus.lerp(mario.global_position + Vector3.UP * 6.0, look_fraction)
			if _timer >= LOOK_UP_TICKS - 1:
				actor.visible = true
				state = State.APPROACH
				_timer = 0
		State.APPROACH:
			_move_lakitu(false)
			# Look up smoothly while Lakitu descends; dialog then uses camera.c's shoulder framing.
			_focus = _focus.lerp(mario.global_position.lerp(actor.global_position, 0.4) + Vector3.UP, 0.1)
			if _speed == 0:
				state = State.DIALOG
				_timer = 0
				_setup_shoulder()
		State.DIALOG:
			_move_lakitu(false)
			_update_shoulder()
			if _timer == 10:
				dialog = DIALOG.new()
				add_child(dialog)
				dialog.closed.connect(_begin_departure)
				dialog.show_dialog(mario, 34, {"preserve_action": true})
		State.LEAVE:
			_move_lakitu(true)
			if _owns_player:
				_return_timer += 1
				var fraction := smoothstep(0.0, 1.0, minf(1.0, _return_timer / 15.0))
				_eye = _return_eye.lerp(_saved_eye, fraction)
				_focus = _return_focus.lerp(_saved_focus, fraction)
				if _return_timer >= 15:
					_release_player()
			if actor.global_position.distance_to(mario.global_position) > 60.0:
				state = State.DONE
				queue_free()
	if _owns_player:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		if actor.visible and state in [State.LOOK_UP, State.APPROACH, State.DIALOG]:
			var direction := actor.global_position - mario.global_position
			mario.face_angle = _approach_angle(mario.face_angle, atan2(direction.z, -direction.x), 2048 * ANGLE)
	_timer += 1
	actor.call("pose", float(_tick_count))
	_blink_timer = _blink_timer - 1 if _blink_timer > 0 else SM64RNG.random_linear_offset(20, 40)
	actor.call("set_anim_state", 1 if _blink_timer <= 4 else 0)
	_update_cloud()
	_current_pose = _capture()

func _approach_angle(value: float, target: float, step: float) -> float:
	return value + clampf(wrapf(target - value, -PI, PI), -step, step)

func _face_mario_toward_lakitu() -> void:
	var direction := actor.global_position - mario.global_position
	mario.face_angle = atan2(direction.z, -direction.x)

func _move_lakitu(leaving: bool) -> void:
	var direction := mario.global_position - actor.global_position
	var distance := direction.length()
	var yaw := atan2(direction.x, direction.z)
	var pitch := atan2(actor.global_position.y - mario.global_position.y - 1.25, Vector2(direction.x, direction.z).length())
	var target_pitch := _move_pitch
	var target_yaw := yaw
	if leaving:
		_speed = move_toward(_speed, 0.6, 0.03)
		target_pitch = -0x3000 * ANGLE
		target_yaw = -0x6000 * ANGLE
	elif _speed != 0:
		if distance <= 50:
			var turn := PI / 2.0 - atan2(distance - _radius, _radius)
			if wrapf(_move_yaw - yaw, -PI, PI) < 0:
				turn = -turn
			target_yaw = yaw + turn
			target_pitch = pitch
			_radius = move_toward(_radius, 2.0, 0.5)
			if distance < 10:
				if not _music_started:
					LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (15 << 8) | LibSM64.SEQ_EVENT_CUTSCENE_LAKITU)
					_music_started = true
				_speed = move_toward(_speed, 0.2, 0.01)
				var lakitu_face_angle := atan2(direction.z, -direction.x)
				if distance < 5 and absf(wrapf(mario.face_angle - lakitu_face_angle, -PI, PI)) > 0x7000 * ANGLE:
					_speed = move_toward(_speed, 0.0, 0.05)
	_pitch_velocity = move_toward(_pitch_velocity, 2000 * ANGLE, 400 * ANGLE)
	_yaw_velocity = move_toward(_yaw_velocity, 2000 * ANGLE, 100 * ANGLE)
	_move_pitch = _approach_angle(_move_pitch, target_pitch, _pitch_velocity)
	_move_yaw = _approach_angle(_move_yaw, target_yaw, _yaw_velocity)
	actor.global_position += Vector3(sin(_move_yaw) * cos(_move_pitch), -sin(_move_pitch), cos(_move_yaw) * cos(_move_pitch)) * _speed
	if not leaving and _speed > 0.0 and distance < 10.0:
		actor.global_position = actor.global_position.move_toward(mario.global_position + DIALOG_LAKITU_OFFSET, 0.45)
	var to_face := mario.global_position + Vector3.UP * 1.25 - actor.global_position
	if to_face.length_squared() > 0.0001:
		var face_direction := to_face.normalized()
		# Face from the final position for this tick so the turn does not lag the flight.
		var face_up := Vector3.UP - face_direction * face_direction.y
		if face_up.length_squared() < 0.0001:
			face_up = Vector3.FORWARD
		face_up = face_up.normalized()
		actor.quaternion = Basis(face_up.cross(face_direction), face_up, face_direction).get_rotation_quaternion()
	LibSM64.play_sound_global(LibSM64.SOUND_AIR_LAKITU_FLY)

func _setup_shoulder() -> void:
	var anchor := mario.global_position + Vector3.UP * 1.25
	var target := actor.global_position + Vector3.UP * 1.2
	_shoulder_yaw = atan2(target.x - anchor.x, target.z - anchor.z) + PI - SHOULDER_OFFSET

func _update_shoulder() -> void:
	var anchor := mario.global_position + Vector3.UP * 1.25
	var target := actor.global_position + Vector3.UP * 1.2
	_shoulder_yaw = atan2(target.x - anchor.x, target.z - anchor.z) + PI - SHOULDER_OFFSET
	var focus := anchor.lerp(target, 0.65)
	_focus = _focus.lerp(focus, 0.2)
	var offset := _eye - anchor
	var yaw := lerp_angle(atan2(offset.x, offset.z), _shoulder_yaw, 0.15)
	var distance := lerpf(Vector2(offset.x, offset.z).length(), 1.8, 0.15)
	_eye.x = anchor.x + sin(yaw) * distance
	_eye.z = anchor.z + cos(yaw) * distance
	var pitch := atan2(anchor.y - target.y, Vector2(anchor.x - target.x, anchor.z - target.z).length())
	_eye.y = lerpf(_eye.y, anchor.y + sin(pitch), 0.15)

func _begin_departure() -> void:
	state = State.LEAVE
	_return_eye = _eye
	_return_focus = _focus
	_return_timer = 0

func _release_player() -> void:
	if not _owns_player:
		return
	_owns_player = false
	rig.call("finish_lakitu_intro", _eye, _focus)
	mario.action = LibSM64.ACT_IDLE
	mario.dialog_look_up = false
	if _previous_mode == LibSM64Mario.PlayMode.NORMAL:
		mario.resume_game()
	else:
		mario.play_mode = _previous_mode

func _update_cloud() -> void:
	for i in clouds.size():
		var phase := (0x800 * _tick_count + 0x4000 * i) * ANGLE
		var offset := 2.0 * cos(phase) * 4.0 / 3.0
		var yaw := actor.rotation.y + TAU / 5.0 * i
		clouds[i].global_position = actor.global_position + Vector3(100.0 / 3.0 * sin(yaw) + offset, offset + 4.0 / 3.0 * [11, 8, 12, 8, 9][i], 100.0 / 3.0 * cos(yaw) + offset) * 0.01
		clouds[i].visible = actor.visible

func _capture() -> Dictionary:
	var joints: Array[Transform3D] = []
	for joint in actor.get("joints"):
		joints.append(joint.transform)
	var cloud_poses: Array[Transform3D] = []
	for cloud in clouds:
		cloud_poses.append(cloud.global_transform)
	return {"actor": actor.global_transform, "visible": actor.visible, "joints": joints, "clouds": cloud_poses, "eye": _eye, "focus": _focus}

func render_pose(fraction: float) -> void:
	if _current_pose.is_empty():
		return
	actor.global_transform = (_previous_pose.actor as Transform3D).interpolate_with(_current_pose.actor, fraction)
	actor.visible = _current_pose.visible
	var joints: Array = actor.get("joints")
	for i in joints.size():
		joints[i].transform = (_previous_pose.joints[i] as Transform3D).interpolate_with(_current_pose.joints[i], fraction)
	for i in clouds.size():
		clouds[i].global_transform = (_previous_pose.clouds[i] as Transform3D).interpolate_with(_current_pose.clouds[i], fraction)
		clouds[i].visible = actor.visible
	if _owns_player:
		rig.call("_apply_view", (_previous_pose.eye as Vector3).lerp(_current_pose.eye, fraction), (_previous_pose.focus as Vector3).lerp(_current_pose.focus, fraction))

func _exit_tree() -> void:
	if is_instance_valid(mario) and mario.id >= 0 and is_instance_valid(rig):
		_release_player()
