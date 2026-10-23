extends Node3D

const WarpScript = preload("res://assets/look_up_warp.gd")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	var surface := MeshInstance3D.new()
	surface.mesh = PlaneMesh.new()
	add_child(surface)
	LibSM64SurfaceHandlerBase.register_object_collision(surface, surface.mesh.get_faces(), surface.global_transform)
	var warp := WarpScript.new()
	surface.add_child(warp)
	warp.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not warp.can_trigger(0, LibSM64.ACT_IDLE, Vector3.UP, true), "zero stars keeps entrance locked")
	check(warp.can_trigger(1, LibSM64.ACT_IDLE, Vector3.UP, true), "one star unlocks demo entrance")
	check(warp.can_trigger(1, LibSM64.ACT_FIRST_PERSON, Vector3.UP, true), "native C-Up look can enter the course")
	check(not warp.can_trigger(0, LibSM64.ACT_FIRST_PERSON, Vector3.UP, true), "native C-Up still requires a star")
	check(not warp.can_trigger(1, LibSM64.ACT_FIRST_PERSON, Vector3.FORWARD, true), "native C-Up must aim upward")
	check(not warp.can_trigger(1, LibSM64.ACT_FIRST_PERSON, Vector3.UP, false), "native C-Up still requires the entrance floor")
	check(not warp.can_trigger(1, LibSM64.ACT_IDLE, Vector3.FORWARD, true), "looking ahead does not warp")
	check(not warp.can_trigger(1, LibSM64.ACT_IDLE, Vector3.DOWN, true), "looking down does not warp")
	check(not warp.can_trigger(1, LibSM64.ACT_FREEFALL, Vector3.UP, true), "airborne Mario cannot enter")
	check(not warp.can_trigger(1, LibSM64.ACT_SWIMMING_END, Vector3.UP, true), "swimming Mario cannot enter")
	check(not warp.can_trigger(1, LibSM64.ACT_IDLE, Vector3.UP, false), "another surface cannot trigger the entrance")
	check(warp._standing_on_surface(Vector3.ZERO), "ray recognizes the specific floor mesh")
	check(not warp._standing_on_surface(Vector3(3, 0, 0)), "outside mesh does not trigger")
	check(not warp._standing_on_surface(Vector3(0, 1, 0)), "above mesh does not count as standing")
	var blocker := MeshInstance3D.new()
	blocker.mesh = PlaneMesh.new()
	blocker.position.y = 0.05
	add_child(blocker)
	LibSM64SurfaceHandlerBase.register_object_collision(blocker, blocker.mesh.get_faces(), blocker.global_transform)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not warp._standing_on_surface(Vector3(0, 0.05, 0)), "a different floor over the warp prevents entry")
	warp.required_stars = 10
	check(not warp.can_trigger(1, LibSM64.ACT_IDLE, Vector3.UP, true), "threshold remains configurable outside the demo")
	var castle := load("res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Interior_ 1F/Peach's Castle Interior 1F/area_1_bake.tscn") as PackedScene
	var instance := castle.instantiate()
	var attached := instance.find_child("WingCapLookUpWarp", true, false)
	check(attached != null, "castle scene contains the entrance trigger")
	if attached != null:
		check(LibSM64SurfaceHandlerBase.find_surface_properties(attached.get_parent()).surface_type == 47, "trigger is attached to the look-up warp surface")
	instance.free()
	print("Look-up warp regression: ", checks, " checks, ", failures, " failures")
	get_tree().quit(1 if failures else 0)
