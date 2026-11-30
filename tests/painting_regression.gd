extends Node

const PAINTING = preload("res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Interior_ 1F/Peach's Castle Interior 1F/csg_baked_mesh_instance_3d.gd")
var checks := 0
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	var painting = PAINTING.new()
	painting.auto_enter = false
	get_tree().root.add_child(painting)
	painting.set_process(false)
	check(painting.vertex_count == 157, "Original painting vertex count")
	check(painting.triangle_count == 264, "Original painting triangle count")
	check(is_equal_approx(painting.mesh.get_aabb().size.x, 6.14) and is_equal_approx(painting.mesh.get_aabb().size.y, 6.14) and painting.mesh.get_aabb().size.z <= 0.00002, "Full original painting dimensions")
	painting._start_passive_ripple_center()
	check(is_equal_approx(painting.calculate_ripple_at_point(3.07, 3.07), 0.2), "Passive magnitude converts 20 N64 units to 0.2")
	check(is_zero_approx(painting.calculate_ripple_at_point(0, 0)), "Wave waits for propagation")
	painting._update_ripple(1.0 / 30.0)
	check(is_equal_approx(painting.ripple_timer, 1.0), "One decomp tick per 1/30 second")
	check(is_equal_approx(painting.curr_ripple_mag, 0.2 * 0.9608), "Original passive decay")
	var expected := 0.2 * 0.9608 * cos(0.24 * TAU)
	check(is_equal_approx(painting.calculate_ripple_at_point(3.07, 3.07), expected), "Original passive wave frequency")
	var mag: float = painting.curr_ripple_mag
	painting._start_passive_ripple_center()
	painting._update_ripple(1.0 / 60.0)
	painting._update_ripple(1.0 / 60.0)
	check(is_equal_approx(painting.curr_ripple_mag, mag), "Decay independent of render rate")
	painting._rebuild_ripple_mesh()
	var arrays: Array = painting.mesh.surface_get_arrays(0)
	var fixed_count := 0
	var edges_fixed := true
	var bounded := true
	for i in range(painting.vertex_count):
		if painting.vertex_movable[i] == 0:
			fixed_count += 1
			edges_fixed = edges_fixed and is_zero_approx(arrays[Mesh.ARRAY_VERTEX][i].z)
		bounded = bounded and absf(arrays[Mesh.ARRAY_VERTEX][i].z) <= 0.2
	check(fixed_count > 0 and edges_fixed, "Original border remains fixed")
	check(bounded, "Displacement stays within passive amplitude")
	painting.curr_ripple_mag = 0.0
	painting._rebuild_ripple_mesh()
	arrays = painting.mesh.surface_get_arrays(0)
	var facing := true
	for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
		facing = facing and normal.z > 0.999
	check(facing, "Ripple normals preserve static front face")
	painting.mario_local_y = 1.0
	check(is_equal_approx(painting._mario_painting_y(), 1.5), "Origin uses decomp's 50-unit height offset")
	painting._start_entry_ripple()
	check(is_equal_approx(painting.curr_ripple_mag, 0.8), "Entry amplitude is 80 N64 units")
	check(is_equal_approx(painting.curr_ripple_rate, 0.14) and is_equal_approx(painting.dispersion_factor, 0.3), "Original entry frequency and propagation")
	painting.reset_painting()
	var mario := Node3D.new()
	get_tree().root.add_child(mario)
	painting.mario = mario
	var action_mario := LibSM64Mario.new()
	painting.mario = action_mario
	check(painting._can_enter_painting(), "tangible Mario can enter a painting")
	action_mario._action = LibSM64.ACT_EXIT_AIRBORNE
	check(not painting._can_enter_painting(), "star ejection cannot re-enter a painting")
	action_mario._action = LibSM64.ACT_IDLE
	CustomGlobals._exit_in_progress = true
	check(not painting._can_enter_painting(), "painting entry is locked during course exit")
	CustomGlobals._exit_in_progress = false
	painting.mario = mario
	mario.position = Vector3(3, 1, 0.5)
	painting._process(0.0)
	check(painting.state == painting.PaintingState.RIPPLE and is_equal_approx(painting.curr_ripple_mag, 0.2), "Approaching starts passive ripple rather than entry ripple")
	painting._process(5.0)
	check(painting.state == painting.PaintingState.IDLE, "Proximity ripple decays to idle")
	arrays = painting.mesh.surface_get_arrays(0)
	var flat := true
	for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		flat = flat and is_zero_approx(vertex.z)
	check(flat, "Painting becomes flat when ripple stops")
	painting._process(0.1)
	check(painting.state == painting.PaintingState.IDLE, "Standing nearby does not restart ripple")
	mario.position.z = 2.0
	painting._process(0.0)
	mario.position.z = 0.5
	painting._process(0.0)
	check(painting.state == painting.PaintingState.RIPPLE, "Reapproaching starts another ripple")
	# Front-face swept body contact, including fast/diagonal movement and frame edges.
	painting.reset_painting()
	check(painting._body_enters_painting(Vector3(3, 2, -1), Vector3(3, 2, 1), true), "Fast crossing cannot skip the front trigger")
	check(painting._body_enters_painting(Vector3(3, 2, 0.3), Vector3(3, 2, 0.5), true), "Mario body contacts before feet reach the plane")
	check(not painting._body_enters_painting(Vector3(3, 2, 0.3), Vector3(3, 2, 0.2), true), "Moving away does not enter")
	check(painting._body_enters_painting(Vector3(3, 2, 0.1), Vector3(3, 2, -1), true), "Back-to-front crossing enters")
	check(painting._body_enters_painting(Vector3(3, 2, -0.1), Vector3.ZERO, false), "Initial backside overlap enters")
	check(not painting._body_enters_painting(Vector3(3, 2, -0.3), Vector3(3, 2, -0.2), true), "Moving away from backside does not enter")
	check(not painting._body_enters_painting(Vector3(3, 2, 0.3), Vector3(3, 2, 0.3), true), "Stationary nearby Mario does not enter repeatedly")
	check(not painting._body_enters_painting(Vector3(-0.1, 2, -1), Vector3(-0.1, 2, 1), true), "Left frame outside is not a hit")
	check(not painting._body_enters_painting(Vector3(6.24, 2, -1), Vector3(6.24, 2, 1), true), "Right frame outside is not a hit")
	check(not painting._body_enters_painting(Vector3(3, -0.1, -1), Vector3(3, -0.1, 1), true), "Below frame is not a hit")
	check(not painting._body_enters_painting(Vector3(3, 6.24, -1), Vector3(3, 6.24, 1), true), "Above frame is not a hit")
	check(not painting._body_enters_painting(Vector3(3, 2, -1), Vector3(-3, 2, 1), true), "Diagonal sweep tests bounds at contact rather than end position")
	check(painting._body_enters_painting(Vector3(8, 2, -1), Vector3(3, 2, 1), true), "Diagonal sweep keeps valid contact even if end is outside")
	painting.scale.z = 2.0
	check(not painting._body_enters_painting(Vector3(3, 2, 0.2), Vector3(3, 2, 0.5), true), "Contact radius respects painting scale")
	check(painting._body_enters_painting(Vector3(3, 2, 0.18), Vector3(3, 2, 0.5), true), "Scaled painting still accepts front contact")
	painting.scale.z = 1.0
	mario.position = Vector3(3, -0.5, 0.3)
	painting._process(0.0)
	check(painting.is_in_entry_zone, "Mario body can overlap painting even with feet below its bottom")
	painting.reset_painting()
	mario.position = Vector3(3, 1, -0.5)
	painting._process(0.0)
	check(painting.is_inside and painting.is_in_entry_zone, "Painting backside triggers entry")
	for i in range(4):
		var packed: PackedScene = load("res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Interior_ 1F/Peach's Castle Interior 1F/painting_%d.tscn" % i)
		var scene := packed.instantiate()
		var path := "Node0_root/Node1_scale/Mesh3" if i == 0 else "Node0_root2/Node1_scale/Mesh3"
		var controller = scene.get_node(path)
		check(is_equal_approx(controller.passive_ripple_magnitude, 0.2) and is_equal_approx(controller.entry_ripple_magnitude, 0.8) and is_equal_approx(controller.passive_dispersion_factor, 0.4) and is_equal_approx(controller.entry_dispersion_factor, 0.3), "Painting %d inherits decomp ripple settings" % i)
		get_tree().root.add_child(scene)
		controller.set_process(false)
		check(controller.mesh.get_surface_count() == 1 and controller.vertex_count == 157, "Painting %d builds original ripple geometry on ready" % i)
		check(controller.get_active_material(0) != null, "Painting %d keeps its image material" % i)
		check(is_equal_approx(controller.mesh.get_aabb().size.x, controller.painting_width) and is_equal_approx(controller.mesh.get_aabb().size.y, controller.painting_height), "Painting %d geometry follows its configured bounds" % i)
		scene.free()
	painting.free()
	mario.free()
	action_mario.free()
	print("Painting regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
