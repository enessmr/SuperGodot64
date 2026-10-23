class_name WaterBomb3D
extends "res://assets/sm64_object.gd"
## water_bomb.inc.c; velocities are original units per 30 Hz frame.
enum State { INIT, DROP, EXPLODE, SHOT_FROM_CANNON }
signal burst
@export var state := State.INIT
var owner_spawner: Node
var speed_y := -40.0
var speed := 0.0
var yaw := 0.0
var stretch := 0.0
var stretch_speed := 0.0
var bounces := 0
var grounded := false
var on_ground := false
var timer := 0
var shot_barrel: Node3D
var shot_origin := Vector3.ZERO
var shot_direction := Vector3.FORWARD
var shot_distance := 0.0
var water_provider: Node
var model: Node3D
var shadow: MeshInstance3D
const MASK := 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER

func _ready() -> void:
	super._ready()
	model = preload("res://models/water_bomb.tscn").instantiate()
	add_child(model)
	history.add_visual(model)
	if state != State.SHOT_FROM_CANNON:
		shadow = MeshInstance3D.new()
		var disk := CylinderMesh.new()
		disk.top_radius = 0.6
		disk.bottom_radius = 0.6
		disk.height = 0.005
		shadow.mesh = disk
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0, 0, 0, 0.35)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shadow.material_override = material
		shadow.top_level = true
		add_child(shadow)
	else:
		stretch = 0.7
		shot_origin = global_position
		model.scale.y = 1.7

func _tick() -> void:
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	match state:
		State.INIT:
			speed_y = -40.0
			sound(LibSM64.SOUND_OBJ_SOMETHING_LANDING)
			state = State.DROP
			timer = -1
		State.DROP:
			_drop_tick()
		State.EXPLODE:
			_explode()
		State.SHOT_FROM_CANNON:
			# Cannon shots are intentionally intangible in the decomp.
			if timer > 100:
				queue_free()
			else:
				shot_distance += 100.0 / LibSM64.scale_factor
				global_position = shot_barrel.global_position + shot_barrel.global_basis.y.normalized() * shot_distance if is_instance_valid(shot_barrel) else shot_origin + shot_direction * shot_distance
				model.scale.y = maxf(1.2, model.scale.y - 0.1)
				model.scale.x = 2.0 - model.scale.y
				model.scale.z = model.scale.x
	timer += 1

func _drop_tick() -> void:
	var offset := mario_position() - global_position
	if is_instance_valid(mario) and mario.id >= 0 and (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) == 0 and Vector2(offset.x, offset.z).length() < 1.17 and offset.y >= -1.85 and offset.y <= 0.25:
		if (int(mario.action) & (LibSM64.ACT_FLAG_INTANGIBLE | LibSM64.ACT_FLAG_INVULNERABLE)) == 0:
			mario.take_damage(1, 0, global_position)
		state = State.EXPLODE
	elif is_instance_valid(water_provider) and water_provider.has_method("water_level_at") and global_position.y < water_provider.water_level_at(global_position):
		state = State.EXPLODE
	elif grounded:
		if not on_ground:
			on_ground = true
			bounces += 1
			sound(LibSM64.SOUND_OBJ_WATER_BOMB_BOUNCING if bounces < 3 else LibSM64.SOUND_OBJ_DIVING_IN_WATER)
			yaw = atan2(offset.x, offset.z)
			speed = 10.0
			stretch_speed = -40.0
		stretch_speed += 15.0 - bounces * 2.8
		stretch += stretch_speed * 0.01
		if stretch < -0.8:
			state = State.EXPLODE
		elif stretch > 0.1:
			speed_y = 1.8 * stretch_speed
	else:
		stretch = move_toward(stretch, 0.0, 0.008)
		on_ground = false
	model.scale = Vector3(1.0 - stretch * (4.0 if bounces == 3 else 1.0), 1.0 + stretch, 1.0 - stretch * (4.0 if bounces == 3 else 1.0))
	model.position.y = 40.0 * model.scale.y / LibSM64.scale_factor
	speed_y = maxf(-78.0, speed_y - 4.0)
	var next := global_position + Vector3(sin(yaw) * speed, speed_y, cos(yaw) * speed) / LibSM64.scale_factor
	var floor_query := PhysicsRayQueryParameters3D.create(Vector3(next.x, maxf(next.y, global_position.y) + 0.1, next.z), Vector3(next.x, next.y - 200.0, next.z), MASK)
	var floor_hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, floor_query)
	grounded = false
	if not floor_hit.is_empty():
		if next.y <= floor_hit.position.y and speed_y <= 0.0:
			next.y = floor_hit.position.y
			speed_y = 0.0
			grounded = true
		if shadow:
			shadow.global_position = Vector3(next.x, floor_hit.position.y + 0.01, next.z)
	global_position = next

func _explode() -> void:
	sound(LibSM64.SOUND_OBJ_DIVING_IN_WATER)
	var particles := SM64ParticleSystem.for_node(self)
	if particles:
		particles.emit_water_bomb(global_position)
	if is_instance_valid(owner_spawner):
		owner_spawner.bomb_active = false
	burst.emit()
	queue_free()
