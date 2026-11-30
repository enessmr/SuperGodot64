extends Node3D

@export var mission_star_id := 8

func _ready() -> void:
	if not SaveManager.purple_switch_enabled() or CustomGlobals.selected_star_id != mission_star_id:
		queue_free()
