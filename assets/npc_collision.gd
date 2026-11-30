extends RefCounted
## Native cur_obj_push_mario_away_from_cylinder for scripted NPCs.

static func push_mario(mario: LibSM64Mario, center: Vector3, radius: float, height: float) -> void:
	if not is_instance_valid(mario) or mario.id < 0 or mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var feet := mario.global_position - mario.collision_position_offset
	if absf(feet.y - center.y) >= height:
		return
	var separation := Vector2(feet.x - center.x, feet.z - center.z)
	if separation.length_squared() >= radius * radius:
		return
	var away := separation.normalized() if separation.length_squared() > 0.000001 else Vector2(sin(mario.face_angle + PI), cos(mario.face_angle + PI))
	var correction := Vector3(center.x + away.x * radius - feet.x, 0.0, center.z + away.y * radius - feet.z)
	mario.push_by(correction)
