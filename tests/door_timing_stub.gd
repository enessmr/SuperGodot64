extends "res://models/Nintendo 64 - Super Mario 64 - Map Objects - Doors/Doors/door.gd"
var destination_requests := 0
var destination_request_tick := -1
func _change_destination() -> void:
	destination_requests += 1
	destination_request_tick = _frame
