extends "res://assets/sm64_object.gd"
## bowling_ball.inc.c: native sprite height, gravity, slope acceleration and path turns.
const PATHS = preload("res://assets/bob_objects/placements.json")
const MASK := 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
var path_index := 0
var pit := false
var waypoint := 1
var speed := 20.0
var heading := -PI / 2.0
var velocity_y := 0.0
var age := 0
var home := Vector3.ZERO
var visual: Node3D
var waypoints: Array[Vector3] = []
var damage_cooldown := 0
# Koopa's race avoidance consumes world-space velocity in metres/second.
var velocity: Vector3:
	get:
		return Vector3(sin(heading) * speed, velocity_y, cos(heading) * speed) / (LibSM64.scale_factor * STEP)
func _ready() -> void:
	super._ready()
	add_to_group("bowling_balls")
	home = global_position
	visual = preload("res://assets/bob_objects/actor.gd").new()
	add_child(visual)
	visual.load_bob_actor("bowling_ball")
	visual.position.y = 1.3 # oGraphYOffset; the simulation origin is on the floor.
	history.add_visual(visual)
	if not pit:
		for point in PATHS.data.paths["bob_seg7_metal_ball_path%d" % path_index]:
			waypoints.append(Vector3(-point[2], point[1], point[0]) * 0.01)
		var toward := waypoints[1] - global_position
		heading = atan2(toward.x, toward.z)
	else:
		speed = 0.0
func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL or PhysicsSpaceQuery3D.state_for(self) == null:
		return
	age += 1
	var gravity := 12.0 if pit else 5.5
	var horizontal := Vector3(sin(heading), 0, cos(heading)) * speed
	var target := global_position + horizontal * 0.01
	var query := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 0.37, Vector3(target.x, -110, target.z), MASK)
	var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, query)
	velocity_y = maxf(-75.0, velocity_y - gravity)
	var landed := false
	if not floor_hit.is_empty():
		var floor_y: float = floor_hit.position.y
		var normal: Vector3 = floor_hit.normal
		if target.y + velocity_y * 0.01 <= floor_y:
			landed = velocity_y < -17.5
			target.y = floor_y
			velocity_y = -velocity_y * 0.5 if landed else 0.0
		else:
			target.y += velocity_y * 0.01
		if target.y - floor_y < 0.37:
			var slope := Vector3(normal.x, 0, normal.z)
			horizontal += slope * slope.length_squared() * gravity * 2.0
			if not horizontal.is_zero_approx():
				heading = atan2(horizontal.x, horizontal.z)
				speed = horizontal.length()
			if pit and is_zero_approx(normal.x) and is_zero_approx(normal.z):
				speed = 28.0
	else:
		target.y += velocity_y * 0.01
	var wall_query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3, Vector3(target.x, global_position.y + 0.3, target.z), MASK)
	var wall := PhysicsSpaceQuery3D.intersect_ray(self, wall_query)
	if not wall.is_empty() and absf(wall.normal.y) < 0.5:
		var reflected := horizontal.bounce(wall.normal)
		heading = atan2(reflected.x, reflected.z)
		target.x = global_position.x
		target.z = global_position.z
	global_position = target
	if landed:
		sound(LibSM64.SOUND_GENERAL_QUIET_POUND1_LOWPRIO)
	if not pit:
		_follow_path()
		speed = minf(70, speed)
	visual.visible = global_position.distance_to(mario_position()) < (30.0 if pit else 40.0)
	damage_cooldown = maxi(0, damage_cooldown - 1)
	var offset := mario_position() - global_position
	if damage_cooldown == 0 and offset.y > -1.6 and offset.y < 1.5 and Vector2(offset.x, offset.z).length() < 1.37:
		mario.take_damage(2, 0, global_position)
		damage_cooldown = 30
	if global_position.y < -110:
		queue_free()
func _follow_path() -> void:
	if waypoint >= waypoints.size():
		queue_free()
		return
	var previous := waypoints[waypoint - 1]
	var next := waypoints[waypoint]
	var segment := Vector2(next.x - previous.x, next.z - previous.z)
	var remaining := Vector2(next.x - global_position.x, next.z - global_position.z)
	if remaining.dot(segment) <= 0:
		waypoint += 1
		if waypoint >= waypoints.size():
			queue_free()
			return
		next = waypoints[waypoint]
	var toward := next - global_position
	heading = rotate_toward(heading, atan2(toward.x, toward.z), TAU * 0x400 / 65536.0)
