class_name NewGameIntro
extends Node3D
## Peach's letter sequence, followed by the authored SM64 Lakitu camera path.

const ACTOR_SCRIPT := preload("res://assets/new_game_intro/native_actor.gd")
const LETTER_MUSIC_FRAME := 65
const LETTER_SOUND_FRAME := 83
const CAMERA_RESET_FRAMES := 35
const INTRO_FLY_TO_PIPE_FRAMES := 820
const INTRO_PIPE_TO_DIALOG_FRAMES := 270
const LETTER_SCRIPT = preload("res://assets/new_game_intro/peach_letter.gd")
const SPLINES = preload("res://assets/new_game_intro/splines.json")

var _active := false
var _tick_count := 0
var _previous_pose: Dictionary = {}
var _current_pose: Dictionary = {}
var _mario_visible := false
var _letter_frame := 0
var _camera_started := false
var _camera_fly_frame := 0
var _reset_frame := 0
var _peach_alpha := 1.0
var _peach_fade_frame := 0
var _mario: LibSM64Mario
var _dialog: CanvasLayer
var _letter: CanvasLayer
var _peach: Node3D
var _lakitu: Node3D
var _rig: Node
var _world_offset := Vector3.ZERO
var _lakitu_segment := 0
var _lakitu_progress := 0.0
var _lakitu_spline_finished := false
var _cloud_parts: Array[MeshInstance3D] = []
var _orbit_radius := 1400.0
var _orbit_phase := -4096.0
var _orbit_speed := 2048.0
var _orbit_offset := -200.0
var _orbit_yaw := PI
var _orbit_face_yaw := 1.5 * PI
var _hud: CanvasLayer
var _hud_visible := true
var _pipe: Node3D
var _dialog_started := false
var _door_direction := Vector3.FORWARD

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)

func play(mario: LibSM64Mario) -> void:
	if _active or not is_instance_valid(mario) or mario.id < 0:
		return
	_mario = mario
	_rig = mario.get_node_or_null("CameraRig")
	if _rig == null or not _rig.has_method("play_lakitu_intro"):
		return
	_world_offset = mario.global_position - Vector3(-13.28, 2.6, 46.64)
	_door_direction = _castle_door_direction()
	# Godot Mario faces local -X, not the camera/actor convention of +Z.
	mario.face_angle = atan2(_door_direction.z, -_door_direction.x)
	_peach = _attach_actor("peach", "Peach")
	_lakitu = _attach_actor("lakitu_cameraman", "Lakitu")
	_peach.call("pose", 99.0)
	_lakitu.visible = false
	# MODEL_MIST is five camera-facing, transparent quads around Lakitu.
	var cloud_material := StandardMaterial3D.new()
	cloud_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cloud_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	cloud_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloud_material.albedo_texture = preload("res://assets/new_game_intro/mist.ia16.png")
	for i in 5:
		var cloud := MeshInstance3D.new()
		var mist := QuadMesh.new()
		mist.size = Vector2.ONE * (2.0 / 3.0)
		mist.material = cloud_material
		cloud.mesh = mist
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.visible = false
		add_child(cloud)
		_cloud_parts.append(cloud)
	_rig.call("play_lakitu_intro")
	_rig.set("_intro_external", true)
	_apply_camera()
	(_rig.get("camera") as Camera3D).fov = 8.0
	_hud = mario.get_parent().get_node_or_null("Interface/HUD") as CanvasLayer
	if _hud != null:
		_hud_visible = true
		_hud.visible = true
	LibSM64.stop_all_music()
	LibSM64.mario_intro_state(mario.id, 4)
	mario.external_motion_controller = self
	_pipe = _attach_actor("warp_pipe", "IntroPipe")
	_pipe.global_position = mario.global_position - Vector3(0, 2.0, 0)
	process_priority = 100
	_active = true
	_update_peach_position()
	_current_pose = _capture_pose()
	_previous_pose = _current_pose.duplicate(true)

func _attach_actor(actor_name: String, node_name: String) -> Node3D:
	var actor := Node3D.new()
	actor.set_script(ACTOR_SCRIPT)
	actor.name = node_name
	add_child(actor)
	actor.call("load_actor", actor_name)
	return actor

# Advance from Mario's native 30 Hz clock so camera, actors and actions agree.
func tick_mario(inputs: LibSM64MarioInputs) -> Array:
	# Rendering never feeds a fractional pose back into the 30 Hz simulation.
	_render_pose(_current_pose, _current_pose, 1.0)
	_previous_pose = _current_pose
	_tick_count += 1
	_peach.call("tick_blink", _tick_count)
	_tick_intro_frame()
	var output := LibSM64.mario_tick(_mario.id, inputs)
	if _active:
		_update_native_visuals()
		_current_pose = _capture_pose()
	return output

