extends "res://assets/sm64_object.gd"
var path_index := 0
var timer := 0
var period := 128
var spawned := 0
func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var distance := global_position.distance_to(mario_position())
	if timer % period == 0 and distance > 10.0 and distance < (70.0 if path_index == 0 else 60.0) and mario_position().y <= global_position.y and SM64RNG.random_float() < 0.5:
		var ball := preload("res://assets/bob_objects/rolling_ball.gd").new()
		ball.path_index = path_index
		ball.mario = mario
		ball.position = global_position
		get_tree().current_scene.add_child(ball)
		spawned += 1
	timer = (timer + 1) % 256
