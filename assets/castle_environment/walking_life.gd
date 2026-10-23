extends "res://assets/bob_objects/prop.gd"
## Walking 1-Up produced by the nonexplosive triplet butterflies.
func _tick_life() -> void:
	if age > 38 and contact(0.67,0.3):
		collect_life()
		return
	velocity_y = maxf(-0.75,velocity_y-0.03)
	var forward := 0.02
	if age <= 38:
		if age <= 5: velocity_y = 0.4
		else:
			life_pitch -= PI/8.0
			velocity_y = cos(life_pitch)*0.3+0.02
		forward = -sin(life_pitch)*0.3 if age > 5 else 0.0
		if age > 18:
			var particles := SM64ParticleSystem.for_node(self)
			if particles: particles.emit_sparkle_spawn(global_position)
	var next := global_position+Vector3(sin(life_heading)*forward,velocity_y,cos(life_heading)*forward)
	var query := PhysicsRayQueryParameters3D.create(next+Vector3.UP*0.37,next-Vector3.UP*50.0,1|LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit := PhysicsSpaceQuery3D.intersect_ray(self,query)
	if not hit.is_empty() and next.y < hit.position.y:
		next.y = hit.position.y
		velocity_y = 0
	global_position = next
	if age > 339:
		visual.visible = (age&1) == 0
		if age > 369: queue_free()
	if global_position.distance_to(mario_position()) > 30.0: queue_free()