func _process(_delta: float) -> void:
	if not _active:
		return
	render_intro(_mario._calculate_lerp_t() if _mario.interpolate else 1.0)

func render_intro(fraction: float) -> void:
	if _current_pose.is_empty():
		return
	_render_pose(_previous_pose, _current_pose, clampf(fraction, 0.0, 1.0))
	# Mario's own mesh update runs before this controller each render frame.
	_mario._mesh_instance.visible = _mario_visible

func _update_native_visuals() -> void:
	var state := int(LibSM64.mario_intro_state(_mario.id, 0))
	var step := state & 255
	var timer := (state >> 8) & 65535
	_mario_visible = step >= 3 and (step > 3 or timer >= 118)
	_pipe.visible = step >= 2 and step <= 5
	if step == 2:
		_pipe.global_position.y = _world_offset.y + 0.6 + minf(timer * 0.1, 2.0)
	elif step == 5:
		_pipe.global_position.y = _world_offset.y + 2.6 - minf(timer * 0.05, 2.1)
	else:
		_pipe.global_position.y = _world_offset.y + 2.6

func _capture_actor(actor: Node3D) -> Dictionary:
	var joint_poses: Array[Transform3D] = []
	for joint: Node3D in actor.get("joints"):
		joint_poses.append(joint.transform)
	return {"transform": actor.global_transform, "joints": joint_poses, "visible": actor.visible}

func _capture_pose() -> Dictionary:
	var clouds: Array[Transform3D] = []
	for cloud in _cloud_parts:
		clouds.append(cloud.global_transform)
	return {"eye": (_rig.get("camera") as Camera3D).global_position,
		"focus": _rig.get("_current_focus") + _world_offset,
		"fov": (_rig.get("camera") as Camera3D).fov,
		"peach": _capture_actor(_peach), "lakitu": _capture_actor(_lakitu),
		"pipe": _capture_actor(_pipe), "clouds": clouds,
		"cloud_visible": _lakitu.visible, "opacity": _peach_alpha,
		"letter_fade": float(_letter.get("tick_fade")) if is_instance_valid(_letter) else 0.0}

func _render_actor(actor: Node3D, previous: Dictionary, current: Dictionary, fraction: float) -> void:
	actor.global_transform = (previous.transform as Transform3D).interpolate_with(current.transform, fraction)
	actor.visible = current.visible
	var joints: Array = actor.get("joints")
	for i in joints.size():
		joints[i].transform = (previous.joints[i] as Transform3D).interpolate_with(current.joints[i], fraction)

func _render_pose(previous: Dictionary, current: Dictionary, fraction: float) -> void:
	if current.is_empty():
		return
	_rig.call("_apply_view", (previous.eye as Vector3).lerp(current.eye, fraction), (previous.focus as Vector3).lerp(current.focus, fraction))
	(_rig.get("camera") as Camera3D).fov = lerpf(previous.fov, current.fov, fraction)
	_render_actor(_peach, previous.peach, current.peach, fraction)
	_render_actor(_lakitu, previous.lakitu, current.lakitu, fraction)
	_render_actor(_pipe, previous.pipe, current.pipe, fraction)
	_peach.call("opacity", lerpf(previous.opacity, current.opacity, fraction))
	for i in _cloud_parts.size():
		_cloud_parts[i].global_transform = (previous.clouds[i] as Transform3D).interpolate_with(current.clouds[i], fraction)
		_cloud_parts[i].visible = current.cloud_visible
	if is_instance_valid(_letter):
		_letter.set("fade", lerpf(previous.letter_fade, current.letter_fade, fraction))
		_letter.call("redraw")

