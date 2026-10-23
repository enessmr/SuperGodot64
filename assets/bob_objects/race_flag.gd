extends "res://assets/sm64_object.gd"
var actor: Node3D
var frame := 0.0
var _previous_frame := 0.0
func _ready() -> void:
	super._ready()
	actor = preload("res://assets/bob_objects/actor.gd").new()
	add_child(actor)
	actor.load_bob_actor("koopa_flag")
	actor.rotation.y = -PI / 2.0
func _tick() -> void:
	_previous_frame = frame
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	frame += 1
func _process(_delta: float) -> void:
	if actor != null:
		actor.pose_between(_previous_frame, frame, History.fraction(accumulator, interpolate))
