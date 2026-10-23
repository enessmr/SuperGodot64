@tool
extends Node3D

## Outline model: red, green, blue, yellow branches in decomp geo order.
## Locked cap blocks select their cap color; yellow is not an empty state.
@export_enum("Wing:0", "Metal:1", "Vanish:2") var cap_kind := 0
@export var is_empty := true

@onready var _branches: Array[Node3D] = [
	$Node0_culling/Node1_shadow/Node2_switch/Node3_display/Node4_display,
	$Node0_culling/Node1_shadow/Node2_switch/Node3_display/Node5_display,
	$Node0_culling/Node1_shadow/Node2_switch/Node3_display/Node6_display,
	$Node0_culling/Node1_shadow/Node2_switch/Node3_display/Node7_display,
]

func _ready() -> void:
	$Mesh0.set_process(false)
	update_display()

func tick() -> void:
	# bhvRotatingExclamationMark: oFaceAngleYaw += 0x800.
	$Mesh0.rotation.y += TAU * 0x800 / 65536.0

func set_empty(value: bool) -> void:
	is_empty = value
	update_display()

func set_cap_kind(value: int) -> void:
	cap_kind = clampi(value, 0, 2)
	update_display()

func update_display() -> void:
	if _branches.is_empty():
		return
	var display_index := clampi(cap_kind, 0, 2)
	for index in _branches.size():
		_branches[index].visible = index == display_index
