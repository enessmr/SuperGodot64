extends "res://assets/sm64_object.gd"

const ACTOR := preload("res://assets/jrb_actor.gd")
const INTERPOLATOR := preload("res://assets/sm64_visual_interpolator.gd")
var _visual
var _action := 0 # 0 closes, 1 opens.
var _action_frame := 0
var _tangible := false
var _hit_cooldown := 0

func _ready() -> void:
	super._ready()
	_visual = ACTOR.new()
	_visual.name = "OriginalClamShell"
	add_child(_visual)
	_visual.load_jrb_actor("clam_shell")
	_visual.scale.y *= 1.5 # bhv_clam_loop stretches the original model vertically.
	_visual.pose_animation(0, 0.0)
	history.add_visual(_visual)

func _tick() -> void:
	_hit_cooldown = maxi(0, _hit_cooldown - 1)
	_action_frame += 1
	if _action == 0:
		_visual.pose_animation(0, minf(float(_action_frame), 29.0))
		if _action_frame >= 25:
			_tangible = true
		if _action_frame > 150 and mario_position().distance_to(global_position) < 5.0:
			_action = 1
			_action_frame = 0
	else:
		_visual.pose_animation(1, minf(float(_action_frame), 59.0))
		if _action_frame >= 30:
			_tangible = false
		if _action_frame > 150:
			_action = 0
			_action_frame = 0
	var offset := mario_position() - global_position
	if _hit_cooldown == 0 and _tangible and Vector2(offset.x, offset.z).length() < 1.5 and absf(offset.y) < 1.2:
		mario.take_damage(2, 0, global_position)
		_hit_cooldown = 45

func _process(delta: float) -> void:
	super._process(delta)
	var alpha := INTERPOLATOR.fraction(accumulator, interpolate)
	_visual.pose_animation(_action, maxf(0.0, float(_action_frame - 1) + alpha))
