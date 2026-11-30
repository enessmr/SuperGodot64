extends "res://assets/sm64_object.gd"

signal pressed
signal expired
@export var timer_ticks := 0
var _pressed := false
var _remaining_ticks := 0
var _waiting_for_release := false
var _switch_visual: Node3D
var _animation: AnimationPlayer

func _ready() -> void:
	super._ready()
	# Use the short-handle purple switch already used in Bob-omb Battlefield.
	# Its source scene includes the proper model, collision surfaces and press
	# animations; only its original MarioRB-specific trigger script is bypassed.
	_switch_visual = preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Purple Switch/Purple Switch/purpleswitch.tscn").instantiate() as Node3D
	_switch_visual.name = "BobombPurpleSwitch"
	_switch_visual.set_script(null)
	add_child(_switch_visual)
	_animation = _switch_visual.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if is_instance_valid(_animation):
		_animation.play("rest")

func _tick() -> void:
	var offset := to_local(mario_position())
	var standing_on_switch := absf(offset.x) < 1.275 and absf(offset.z) < 1.275 and offset.y >= -0.15 and offset.y < 0.65
	if _pressed and timer_ticks > 0:
		_remaining_ticks -= 1
		if _remaining_ticks > 0:
			sound(LibSM64.SOUND_GENERAL2_SWITCH_TICK_FAST if _remaining_ticks > 40 else LibSM64.SOUND_GENERAL2_SWITCH_TICK_SLOW)
		else:
			_pressed = false
			_waiting_for_release = true
			expired.emit()
		return
	if _waiting_for_release:
		if not standing_on_switch:
			_waiting_for_release = false
			_play_switch_animation("release", "rest")
		return
	if not standing_on_switch:
		if _pressed:
			_pressed = false
			_play_switch_animation("release", "rest")
		return
	if not _pressed and mario.action in [LibSM64.ACT_GROUND_POUND_LAND, LibSM64.ACT_IDLE, LibSM64.ACT_WALKING, LibSM64.ACT_HOLD_IDLE, LibSM64.ACT_HOLD_WALKING]:
		_pressed = true
		_remaining_ticks = timer_ticks
		_play_switch_animation("press", "press_rest")
		sound(LibSM64.SOUND_GENERAL2_PURPLE_SWITCH)
		pressed.emit()

func _play_switch_animation(first: String, after: String) -> void:
	if not is_instance_valid(_animation) or not _animation.has_animation(first):
		return
	_animation.play(first)
	_animation.animation_finished.connect(func(_name: StringName) -> void:
		if is_instance_valid(_animation) and _animation.has_animation(after):
			_animation.play(after)
	, CONNECT_ONE_SHOT)
