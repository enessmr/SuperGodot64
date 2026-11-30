extends Node
## A dialog shot that keeps both Mario's face and a speaker above or below him in view.

var _mario: LibSM64Mario
var _target: Node3D
var _rig: Node3D
var _eye := Vector3.ZERO
var _focus := Vector3.ZERO
var _height := 1.2
var _active := false

func begin(player: LibSM64Mario, target: Node3D, focus_height := 1.2) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(target):
		return false
	var camera_rig := player.camera as Node3D
	if camera_rig == null or not camera_rig.has_method("set_locked") or not camera_rig.has_method("_apply_view"):
		return false
	if bool(camera_rig.get("_locked")) or bool(camera_rig.get("_intro_playing")):
		return false
	var camera := camera_rig.get("camera") as Camera3D
	if camera == null:
		return false
	_mario = player
	_target = target
	_rig = camera_rig
	_height = focus_height
	_eye = camera.global_position
	var view: Dictionary = camera_rig.get("_current_view")
	_focus = view.focus if not view.is_empty() else _eye - camera.global_basis.z * 5.0
	_rig.set_locked(true)
	_active = true
	return true

func _process(delta: float) -> void:
	if not _active or not is_instance_valid(_mario) or not is_instance_valid(_target) or not is_instance_valid(_rig):
		return
	var mario_face := _mario.global_position + Vector3.UP * 1.25
	var target_face := _target.global_position + Vector3.UP * _height
	var framing := shot_for(mario_face, target_face, _mario.face_angle)
	var fraction := 1.0 - exp(-6.0 * delta)
	_eye = _eye.lerp(framing.eye, fraction)
	_focus = _focus.lerp(framing.focus, fraction)
	_rig.call("_apply_view", _eye, _focus)

static func shot_for(mario_face: Vector3, target_face: Vector3, mario_yaw: float) -> Dictionary:
	var toward := target_face - mario_face
	toward.y = 0.0
	if toward.length_squared() < 0.01:
		toward = Vector3(sin(mario_yaw), 0.0, cos(mario_yaw))
	toward = toward.normalized()
	var right := Vector3(toward.z, 0.0, -toward.x)
	# Back and to Mario's left keeps him on the right of the dialog box.
	var height_difference := target_face.y - mario_face.y
	var desired_eye := mario_face - toward * 2.8 - right * 1.35 + Vector3.UP * clampf(height_difference * 0.25, -1.5, 1.5)
	var desired_focus := mario_face.lerp(target_face, 0.55)
	return {"eye": desired_eye, "focus": desired_focus}

func finish() -> void:
	if not _active:
		return
	_active = false
	if is_instance_valid(_rig):
		if _rig.has_method("resume_from_object_cutscene"):
			_rig.call("resume_from_object_cutscene", _eye, _focus)
		else:
			_rig.call("set_locked", false)
	queue_free()
