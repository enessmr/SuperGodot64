extends "res://assets/sm64_object.gd"

signal opened(chest_number: int)
const ACTOR := preload("res://assets/jrb_actor.gd")
@export_range(1, 4) var chest_number := 1
var active := false
var _lid: Node3D
var _open_angle := 0.0
var _touching := false

func _ready() -> void:
	super._ready()
	var base := ACTOR.new()
	base.name = "OriginalChestBase"
	add_child(base)
	base.load_jrb_actor("treasure_chest_base")
	_lid = Node3D.new()
	_lid.name = "HingedLid"
	_lid.position = Vector3(0, 1.02, -0.76)
	add_child(_lid)
	var lid_visual := ACTOR.new()
	lid_visual.name = "OriginalChestLid"
	_lid.add_child(lid_visual)
	lid_visual.load_jrb_actor("treasure_chest_lid")
	history.add_visual(_lid)

func _tick() -> void:
	# The original lid opens 0x200 angle units per tick to -90 degrees, then
	# closes four times faster when a wrong answer resets the sequence.
	_lid.rotation.x = move_toward(_lid.rotation.x, -PI / 2.0 if active else 0.0, PI / 64.0 if active else PI / 16.0)
	if active or not is_instance_valid(mario):
		return
	var touching := _can_open_from(mario_position(), mario.face_angle)
	if touching and not _touching:
		opened.emit(chest_number)
	_touching = touching

func _can_open_from(world_position: Vector3, facing_angle: float) -> bool:
	var offset := world_position - global_position
	var close := Vector2(offset.x, offset.z).length() < 1.6 and absf(offset.y) < 1.8
	var front := global_basis.z
	var facing := Vector3(offset.x, 0, offset.z).normalized().dot(front) > 0.4
	# The native chest also checks Mario's heading. Standing in front of a
	# chest while looking away must not open it.
	var mario_forward := Vector3(sin(facing_angle), 0.0, cos(facing_angle))
	facing = facing and mario_forward.dot(-front) > cos(3.0 * PI / 8.0)
	return close and facing
