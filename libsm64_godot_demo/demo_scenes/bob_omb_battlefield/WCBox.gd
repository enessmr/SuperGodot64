@icon("res://models/WCBox_ICON.svg")
class_name WCBox3D
extends "res://assets/EBox.gd"

@export var cap_time := 60.0
@export var meshwc: MeshInstance3D
@export var cap_block_visual: Node3D

func _ready() -> void:
	cap_kind = 0
	respawnable = true
	respawn_time = 10.0
	super._ready()

func _spawn_contents() -> void:
	_spawn_pickup(_contents_position(), LibSM64.MARIO_WING_CAP, cap_time)
