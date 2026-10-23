class_name WaterBombSpawner3D
extends "res://assets/sm64_object.gd"
@export_range(0, 255) var radius_parameter := 15
var bomb_active := false
var time_to_spawn := 0
var spawned: WaterBomb3D

func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var offset := mario_position() - global_position
	if bomb_active or Vector2(offset.x, offset.z).length() * LibSM64.scale_factor >= 50 * radius_parameter + 200 or offset.y * LibSM64.scale_factor >= 1000:
		return
	if time_to_spawn > 0:
		time_to_spawn -= 1
		return
	spawned = WaterBomb3D.new()
	spawned.mario = mario
	spawned.owner_spawner = self
	spawned.interpolate = interpolate
	var state := mario._mario_interpolator.mario_state_current
	var native_forward := state.forward_velocity * LibSM64.scale_factor * STEP if state else 0.0
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	spawned.position = get_parent().to_local(mario_position() + forward * ((28.0 * native_forward + 100.0) / LibSM64.scale_factor))
	spawned.position.y = get_parent().to_local(global_position + Vector3.UP * 20.0).y
	get_parent().add_child(spawned)
	bomb_active = true
	time_to_spawn = SM64RNG.random_linear_offset(0, 50)