func _tick_intro_frame() -> void:
	if not _camera_started:
		_letter_frame += 1
		var camera: Camera3D = _rig.get("camera")
		camera.fov += (30.0 - camera.fov) / 60.0
		if _letter_frame == LETTER_MUSIC_FRAME:
			LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (4 << 8) | LibSM64.SEQ_EVENT_PEACH_MESSAGE)
			_letter = LETTER_SCRIPT.new()
			add_child(_letter)
		if _letter_frame == LETTER_SOUND_FRAME:
			LibSM64.play_sound_global(LibSM64.SOUND_PEACH_DEAR_MARIO)
		if is_instance_valid(_letter) and _letter.tick():
			_letter.queue_free()
			_letter = null
		if _letter_frame > 120 and _letter == null:
			_reset_frame += 1
			camera.fov = minf(45.0, camera.fov + 2.0)
			_tick_peach_fade()
			if _reset_frame >= CAMERA_RESET_FRAMES:
				_camera_started = true
				LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (15 << 8) | LibSM64.SEQ_EVENT_CUTSCENE_INTRO)
		_update_peach_position()
		return
	_camera_fly_frame += 1
	_tick_peach_fade()
	# camera.c clears CAM_EVENT_START_INTRO at US flyover frame 717.
	if _camera_fly_frame == 718:
		LibSM64.mario_intro_state(_mario.id, 1)
	if _camera_fly_frame < INTRO_FLY_TO_PIPE_FRAMES + INTRO_PIPE_TO_DIALOG_FRAMES:
		_rig.call("_update_intro_frame_forward")
		_apply_camera()
		_frame_door_side()
	if _camera_fly_frame <= INTRO_FLY_TO_PIPE_FRAMES:
		_lakitu.visible = true
		if _camera_fly_frame <= 721:
			_update_lakitu_position()
		else:
			_update_lakitu_orbit()
		_update_cloud()
		_lakitu.call("pose", float(_camera_fly_frame))
		var blink := _camera_fly_frame in [74, 83, 84]
		_lakitu.call("set_anim_state", 1 if blink else 0)
		if _camera_fly_frame > 52:
			LibSM64.play_sound_global(LibSM64.SOUND_AIR_LAKITU_FLY_HIGHPRIO)
		if _camera_fly_frame == 535:
			LibSM64.play_sound_global(LibSM64.SOUND_ACTION_FLYING_FAST)
		if _camera_fly_frame == 582:
			LibSM64.play_sound_global(LibSM64.SOUND_ACTION_INTRO_UNK45E)
	else:
		_lakitu.visible = false
		for cloud in _cloud_parts:
			cloud.visible = false
	if _camera_fly_frame == 819:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CLICK_CHANGE_VIEW)
		if _hud != null:
			_hud.visible = _hud_visible
	if _camera_fly_frame == INTRO_FLY_TO_PIPE_FRAMES + 250:
		_dialog_started = true
		_dialog = preload("res://assets/sm64_dialog.gd").new()
		add_child(_dialog)
		_dialog.call("show_dialog", _mario, 33, {"preserve_action": true})
	if _dialog_started and not is_instance_valid(_dialog) and _camera_fly_frame >= INTRO_FLY_TO_PIPE_FRAMES + INTRO_PIPE_TO_DIALOG_FRAMES:
		_finish_intro()

func _castle_door_direction() -> Vector3:
	var scene := get_tree().current_scene
	if scene != null:
		for node in scene.find_children("*", "Node3D", true, false):
			if node is SM64Door3D and node.castle_door and not node.destination_scene.is_empty():
				if CustomGlobals.canonical_scene_path(node.destination_scene) == "res://assets/castle_interior.tscn":
					var toward: Vector3 = node.global_position - _mario.global_position
					toward.y = 0.0
					if toward.length_squared() > 0.001:
						return toward.normalized()
	return Vector3.FORWARD

func _frame_door_side() -> void:
	# Keep the authored flyover, then orbit behind Mario before dialog 33.
	# Rotate around Mario rather than cutting through him with a straight lerp.
	var frame := _camera_fly_frame - INTRO_FLY_TO_PIPE_FRAMES
	if frame < 200:
		return
	var weight := smoothstep(0.0, 1.0, minf(1.0, (frame - 200) / 50.0))
	var center := _mario.global_position + Vector3.UP * 1.25
	var offset := (_rig.get("camera") as Camera3D).global_position - center
	var yaw := lerp_angle(atan2(offset.x, offset.z), atan2(-_door_direction.x, -_door_direction.z), weight)
	var radius := lerpf(Vector2(offset.x, offset.z).length(), 3.53, weight)
	var eye := center + Vector3(sin(yaw) * radius, lerpf(offset.y, 1.0, weight), cos(yaw) * radius)
	var focus: Vector3 = (_rig.get("_current_focus") + _world_offset).lerp(center, weight)
	_rig.set("_current_position", eye - _world_offset)
	_rig.set("_current_focus", focus - _world_offset)
	_rig.call("_apply_view", eye, focus)

func _apply_camera() -> void:
	_rig.call("_apply_view", _rig.get("_current_position") + _world_offset, _rig.get("_current_focus") + _world_offset)

func _tick_peach_fade() -> void:
	_peach_fade_frame += 1
	_peach_alpha = maxf(0.0, _peach_alpha - 8.0 / 255.0)
	_peach.call("opacity", _peach_alpha)
	if _peach_fade_frame > 60:
		_peach.visible = false

func _update_peach_position() -> void:
	var focus: Vector3 = _rig.get("_current_focus")
	var camera_position: Vector3 = _rig.get("_current_position")
	var direction := (focus - camera_position).normalized()
	var yaw := atan2(direction.x, direction.z) - 768.0 * TAU / 65536.0
	var pitch := asin(clampf(direction.y, -1.0, 1.0)) - 9984.0 * TAU / 65536.0
	_peach.global_position = camera_position + _world_offset + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * 1.86
	_peach.basis = Basis.from_euler(Vector3(0x400, 0x7500, -0x3700) * TAU / 65536.0, EULER_ORDER_YXZ)
	_peach.scale = Vector3.ONE * float(_peach.get("data").scale)

