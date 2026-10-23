class_name PhysicsSpaceQuery3D
extends RefCounted

## Safe entry point for direct 3D physics-space queries.
## Call these methods only from a physics callback, never from a deferred/process call.
static func state_for(node: Node3D) -> PhysicsDirectSpaceState3D:
	if not is_instance_valid(node) or not node.is_inside_tree() or not Engine.is_in_physics_frame():
		return null
	var world: World3D = node.get_world_3d()
	if world == null or not world.space.is_valid():
		return null
	return world.direct_space_state


static func intersect_ray(node: Node3D, query: PhysicsRayQueryParameters3D) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = state_for(node)
	if space == null:
		return {}
	return space.intersect_ray(query)


static func intersect_shape(
	node: Node3D,
	query: PhysicsShapeQueryParameters3D,
	max_results: int = 32
) -> Array[Dictionary]:
	var space: PhysicsDirectSpaceState3D = state_for(node)
	if space == null:
		return []
	return space.intersect_shape(query, max_results)
