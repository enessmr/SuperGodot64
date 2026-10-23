extends Coin3D
var formation_spawner: Node3D
var formation_slot := 0

func _ready() -> void:
	moving_coin = false
	coin_amount = 1
	yellow_coin = true
	red_coin = false
	blue_coin = false
	# Original yellow-coin vertices are 64 units high, from Y=0 to Y=64.
	sprite_offset_y = 32.0 / LibSM64.scale_factor
	var texture := sprite_frames_file.get_frame_texture(animationname, 0)
	sprite_pixel_size = 64.0 / (LibSM64.scale_factor * texture.get_height())
	super._ready()

func _mario_in_hitbox() -> bool:
	if not is_instance_valid(_mario) or _mario.id < 0:
		return false
	var pose := _mario._mario_interpolator.mario_state_current
	var mario_position := pose.position + _mario.collision_position_offset if pose != null else _mario.global_position
	var offset := global_position - mario_position
	var mario_height := 100.0 if (_mario.action & LibSM64.ACT_FLAG_SHORT_HITBOX) != 0 else 160.0
	# sYellowCoinHitbox: radius 100, height 64; Mario's radius is 37.
	return Vector2(offset.x, offset.z).length() < 137.0 / LibSM64.scale_factor and offset.y >= -64.0 / LibSM64.scale_factor and offset.y <= mario_height / LibSM64.scale_factor

func _on_used() -> void:
	if is_instance_valid(formation_spawner):
		formation_spawner.mark_collected(formation_slot)
	queue_free()
