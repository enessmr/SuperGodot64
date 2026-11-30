extends Node
## Global debug frame stepping. F9 toggles; F advances one physics frame.
## Rendering stays active. Full-game reverse requires simulation snapshots.
var active := false
var _stepping := false
var _pause_queued := false
var _previous_time_scale := 1.0
var _scene_id := 0
var _audio_states: Dictionary = {}
var _hint: Label
signal mode_changed(enabled: bool)
signal frame_advanced

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 1000000
	set_process_input(OS.is_debug_build())
	set_physics_process(OS.is_debug_build())
	var canvas := CanvasLayer.new()
	canvas.layer = 120
	add_child(canvas)
	_hint = Label.new()
	_hint.position = Vector2(12, 12)
	_hint.text = "FRAME STEP   F: advance   F9: resume"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.hide()
	canvas.add_child(_hint)

func _input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_pressed(): return
	if event is InputEventKey and event.keycode == KEY_F9:
		if set_active(not active): get_viewport().set_input_as_handled()
	elif active and InputMap.has_action(&"pause_frame_advance") and event.is_action_pressed(&"pause_frame_advance", false, true):
		step_forward()
		get_viewport().set_input_as_handled()

func set_active(value: bool) -> bool:
	if value == active: return true
	if value:
		if not OS.is_debug_build() or get_tree().paused or get_tree().current_scene == null:
			return false
		_previous_time_scale = Engine.time_scale
		_scene_id = get_tree().current_scene.get_instance_id()
		_pause_audio()
		Engine.time_scale = 0.0
		get_tree().paused = true
	else:
		Engine.time_scale = _previous_time_scale
		get_tree().paused = false
		for audio in _audio_states:
			if is_instance_valid(audio): audio.stream_paused = _audio_states[audio]
		_audio_states.clear()
	active = value
	_stepping = false
	_pause_queued = false
	_hint.visible = active
	mode_changed.emit(active)
	return true

func _pause_audio() -> void:
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for audio in get_tree().root.find_children("*", kind, true, false):
			_audio_states[audio] = audio.stream_paused
			audio.stream_paused = true

func step_forward() -> bool:
	if not active or _stepping: return false
	_stepping = true
	Engine.time_scale = _previous_time_scale
	get_tree().paused = false
	return true

func _physics_process(_delta: float) -> void:
	if not active: return
	var scene := get_tree().current_scene
	if scene == null or scene.get_instance_id() != _scene_id:
		set_active(false)
		return
	if _stepping and not _pause_queued:
		_pause_queued = true
		# Finish the complete physics tick, including its timers and deferred work.
		_finish_step.call_deferred()

func _finish_step() -> void:
	if not active or not _stepping: return
	get_tree().paused = true
	Engine.time_scale = 0.0
	_stepping = false
	_pause_queued = false
	frame_advanced.emit()

func _exit_tree() -> void:
	if active:
		Engine.time_scale = _previous_time_scale
		get_tree().paused = false
