extends Node
## Shortened exit shot sampled from Petari's Rosetta demoredstar.canm
## (RMGK01, frames 900-1120). Galaxy camera offsets are in hundredths of a meter.
signal finished

const DURATION := 4.0
const BLEND_IN := 0.35
const RED_STAR_FOV := 37.85
const PLAY_MODE_NORMAL := 0
const PLAY_MODE_PAUSED := 1
const TRACK := [
	[900.0, Vector3(-0.4574, 4.8016, 1.9333), Vector3(0.6057, 4.2996, 4.6090)],
	[930.0, Vector3(-0.4574, 4.8016, 1.9333), Vector3(0.3767, 4.1603, 4.6090)],
	[960.0, Vector3(-0.4574, 4.8016, 1.9333), Vector3(0.2136, 4.0612, 4.6090)],
	[990.0, Vector3(-0.4574, 4.8016, 1.9333), Vector3(0.1344, 4.0130, 4.6090)],
	[1020.0, Vector3(0.9145, 1.7395, 1.3432), Vector3(0.0792, 1.9537, 4.0227)],
	[1050.0, Vector3(0.7122, 1.7644, 1.6832), Vector3(0.0800, 1.9565, 4.0226)],
	[1080.0, Vector3(0.5300, 1.7869, 1.9891), Vector3(0.0806, 1.9592, 4.0226)],
	[1120.0, Vector3(0.4192, 1.8014, 2.1739), Vector3(0.0813, 1.9616, 4.0225)],
]

var _target: Node3D
var _mario: Node3D
var _rig: Node3D
var _camera: Camera3D
var _saved_local := Transform3D.IDENTITY
var _saved_fov := 70.0
var _saved_eye := Vector3.ZERO
var _saved_look := Vector3.ZERO
var _elapsed := 0.0
var _active := false

func begin(target: Node3D, player: Node3D) -> bool:
	if not is_instance_valid(target) or not is_instance_valid(player) or int(player.get("id")) < 0:
		return false
	if int(player.get("play_mode")) != PLAY_MODE_NORMAL or player.call("is_collecting_star"):
		return false
	if get_tree().get_first_node_in_group("sm64_dialog") != null:
		return false
	_target = target
	_mario = player
	_rig = player.get("camera") as Node3D
	if is_instance_valid(_rig) and _rig.has_method("set_locked"):
		if _rig.get("_locked") or _rig.get("_intro_playing"):
			return false
		_camera = _rig.find_child("Camera3D", true, false) as Camera3D
	else:
		_rig = null
	if not is_instance_valid(_camera):
		_camera = get_viewport().get_camera_3d()
	if not is_instance_valid(_camera):
		return false
	_saved_local = _camera.transform
	_saved_fov = _camera.fov
	_saved_eye = _camera.global_position
	_saved_look = _saved_eye - _camera.global_basis.z * 10.0
	if is_instance_valid(_rig):
		var view: Dictionary = _rig.get("_current_view")
		if not view.is_empty():
			_saved_look = view.focus
		_rig.set_locked(true)
	_mario.call("pause_game")
	_active = true
	process_priority = 20
	return true

func _process(delta: float) -> void:
	if not _active:
		return
	if not is_instance_valid(_target) or not is_instance_valid(_mario):
		_finish()
		return
	_elapsed = minf(_elapsed + delta, DURATION)
	var frame := lerpf(900.0, 1120.0, _elapsed / DURATION)
	var shot := _sample(frame)
	var eye: Vector3 = _target.global_transform * shot.eye
	var look: Vector3 = _target.global_transform * shot.look
	var blend := smoothstep(0.0, BLEND_IN, _elapsed)
	eye = _saved_eye.lerp(eye, blend)
	look = _saved_look.lerp(look, blend)
	if eye.distance_squared_to(look) > 0.0001:
		_camera.global_position = eye
		_camera.look_at(look)
	_camera.fov = lerpf(_saved_fov, RED_STAR_FOV, blend)
	if _elapsed >= DURATION:
		_finish()
		finished.emit()

func _sample(frame: float) -> Dictionary:
	for index in TRACK.size() - 1:
		var first: Array = TRACK[index]
		var second: Array = TRACK[index + 1]
		if frame <= float(second[0]):
			var alpha := clampf((frame - float(first[0])) / (float(second[0]) - float(first[0])), 0.0, 1.0)
			return {"eye": (first[1] as Vector3).lerp(second[1], alpha), "look": (first[2] as Vector3).lerp(second[2], alpha)}
	return {"eye": TRACK[-1][1], "look": TRACK[-1][2]}

func _finish() -> void:
	if not _active:
		return
	_active = false
	if is_instance_valid(_camera):
		_camera.transform = _saved_local
		_camera.fov = _saved_fov
	if is_instance_valid(_mario) and int(_mario.get("id")) >= 0 and int(_mario.get("play_mode")) == PLAY_MODE_PAUSED:
		_mario.call("resume_game")
	if is_instance_valid(_rig):
		if _rig.has_method("resume_from_object_cutscene"):
			_rig.resume_from_object_cutscene(_saved_eye, _saved_look)
		else:
			_rig.set_locked(false)

func _exit_tree() -> void:
	_finish()
