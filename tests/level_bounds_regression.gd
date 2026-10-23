extends Node3D
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
	else:
		print("PASS: ", message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2, 1, 2)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var plane := DeathPlane3D.new()
	plane.mesh = box
	plane.position.y = -20
	plane.infinite_plane = true
	add_child(plane)
	plane.set_physics_process(false)
	# Legacy scenes can accidentally tag the trigger as both surface kinds.
	plane.add_to_group("libsm64_static_surfaces")
	plane.add_to_group("libsm64_surface_objects")
	var statics := LibSM64StaticSurfacesHandler.new()
	add_child(statics)
	statics.load_static_surfaces()
	var objects := LibSM64SurfaceObjectsHandler.new()
	add_child(objects)
	objects.load_all_surface_objects()
	check(objects.get_surface_object_id(plane) == -1, "death-plane box does not register native solid collision")
	check(plane.native_fall_floor_faces().size() == 6, "native backing floor has only two horizontal triangles")
	var mario := LibSM64Mario.new()
	mario.position = Vector3(0, 0.1, 0)
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "Mario creates on the small real floor")
	if mario.id < 0:
		get_tree().quit(1)
		return
	mario.action = LibSM64.ACT_FREEFALL
	mario.velocity = Vector3(0, 0, 12)
	mario.forward_velocity = 12
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var pose: LibSM64MarioState
	for frame in 20:
		pose = LibSM64.mario_tick(mario.id, inputs)[0]
	check(Vector2(pose.position.x, pose.position.z).length() > 2, "Mario travels past the terrain edge instead of hitting an invisible wall")
	check(pose.position.y < -1, "Mario falls freely outside the terrain footprint")
	# The invisible box sides must also be absent from Godot collision.
	await get_tree().physics_frame
	var ray := PhysicsRayQueryParameters3D.create(Vector3(-2, -20, 0), Vector3(2, -20, 0), LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	check(PhysicsSpaceQuery3D.intersect_ray(mario, ray).is_empty(), "death-plane box has no Godot collision walls")
	mario.delete()
	LibSM64Global.terminate()
	print("LEVEL BOUNDS REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
