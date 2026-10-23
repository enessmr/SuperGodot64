extends Node3D
const DATA = preload("res://assets/castle_collision.json")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	var level := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().physics_frame
	await get_tree().physics_frame
	var root: Node3D = level.get_node("castleSCALEVERTEX")
	var collision := root.get_node("CastleCollision")
	var flags := root.find_children("0x37_Castle_Flag*", "Node3D", true, false)
	check(flags.size() == 4, "actual exterior contains all four castle flags")
	for flag in flags:
		check(flag.get_script() == preload("res://assets/castle_flag.gd"), "actual exterior flag has its waving behavior attached")
		if flag.get_script() == preload("res://assets/castle_flag.gd"):
			check(flag.actor.is_visible_in_tree() and flag.actor.meshes.size() == 5, "actual exterior renders all five flag segments")
	var triangle_count := 0
	var types: Dictionary = {}
	for node: MeshInstance3D in collision.get_children():
		triangle_count += node.mesh.get_faces().size() / 3
		var properties := LibSM64SurfaceHandlerBase.find_surface_properties(node)
		types[properties.surface_type] = true
		check(not node.visible, "collision geometry stays invisible")
		check(properties.surface_type == LibSM64.SURFACE_WATER or LibSM64SurfaceHandlerBase.object_collision_rid(node).is_valid(), "solid source surfaces are registered for Godot object queries")
	check(triangle_count == 879 and DATA.data.vertices.size() == 490, "all original castle collision vertices and triangles are loaded")
	check(types.has(LibSM64.SURFACE_HANGABLE) and types.has(LibSM64.SURFACE_VERY_SLIPPERY) and types.has(LibSM64.SURFACE_FLOWING_WATER), "native ceiling, slippery and current surface types survive extraction")
	check(not level.get_node("Mesh12").is_in_group("libsm64_static_surfaces"), "legacy collision proxy is excluded")
	var samples := 0
	for triangle: Array in DATA.data.triangles:
		if int(triangle[0]) != LibSM64.SURFACE_DEFAULT:
			continue
		var points: Array[Vector3] = []
		for i in range(2,5):
			var v: Array = DATA.data.vertices[int(triangle[i])]
			points.append(root.to_global(Vector3(v[0],v[1],v[2]) * 0.01))
		var normal := (points[1]-points[0]).cross(points[2]-points[0])
		if normal.length() < 4 or normal.normalized().y < 0.99:
			continue
		var center := (points[0]+points[1]+points[2]) / 3.0
		var query := PhysicsRayQueryParameters3D.create(center+Vector3.UP*0.02, center-Vector3.UP*0.02, LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		check(not hit.is_empty() and hit.position.distance_to(center) < 0.005, "Godot terrain matches source triangle at %s" % center)
		samples += 1
		if samples == 12:
			break
	check(samples == 12, "terrain sampling covers twelve original flat floors")
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	check(mario.id >= 0, "Mario initializes on the original collision")
	print("Castle collision: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
