extends Node3D

const ELEVATORS = preload("res://models/elevators.tscn")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	var assembly := ELEVATORS.instantiate()
	assembly.rotation.y = PI / 2
	add_child(assembly)
	var lower = assembly.get_node("Platform1")
	var upper = assembly.get_node("Platform2")
	lower.set_physics_process(false)
	upper.set_physics_process(false)
	lower.set_process(false)
	upper.set_process(false)
	check(assembly.find_children("*", "Path3D", true, false).is_empty() and assembly.find_children("*", "AnimationPlayer", true, false).is_empty(), "elevators use no paths or animation controllers")
	check(lower is AnimatableBody3D and upper is AnimatableBody3D, "both platforms are animatable bodies")
	var lower_spawn: Vector3 = lower.global_position
	var upper_spawn: Vector3 = upper.global_position
	check(is_equal_approx(upper_spawn.y - lower_spawn.y, 4.0), "original BOB 400-unit initial height separation")
	lower._sm64_update()
	upper._sm64_update()
	check(lower._action == 1 and upper._action == 3 and lower.global_position == lower_spawn, "decomp initializes opposite actions without moving")
	for frame in 42:
		lower._sm64_update()
		upper._sm64_update()
	check(lower._action == 2 and upper._action == 4 and lower._timer == 0, "vertical motion lasts timer > 40 including its transition frame")
	var collision_pose: Transform3D = lower.global_transform
	lower._render_visual(0.25)
	var quarter_position: Vector3 = lower.get_node("Model").global_position
	lower._render_visual(0.75)
	var three_quarter_position: Vector3 = lower.get_node("Model").global_position
	check(is_equal_approx(three_quarter_position.y - quarter_position.y, 0.05), "render advances smoothly between 30 Hz elevator positions")
	check(lower.global_transform.is_equal_approx(collision_pose), "render interpolation leaves the simulation and collision pose unchanged")
	check(is_equal_approx(lower.global_position.y - lower_spawn.y, 4.2) and is_equal_approx(upper.global_position.y - upper_spawn.y, -4.2), "platforms rise and descend 10 N64 units per frame")
	for frame in 64:
		lower._sm64_update()
		upper._sm64_update()
	check(lower._action == 3 and upper._action == 1 and lower._move_pitch == 32768, "half-turn arcs take 64 frames at 512 angle units")
	check(is_equal_approx(lower.global_position.y - lower_spawn.y, 4.13), "arc uses original cosine vertical velocity")
	var shifted: Vector3 = lower.global_position - lower_spawn
	check(shifted.x > 2.8 and absf(shifted.z) < 0.00001, "arc follows the authored parent yaw in world space")
	check(lower.global_basis.is_equal_approx(Basis(Vector3.UP, PI / 2) * Basis(Vector3.RIGHT, PI)), "whole body and visual share the original pitch")
	lower._render_visual(0.5)
	var midpoint_basis: Basis = lower.get_node("Model").global_basis.orthonormalized()
	var expected_basis := Basis(Vector3.UP, PI / 2) * Basis(Vector3.RIGHT, PI - 256.0 * TAU / 65536.0)
	check(midpoint_basis.is_equal_approx(expected_basis), "arc pitch interpolates between decomp angle steps")
	lower._render_visual(1.0)
	check(lower.get_node("Model").global_position.is_equal_approx(lower.global_position), "interpolation endpoint matches the collision body exactly")
	for frame in 106:
		lower._sm64_update()
		upper._sm64_update()
	check(lower.global_position.is_equal_approx(lower_spawn) and upper.global_position.is_equal_approx(upper_spawn), "full motion cycle returns both bodies to spawn without drift")
	check(lower._action == 1 and upper._action == 3, "full cycle restores the starting movement actions")
	# Course presets match the spawner parameters and dimensions in the decomp.
	for preset in [1, 2]:
		var course_pair := ELEVATORS.instantiate()
		course_pair.course = preset
		add_child(course_pair)
		var course_lower = course_pair.get_node("Platform1")
		var course_upper = course_pair.get_node("Platform2")
		for platform in [course_lower, course_upper]:
			platform.set_physics_process(false)
			platform.set_process(false)
		var ticks := 75 if preset == 2 else 65
		var spawn: Vector3 = course_lower.global_position
		check(is_equal_approx(course_upper.position.y - course_lower.position.y, ticks * 0.1), "course preset uses the decomp's initial height separation")
		check(course_lower.movement_ticks == ticks and is_equal_approx(course_lower.arc_speed, 11.6 if preset == 2 else 7.0), "course preset sets travel ticks and arc speed")
		if preset == 2:
			check(course_lower.get_node("Model").scale.is_equal_approx(Vector3(1.2, 2.0, 1.2)), "VCUTM platform uses the decomp's larger model dimensions")
			check(is_equal_approx(course_upper.position.z - course_lower.position.z, 4.7), "VCUTM platforms use 470-unit horizontal separation")
			var surface := course_lower.get_node("Surface") as MeshInstance3D
			check((surface.mesh.get_aabb().size * surface.scale).is_equal_approx(Vector3(6.132, 1.02, 3.684)), "VCUTM native collision scales with its larger model")
		course_lower._sm64_update()
		course_upper._sm64_update()
		for frame in ticks + 2:
			course_lower._sm64_update()
			course_upper._sm64_update()
		check(course_lower._action == 2 and is_equal_approx(course_lower.global_position.y - spawn.y, (ticks + 2) * 0.1), "course elevator travels its full decomp height before turning")
		for frame in 64 + ticks + 2 + 64:
			course_lower._sm64_update()
			course_upper._sm64_update()
		check(course_lower.global_position.is_equal_approx(spawn), "course elevator completes its taller cycle without drift")
		course_pair.queue_free()
	var custom_pair := ELEVATORS.instantiate()
	custom_pair.course = 3
	custom_pair.get_node("Platform1").movement_ticks = 90
	custom_pair.get_node("Platform2").position.y = 9.0
	add_child(custom_pair)
	check(custom_pair.get_node("Platform1").movement_ticks == 90 and is_equal_approx(custom_pair.get_node("Platform2").position.y, 9.0), "Custom preserves authored travel and height")
	custom_pair.queue_free()
	# A fresh VCUTM pair tests native Mario riding the larger moving surface.
	assembly.queue_free()
	await get_tree().physics_frame
	assembly = ELEVATORS.instantiate()
	assembly.course = 2
	add_child(assembly)
	lower = assembly.get_node("Platform1")
	upper = assembly.get_node("Platform2")
	lower.set_physics_process(false)
	upper.set_physics_process(false)
	lower.set_process(false)
	upper.set_process(false)
	var handler := LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	handler.load_surface_object(lower.get_node("Surface"))
	handler.load_surface_object(upper.get_node("Surface"))
	lower._handler = handler
	upper._handler = handler
	await get_tree().physics_frame
	await get_tree().physics_frame
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position = lower.global_position + Vector3.UP * 0.53
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "Mario spawns on native elevator collision")
	lower._mario = mario
	var sounds: Array[int] = []
	LibSM64.play_sound_function = func(bits: int, _position: Vector3): sounds.append(bits)
	lower._play_movement_sound()
	check(sounds == [int(LibSM64.SOUND_ENV_ELEVATOR4)], "nearby elevator uses original continuous movement sound")
	sounds.clear()
	lower._play_movement_sound()
	check(sounds.size() == 1, "elevator refreshes its movement loop on successive native ticks")
	sounds.clear()
	var mario_position := mario.global_position
	mario.global_position = lower.global_position + Vector3(20,0,0)
	lower._play_movement_sound()
	check(sounds.is_empty(), "elevator sound stops refreshing outside the native proximity range")
	mario.global_position = mario_position
	lower.movement_sound_enabled = false
	lower._play_movement_sound()
	check(sounds.is_empty(), "movement audio can be disabled per platform")
	lower.movement_sound_enabled = true
	LibSM64.play_sound_function = Callable()

	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var native: LibSM64MarioState
	for frame in 32:
		lower._physics_process(1.0 / 30.0)
		upper._physics_process(1.0 / 30.0)
		await get_tree().physics_frame
		native = LibSM64.mario_tick(mario.id, inputs)[0]
	check(absf(native.position.y - lower.global_position.y - 0.52) < 0.08, "Mario rides the rising native surface without losing contact")
	var hit := PhysicsSpaceQuery3D.intersect_ray(lower, PhysicsRayQueryParameters3D.create(lower.global_position + Vector3.UP * 2, lower.global_position + Vector3.DOWN * 2, LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER))
	check(not hit.is_empty() and absf(hit.position.y - lower.global_position.y - 0.52) < 0.02, "Godot collision follows the same elevator surface")
	mario.delete()
	handler.delete_all_surface_objects()
	LibSM64Global.terminate()
	print("ELEVATOR REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
