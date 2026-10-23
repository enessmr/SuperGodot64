extends "res://assets/hud_healthbar.gd"

var recovery_sounds := 0

func _play_health_recovery_sound() -> void:
	recovery_sounds += 1