func _spline_point(entries: Array) -> Vector3:
	var points: Array[Vector3] = []
	for entry: Array in entries:
		points.append(Vector3(entry[2], entry[3], entry[4]))
	return _rig.call("_evaluate_spline", points, _lakitu_segment, _lakitu_progress)

func _update_lakitu_position() -> void:
	if _lakitu_spline_finished:
		return
	# intro_lakitu_set_pos_and_focus has reversed parameter names: the Focus
	# table supplies the position; OffsetFromCamera supplies face angles.
	var offset := _spline_point(SPLINES.data.gIntroLakituStartToPipeFocus)
	var face := _spline_point(SPLINES.data.gIntroLakituStartToPipeOffsetFromCamera)
	var camera_position: Vector3 = _rig.get("_current_position") + _world_offset
	var direction: Vector3 = (_rig.get("_current_focus") - _rig.get("_current_position")).normalized()
	var yaw := atan2(direction.x, direction.z) + atan2(offset.x, offset.z)
	var pitch := asin(clampf(direction.y, -1, 1)) + asin(clampf(offset.normalized().y, -1, 1))
	_lakitu.global_position = camera_position + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * offset.length() * 0.01
	_lakitu.rotation = Vector3(asin(face.normalized().y), atan2(face.x, face.z), 0)
	var entries: Array = SPLINES.data.gIntroLakituStartToPipeFocus
	if _lakitu_segment + 3 >= entries.size():
		return
	var first := 1.0 / float(entries[_lakitu_segment + 1][1])
	var second := 1.0 / float(entries[_lakitu_segment + 2][1])
	_lakitu_progress += lerpf(first, second, _lakitu_progress)
	if _lakitu_progress >= 1.0:
		_lakitu_progress -= 1.0
		_lakitu_segment += 1
		if int(entries[_lakitu_segment + 3][0]) == -1:
			_lakitu_spline_finished = true

func _update_lakitu_orbit() -> void:
	# intro_lakitu.inc.c action 3: circle the pipe and disappear at timer 98.
	var timer := _camera_fly_frame - 722
	_orbit_yaw += 0x200 * TAU / 65536.0
	_orbit_radius = lerpf(_orbit_radius, 100.0, 0.03)
	_orbit_face_yaw = lerp_angle(_orbit_face_yaw, _orbit_yaw + PI, 1.0 / 16.0)
	var position := Vector3(-1128, 560, 4664) + Vector3(sin(_orbit_yaw), 0, cos(_orbit_yaw)) * _orbit_radius
	position.y += 150.0 * cos(_orbit_phase * TAU / 65536.0)
	_orbit_phase += _orbit_speed
	_orbit_speed = lerpf(_orbit_speed, 512.0, 0.05)
	position.x += _orbit_offset
	_orbit_offset = lerpf(_orbit_offset, 0.0, 0.05)
	_lakitu.rotation = Vector3(atan2(position.y - 400.0, 200.0), _orbit_face_yaw, 0)
	_lakitu.global_position = _world_offset + position * 0.01
	_lakitu.visible = timer < 98
	if timer == 14:
		LibSM64.play_sound_global(LibSM64.SOUND_ACTION_INTRO_UNK45F)

func _update_cloud() -> void:
	# cloud.inc.c: five billboard mist parts around a scale-2 Lakitu cloud.
	for i in _cloud_parts.size():
		var phase := (0x800 * _camera_fly_frame + 0x4000 * i) * TAU / 65536.0
		var offset := 2.0 * cos(phase) * 4.0 / 3.0
		var yaw := _lakitu.rotation.y + TAU / 5.0 * i
		_cloud_parts[i].global_position = _lakitu.global_position + Vector3(100.0 / 3.0 * sin(yaw) + offset, offset + 4.0 / 3.0 * [11, 8, 12, 8, 9][i], 100.0 / 3.0 * cos(yaw) + offset) * 0.01
		_cloud_parts[i].visible = _lakitu.visible

func _finish_intro() -> void:
	_active = false
	_mario.external_motion_controller = null
	_mario._mesh_instance.visible = true
	LibSM64.mario_intro_state(_mario.id, 2)
	_rig.call("finish_lakitu_intro", (_rig.get("camera") as Camera3D).global_position, _rig.get("_current_focus") + _world_offset)
	if _hud != null:
		_hud.visible = _hud_visible
	CustomGlobals.new_game_intro = false
	queue_free()
