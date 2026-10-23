extends Node

const QUERY_PROBE_SCRIPT: Script = preload("res://tests/physics_query_probe_3d.gd")

func test_direct_space_queries_are_safe_only_in_physics_callbacks() -> void:
	var outside_probe: Node3D = QUERY_PROBE_SCRIPT.new() as Node3D
	add_child(outside_probe)
	var outside_ray: Dictionary = PhysicsSpaceQuery3D.intersect_ray(
		outside_probe,
		PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN)
	)
	var outside_shape: Array[Dictionary] = PhysicsSpaceQuery3D.intersect_shape(
		outside_probe,
		PhysicsShapeQueryParameters3D.new()
	)
	assert(outside_ray.is_empty(), "ray query outside _physics_process must fail closed")
	assert(outside_shape.is_empty(), "shape query outside _physics_process must fail closed")
	assert(PhysicsSpaceQuery3D.state_for(outside_probe) == null, "direct space state is unavailable outside _physics_process")
	outside_probe.free()

	var probe: PhysicsQueryProbe3D = QUERY_PROBE_SCRIPT.new() as PhysicsQueryProbe3D
	add_child(probe)
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = 1
	var floor_shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(4.0, 1.0, 4.0)
	floor_shape.shape = box
	floor_shape.position.y = -0.5
	floor_body.add_child(floor_shape)
	probe.add_child(floor_body)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(0.0, 2.0, 0.0), Vector3(0.0, -2.0, 0.0), 1
	)
	var ray_result: Dictionary = await probe.intersect_ray(ray_query)
	assert(probe.last_query_ran_in_physics_frame, "ray executes from _physics_process")
	assert(probe.last_query_had_valid_space, "ray has a valid world space")
	assert(not ray_result.is_empty(), "physics-callback ray sees a registered collider")
	assert(is_equal_approx(float(ray_result.position.y), 0.0), "ray returns the collider surface position")

	var query_shape: SphereShape3D = SphereShape3D.new()
	query_shape.radius = 0.25
	var shape_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	shape_query.shape = query_shape
	shape_query.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 0.0))
	shape_query.collision_mask = 1
	var shape_result: Array[Dictionary] = await probe.intersect_shape(shape_query, 4)
	assert(probe.last_query_ran_in_physics_frame, "shape executes from _physics_process")
	assert(probe.last_query_had_valid_space, "shape has a valid world space")
	assert(not shape_result.is_empty(), "physics-callback shape query sees the collider")
