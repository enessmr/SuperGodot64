extends Node
## camera.c CUTSCENE_STAR_SPAWN, used by chain_chomp.inc.c on post release:
## keep the saved eye, approach the object's hitbox top by 0.1 each 30 Hz tick,
## then return to the saved view over the original fifteen-tick final shot.
const History = preload("res://assets/sm64_visual_interpolator.gd")
const RETURN_TICKS := 15
var chomp: Node3D
var mario: LibSM64Mario
var active := false
var returning := false
var _return_tick := 0
var _camera: Camera3D
var _rig: Node3D
var _saved_camera_local := Transform3D.IDENTITY
var _eye := Vector3.ZERO
var _saved_focus := Vector3.ZERO
var _previous_focus := Vector3.ZERO
var _focus := Vector3.ZERO
var _return_focus := Vector3.ZERO
var _npc_dialog := true
var _focus_height := 3.2

func begin(target: Node3D, player: LibSM64Mario, npc_dialog := true, focus_height := 3.2) -> bool:
	if not is_instance_valid(player) or player.id < 0:
		return false
	if player.play_mode != LibSM64Mario.PlayMode.NORMAL or player.is_collecting_star():
		return false
	if get_tree().get_first_node_in_group("sm64_dialog") != null or get_tree().get_first_node_in_group("sm64_object_cutscene") != null:
		return false
	# mario_ready_to_speak: stationary/moving, excluding shells, invulnerability
	# and first person. Airborne/landing transitions retry on subsequent ticks.
	var action := int(player._mario_interpolator.mario_state_current.action)
	if npc_dialog and ((action != LibSM64.ACT_WAITING_FOR_DIALOG and (action & 0x1C0) not in [0, 0x40]) or (action & (LibSM64.ACT_FLAG_RIDING_SHELL | LibSM64.ACT_FLAG_INVULNERABLE)) != 0 or action == LibSM64.ACT_FIRST_PERSON):
		return false
	chomp = target
	_npc_dialog = npc_dialog
	_focus_height = focus_height
	mario = player
	_rig = mario.camera
	if is_instance_valid(_rig) and _rig.has_method("set_locked"):
		if _rig.get("_locked") or _rig.get("_intro_playing"):
			return false
		_camera = _rig.find_child("Camera3D",true,false) as Camera3D
	else:
		_rig = null
	if not is_instance_valid(_camera): _camera = get_viewport().get_camera_3d()
	if is_instance_valid(_camera):
		_saved_camera_local = _camera.transform
		_eye = _camera.global_position
		_saved_focus = _eye - _camera.global_basis.z * 10.0
		if is_instance_valid(_rig):
			var view: Dictionary = _rig.get("_current_view")
			if not view.is_empty(): _saved_focus = view.focus
	_focus = _saved_focus
	_previous_focus = _focus
	if is_instance_valid(_rig): _rig.set_locked(true)
	if _npc_dialog:
		mario.velocity = Vector3.ZERO
		mario.forward_velocity = 0
		mario.action = LibSM64.ACT_WAITING_FOR_DIALOG
	if _npc_dialog: mario.pause_for_dialog()
	else: mario.pause_game()
	active = true
	add_to_group("sm64_object_cutscene")
	process_priority = 20
	return true

func advance_tick() -> void:
	if not active: return
	if not is_instance_valid(mario) or mario.id < 0:
		_finish()
		return
	# ACT_WAITING_FOR_DIALOG is the native stationary dialog pose and does
	# not require a C Object pointer for this Godot-owned Chain Chomp.
	# Advance it here while ordinary player movement remains paused.
	if _npc_dialog and is_instance_valid(chomp):
		var toward := chomp.global_position - mario._mario_interpolator.mario_state_current.position
		var desired := atan2(toward.z,-toward.x)
		mario.face_angle = rotate_toward(mario.face_angle,desired,TAU * 2048.0 / 65536.0)
	if _npc_dialog and is_instance_valid(mario.camera): mario._tick()
	if not is_instance_valid(mario) or mario.id < 0:
		_finish()
		return
	mario._update_non_lerped_members_from_mario_state()
	_previous_focus = _focus
	if returning:
		_return_tick += 1
		_focus = _return_focus.lerp(_saved_focus, minf(float(_return_tick) / RETURN_TICKS,1.0))
		if _return_tick >= RETURN_TICKS: _finish()
	elif is_instance_valid(chomp):
		_focus = _focus.lerp(chomp.global_position + Vector3.UP * _focus_height,0.1)
	else:
		_finish()

func finish_tracking() -> void:
	if not active or returning: return
	returning = true
	_return_tick = 0
	_return_focus = _focus

func _process(_delta: float) -> void:
	if not active or not is_instance_valid(_camera) or not is_instance_valid(chomp): return
	var alpha := History.fraction(float(chomp.get("_accumulator")),bool(chomp.get("interpolate")))
	var focus := _previous_focus.lerp(_focus,alpha)
	if _eye.distance_squared_to(focus) > 0.000001:
		_camera.global_position = _eye
		_camera.look_at(focus)

func _finish() -> void:
	if not active: return
	active = false
	remove_from_group("sm64_object_cutscene")
	if is_instance_valid(_camera): _camera.transform = _saved_camera_local
	if is_instance_valid(mario) and mario.id >= 0 and mario.play_mode == (LibSM64Mario.PlayMode.DIALOG if _npc_dialog else LibSM64Mario.PlayMode.PAUSED) and (not _npc_dialog or mario.action == LibSM64.ACT_WAITING_FOR_DIALOG):
		if _npc_dialog: mario.action = LibSM64.ACT_IDLE
		mario.resume_game()
	if is_instance_valid(_rig):
		if _rig.has_method("resume_from_object_cutscene"):
			_rig.resume_from_object_cutscene(_eye,_saved_focus)
		else:
			_rig.set_locked(false)

func _exit_tree() -> void:
	_finish()
