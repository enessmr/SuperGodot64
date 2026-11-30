extends "res://assets/sm64_object.gd"

@export var carries_cage := false
var home := Vector3.ZERO
var phase := 0.0
var damage_cooldown := 0
var opacity := 1.0
var visual: Node3D
var cage: Node3D

func _ready() -> void:
	super._ready()
	home = global_position
	visual = preload("res://assets/courtyard_objects/actor.gd").new()
	add_child(visual)
	visual.load_courtyard_actor("boo")
	history.add_visual(visual)
	if carries_cage:
		cage = preload("res://assets/courtyard_objects/actor.gd").new()
		add_child(cage)
		cage.load_courtyard_actor("haunted_cage")
		cage.position.y = -1.1
		history.add_visual(cage)

func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	phase += STEP
	damage_cooldown = maxi(0, damage_cooldown - 1)
	var target := mario_position()
	var horizontal := Vector2(target.x - global_position.x, target.z - global_position.z)
	var home_offset := Vector2(home.x - global_position.x, home.z - global_position.z)
	var mario_forward := Vector2(-cos(mario.face_angle), sin(mario.face_angle))
	var mario_to_boo := -horizontal.normalized()
	var watched := mario_forward.dot(mario_to_boo) > 0.7
	opacity = move_toward(opacity, 0.16 if watched else 1.0, 0.08)
	for mesh in visual.meshes:
		mesh.transparency = 1.0 - opacity
	if not watched and opacity > 0.7 and horizontal.length() < 15.0:
		var direction := home_offset.normalized() if home_offset.length() > 15.0 else horizontal.normalized()
		global_position.x += direction.x * 0.055
		global_position.z += direction.y * 0.055
	elif home_offset.length() > 15.0:
		global_position.x += home_offset.normalized().x * 0.04
		global_position.z += home_offset.normalized().y * 0.04
	global_position.y = home.y + sin(phase * 2.6) * 0.2
	if horizontal.length() > 0.01:
		visual.rotation.y = atan2(horizontal.x, horizontal.y)
	if opacity > 0.7 and horizontal.length() < (1.4 if carries_cage else 0.7) and absf(target.y - global_position.y) < 1.3:
		_interact(target)

func _interact(target: Vector3) -> void:
	if damage_cooldown > 0 or mario.invincibility_time > 0:
		return
	var flags := int(mario.flags)
	var action := int(mario.action)
	if (flags & LibSM64.MARIO_VANISH_CAP) != 0 or (action & LibSM64.ACT_FLAG_INTANGIBLE) != 0:
		return
	if (flags & (LibSM64.MARIO_PUNCHING | LibSM64.MARIO_KICKING)) != 0 or mario.is_spin_punch_active():
		if not carries_cage:
			LibSM64.play_sound(LibSM64.SOUND_OBJ_DYING_ENEMY1, global_position, 1.0, get_instance_id())
			queue_free()
		return
	if (action & LibSM64.ACT_FLAG_AIR) != 0 and mario.velocity.y < 0.0 and target.y > global_position.y:
		mario.velocity.y = 30.0 / (LibSM64.scale_factor * STEP)
		damage_cooldown = 20
		return
	mario.take_damage(2, 0, global_position)
	damage_cooldown = 30
