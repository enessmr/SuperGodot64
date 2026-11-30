extends Node3D

const MODEL_PATH := "res://assets/characters/coopdx_luigi/luigi.glb"
const LAND_SOUND := preload("res://assets/characters/b3313_luigi/sfx/LUIGI_01.wav")
const WAVE_SOUND := preload("res://assets/characters/b3313_luigi/sfx/LUIGI_02.wav")
var _visual: Node3D
var _skeleton: Skeleton3D
var _animations: AnimationPlayer
var _right_arm := -1
var _rest_rotation := Quaternion.IDENTITY
var _wave_time := 0.0
var _waving := false
var _audio: AudioStreamPlayer
var _home_position := Vector3.ZERO

func _ready() -> void:
	_home_position = position
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var err := document.append_from_file(MODEL_PATH, state)
	if err != OK:
		push_error("Luigi model could not load: %s" % error_string(err))
		return
	_visual = document.generate_scene(state)
	if _visual == null:
		push_error("Luigi model generated no scene")
		return
	add_child(_visual)
	_visual.scale = Vector3.ONE * 0.55
	_visual.position = Vector3.ZERO
	rotation.y = 0.0
	var mesh := _visual.find_child("Luigi Mesh", true, false) as MeshInstance3D
	if mesh != null:
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as BaseMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as BaseMaterial3D
			material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			material.texture_repeat = false
			if source.resource_name.begins_with("Wing"):
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var wing_color := material.albedo_color
				wing_color.a = 0.0
				material.albedo_color = wing_color
			mesh.set_surface_override_material(surface, material)
	_animations = _visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for candidate in _visual.find_children("*", "Skeleton3D", true, false):
		if candidate.get_bone_count() >= 20:
			_skeleton = candidate
			break
	if _skeleton:
		for index in _skeleton.get_bone_count():
			if _skeleton.get_bone_name(index) == "Right Arm":
				_right_arm = index
				break
	if _animations != null and _animations.has_animation("0E"):
		_animations.play("0E")
		_animations.seek(0.0, true)
		_animations.speed_scale = 0.0
	if _right_arm >= 0:
		_rest_rotation = _skeleton.get_bone_pose_rotation(_right_arm)
	if LuigiUnlock.intro_pending():
		_play_entrance()
	else:
		scale = Vector3.ONE

func _play_entrance() -> void:
	if _animations != null and _animations.has_animation("5B"):
		_animations.speed_scale = 1.0
		_animations.play("5B")
	position = _home_position + Vector3(0, -1.1, 0)
	scale = Vector3.ONE * 0.08
	rotation.z = -0.7
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "position:y", _home_position.y + 3.5, 0.65).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector3.ONE, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "rotation:z", 0.0, 0.7)
	tween.chain().tween_property(self, "position:y", _home_position.y, 0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void:
		_audio.stream = LAND_SOUND
		_audio.play())
	tween.chain().tween_interval(0.25)
	tween.chain().tween_callback(_start_wave)

func _start_wave() -> void:
	if _animations != null and _animations.has_animation("0E"):
		_animations.play("0E")
		_animations.seek(0.0, true)
		_animations.speed_scale = 0.0
	if _right_arm >= 0:
		_rest_rotation = _skeleton.get_bone_pose_rotation(_right_arm)
	_waving = true
	_wave_time = 0.0
	_audio.stream = WAVE_SOUND
	_audio.play()
	LuigiUnlock.finish_intro()

func _process(delta: float) -> void:
	if not _waving or _right_arm < 0 or _skeleton == null:
		return
	_wave_time += delta
	var lift := sin(minf(_wave_time / 0.35, 1.0) * PI * 0.5)
	var angle := -1.0 * lift + 0.35 * sin(_wave_time * 13.0) * lift
	_skeleton.set_bone_pose_rotation(_right_arm, _rest_rotation * Quaternion(Vector3.FORWARD, angle))
	if _wave_time >= 3.0:
		_waving = false
		_skeleton.set_bone_pose_rotation(_right_arm, _rest_rotation)
