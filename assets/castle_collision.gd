extends Node3D
## Original castle_grounds_seg7_collision_level, in the castle model's coordinates.
const DATA = preload("res://assets/castle_collision.json")

func _ready() -> void:
	var batches: Dictionary = {}
	for triangle: Array in DATA.data.triangles:
		var key := Vector2i(int(triangle[0]), int(triangle[1]))
		if not batches.has(key):
			batches[key] = PackedVector3Array()
		# Godot clockwise winding; the native bridge swaps vertices back.
		for index in [triangle[3], triangle[2], triangle[4]]:
			var v: Array = DATA.data.vertices[int(index)]
			batches[key].append(Vector3(v[0], v[1], v[2]) * 0.01)
	for key: Vector2i in batches:
		var mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = batches[key]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var node := MeshInstance3D.new()
		node.name = "Surface_%d_Force_%d" % [key.x, key.y]
		node.mesh = mesh
		node.visible = false
		var component := LibSM64SurfacePropertiesComponent.new()
		component.surface_properties = LibSM64SurfaceProperties.new()
		component.surface_properties.surface_type = key.x
		component.surface_properties.force = key.y
		component.surface_properties.terrain_type = LibSM64.TERRAIN_GRASS
		node.add_child(component)
		# Native water triangles describe water volumes, not solid object floors.
		if key.x == LibSM64.SURFACE_WATER:
			node.set_meta("libsm64_mesh_only", true)
		add_child(node)
		node.add_to_group("libsm64_static_surfaces")
