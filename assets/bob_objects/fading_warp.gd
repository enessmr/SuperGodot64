extends "res://assets/sm64_object.gd"
## bhvFadingWarp: invisible paired warp, activated when Mario comes to rest.
var destination: Node3D
var locked := false
var warping := false
var timer := 0

func _tick() -> void:
	if not is_instance_valid(destination):
		return
	var offset := mario_position() - global_position
	var nearby := Vector2(offset.x, offset.z).length() < 1.22 and offset.y > -1.6 and offset.y < 0.5
	if locked:
		if not nearby and not warping:
			locked = false
		return
	if warping:
		timer += 1
		mario.alpha_set(absf(float(timer - 20)) / 20.0)
		if timer == 20:
			destination.locked = true
			mario.teleport(destination.global_position)
			mario.set_angle(destination.global_basis.get_rotation_quaternion())
			mario.velocity = Vector3.ZERO
			mario.action = LibSM64.ACT_TELEPORT_FADE_IN
		if timer >= 40:
			mario.alpha_reset()
			warping = false
		return
	if nearby and mario.play_mode == LibSM64Mario.PlayMode.NORMAL and mario.action in [LibSM64.ACT_IDLE, LibSM64.ACT_CROUCHING, LibSM64.ACT_PANTING]:
		warping = true
		timer = 0
		destination.locked = true
		mario.action = LibSM64.ACT_TELEPORT_FADE_OUT
