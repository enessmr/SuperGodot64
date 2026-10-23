extends Node3D
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func check_world_faces(mesh: MeshInstance3D) -> void:
	var body := mesh.get_node(LibSM64SurfaceHandlerBase.OBJECT_COLLISION_NAME) as StaticBody3D
	var shape := body.get_node("Shape") as CollisionShape3D
	var actual := LibSM64SurfaceHandlerBase.transform_packed_vector3_array((shape.shape as ConcavePolygonShape3D).get_faces(), body.global_transform)
	var expected := LibSM64SurfaceHandlerBase.transform_packed_vector3_array(mesh.mesh.get_faces(), mesh.global_transform, true)
	var matches := actual.size() == expected.size()
	for index in mini(actual.size(), expected.size()):
		matches = matches and actual[index].is_equal_approx(expected[index])
	check(matches, "Godot collision matches every visible vertex including inherited scale/shear")
	check(body.global_basis.get_scale().is_equal_approx(Vector3.ONE), "physics body remains unscaled; scale is baked into faces")
func land_at(mario: LibSM64Mario, position: Vector3) -> float:
	mario.global_position = position
	mario.create()
	mario.action = LibSM64.ACT_FREEFALL
	for frame in 100:
		mario._tick()
	return mario._mario_interpolator.mario_state_current.position.y
func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = floor_box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var statics := LibSM64StaticSurfacesHandler.new()
	add_child(statics)
	statics.load_static_surfaces()
	var moving := LibSM64SurfaceObjectsHandler.new()
	add_child(moving)
	moving.set_physics_process(false)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2, 2, 2)
	mesh.mesh = box
	mesh.position.y = 2
	mesh.scale = Vector3.ONE * 0.5
	add_child(mesh)
	moving.load_surface_object(mesh)
	check_world_faces(mesh)
	check(box.size == Vector3(2, 2, 2), "registration does not change the shared mesh")
	var camera := Node3D.new()
	add_child(camera)
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.camera = camera
	check(is_equal_approx(land_at(mario, Vector3(0, 6, 0)), 2.5), "native Mario lands on scaled top")
	check(is_equal_approx(land_at(mario, Vector3(1.6, 6, 0)), 0.0), "native collision does not extend to unscaled mesh edge")
	mesh.scale = Vector3(2, 0.25, 0.75)
	moving.move_surface_object_now(mesh)
	check_world_faces(mesh)
	check(is_equal_approx(land_at(mario, Vector3(1.5, 6, 0)), 2.25), "runtime nonuniform scaling updates native collision")
	var stable_id := moving.get_surface_object_id(mesh)
	mesh.position.x = 3
	mesh.rotation.y = 0.6
	moving.move_surface_object_now(mesh)
	check(moving.get_surface_object_id(mesh) == stable_id, "rigid movement keeps registration")
	check_world_faces(mesh)
	var parent := Node3D.new()
	parent.scale = Vector3(2, 0.5, 3)
	parent.rotation.y = 0.3
	add_child(parent)
	mesh.reparent(parent, false)
	moving.load_surface_object(mesh)
	mesh.rotation = Vector3(0.2, 0.7, 0.1)
	mesh.scale = Vector3(-0.5, 0.75, 1.25)
	moving.move_surface_object_now(mesh)
	check_world_faces(mesh)
	var override_transform := Transform3D(Basis(Vector3.UP, -0.3).scaled_local(Vector3(0.25, 0.5, 2)), Vector3(8, 3, 0))
	moving.move_surface_object_to(mesh, override_transform)
	var body := mesh.get_node(LibSM64SurfaceHandlerBase.OBJECT_COLLISION_NAME) as StaticBody3D
	check(body.global_position.is_equal_approx(override_transform.origin), "explicit transforms update Godot collision")
	moving.unload_surface_object(mesh)
	check(moving.get_surface_object_id(mesh) == -1 and not moving._baked_bases.has(mesh), "unloading removes native and scale registrations")
	mesh.reparent(self, false)
	mesh.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(-1, 0.5, 2)), Vector3(0, 3, 0))
	mesh.add_to_group("libsm64_static_surfaces")
	statics.load_static_surfaces()
	check_world_faces(mesh)
	check(is_equal_approx(land_at(mario, Vector3(0, 6, 0)), 3.5), "mirrored static scaling preserves floor winding")
	mario.delete()
	moving.delete_all_surface_objects()
	LibSM64Global.terminate()
	print("Surface scale: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
