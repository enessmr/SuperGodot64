extends RefCounted
## Original COL_VERTEX/COL_TRI data, in each prop's native local axes.
const DATA = preload("res://assets/bob_objects/collision.json")
static func mesh_for(kind: String) -> ArrayMesh:
	var data: Dictionary = DATA.data[kind]
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for triangle: Array in data.triangles:
		for index in [triangle[0], triangle[2], triangle[1]]:
			var point: Array = data.vertices[int(index)]
			builder.add_vertex(Vector3(point[0], point[1], point[2]) / LibSM64.scale_factor)
	builder.generate_normals()
	return builder.commit()

static func collider(parent: Node3D, kind: String, no_camera := false) -> MeshInstance3D:
	var surface := MeshInstance3D.new()
	surface.name = "Collision"
	surface.mesh = mesh_for(kind)
	surface.visible = false
	parent.add_child(surface)
	surface.add_to_group("libsm64_surface_objects")
	var component := LibSM64SurfacePropertiesComponent.new()
	component.surface_properties = LibSM64SurfaceProperties.new()
	component.surface_properties.surface_type = 0x76 if no_camera else 0
	surface.add_child(component)
	return surface

static func drop_to_floor(node: Node3D) -> bool:
	if PhysicsSpaceQuery3D.state_for(node) == null:
		return false
	var at := node.global_position
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, Vector3(at.x, -110, at.z), 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit := PhysicsSpaceQuery3D.intersect_ray(node, query)
	if not hit.is_empty() and hit.normal.y > 0:
		node.global_position.y = hit.position.y
		return true
	return false
