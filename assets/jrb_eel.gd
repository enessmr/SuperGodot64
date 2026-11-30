extends "res://assets/sm64_object.gd"

@export var carries_star := false
const ACTOR := preload("res://assets/jrb_actor.gd")
const INTERPOLATOR := preload("res://assets/sm64_visual_interpolator.gd")
var _visual
var _phase := 0.0
var _emerged := false
var _star: PowerStar3D
var _hit_timer := 0

func _ready() -> void:
	super._ready()
	_visual = ACTOR.new()
	_visual.name = "OriginalUnagi"
	add_child(_visual)
	_visual.load_jrb_actor("unagi")
	history.add_visual(_visual)
	if carries_star:
		_star = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
		_star.star_id = 2
		add_child(_star)
		_star.position = Vector3(0, 0, 5.5)
		_star.hide()
		_star.set_physics_process(false)
		_star.area_3d.monitoring = false

func _tick() -> void:
	_hit_timer = maxi(0, _hit_timer - 1)
	_phase += 0.075
	var distance := mario_position().distance_to(global_position)
	if distance < 15.0:
		_emerged = true
	var extension := clampf((_phase if _emerged else 0.0) * 0.8, 0.0, 1.0)
	_visual.visible = extension > 0.0
	_visual.position.z = (extension - 1.0) * 5.0
	_visual.pose(_phase * 12.0)
	if is_instance_valid(_star):
		_star.visible = extension >= 0.9
		_star.set_physics_process(extension >= 0.9)
		_star.area_3d.monitoring = extension >= 0.9
	if _hit_timer == 0 and extension > 0.5 and distance < 2.0:
		mario.take_damage(3, 0, global_position)
		_hit_timer = 45

func _process(delta: float) -> void:
	super._process(delta)
	var alpha := INTERPOLATOR.fraction(accumulator, interpolate)
	_visual.pose(maxf(0.0, (_phase - 0.075) + alpha * 0.075) * 12.0)
