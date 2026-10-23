@tool
class_name WaterBombCannon3D
extends "res://assets/sm64_object.gd"
## water_bomb_cannon.inc.c: proximity activation and a 70-frame firing cycle.
@export var inactive_variant := false
var state := 0
var firing := 0
var cooldown := 0
var pitch := TAU * 0x1c00 / 65536.0
var target_pitch := pitch
var target_yaw := 0.0
var yaw := 0.0
var recoil := 0.0
var recoil_speed := 0.0
var base: Node3D
var barrel: Node3D
var shots := 0

func _ready() -> void:
	super._ready()
	if not act_enabled:
		return
	yaw = atan2(-global_basis.x.z, global_basis.x.x)
	target_yaw = yaw
	base = preload("res://assets/bob_objects/actor.gd").new()
	add_child(base)
	base.load_bob_actor("cannon_base")
	barrel = preload("res://assets/bob_objects/actor.gd").new()
	add_child(barrel)
	barrel.load_bob_actor("cannon_barrel")
	history.add_visual(base)
	history.add_visual(barrel)
	base.visible = false
	barrel.visible = false

func _tick() -> void:
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	# The source cylinder push applies in every state, without resetting Mario interpolation.
	var offset := mario_position() - global_position
	var lateral := Vector2(offset.x, offset.z).length()
	if absf(offset.y) < 3.0 and lateral < 2.2:
		mario.push_by(Vector3(offset.x, 0, offset.z) * (2.2 - lateral) / 2.2)
	var distance := global_position.distance_to(mario_position()) * LibSM64.scale_factor
	match state:
		0:
			if distance < 2000:
				state = 1
				base.visible = true
				barrel.visible = true
		1:
			if distance > 2500:
				state = 2
			elif not inactive_variant:
				if firing > 0:
					firing -= 1
				else:
					pitch = move_toward(pitch, target_pitch, TAU * 0x80 / 65536.0)
					yaw = rotate_toward(yaw, target_yaw, TAU * 0x100 / 65536.0)
					if is_equal_approx(wrapf(yaw - target_yaw, -PI, PI), 0.0):
						if cooldown > 0:
							cooldown -= 1
						else:
							firing = 70
							cooldown = 60
							target_pitch = TAU * (0x1000 + 0x400 * (SM64RNG.random_u16() & 3)) / 65536.0
							target_yaw = atan2(-global_basis.x.z, global_basis.x.x) + TAU * (-0x2000 + 0x1000 * (SM64RNG.random_u16() % 5)) / 65536.0
							sound(LibSM64.SOUND_OBJ_CANNON4)
		2:
			base.visible = false
			barrel.visible = false
			state = 0
	if state == 1:
		recoil += recoil_speed
		if recoil > 0.0:
			recoil_speed = move_toward(recoil_speed, -5.0, 18.0)
		else:
			recoil = 0.0
			if firing > 0 and recoil_speed == 0.0:
				recoil_speed = 35.0
				_fire()
			elif firing == 0:
				recoil_speed = 0.0
	base.global_transform = Transform3D(Basis(Vector3.UP, yaw), global_position)
	var barrel_basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	barrel.global_transform = Transform3D(barrel_basis, global_position - barrel_basis.y * recoil / LibSM64.scale_factor)

func _fire() -> void:
	var bomb := WaterBomb3D.new()
	bomb.state = WaterBomb3D.State.SHOT_FROM_CANNON
	bomb.mario = mario
	bomb.shot_barrel = barrel
	bomb.interpolate = interpolate
	bomb.shot_direction = Vector3(sin(yaw) * sin(pitch), cos(pitch), cos(yaw) * sin(pitch))
	bomb.position = get_parent().to_local(global_position)
	get_parent().add_child(bomb)
	shots += 1
