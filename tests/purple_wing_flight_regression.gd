extends Node3D

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _sample(mario: LibSM64Mario, inputs: LibSM64MarioInputs) -> Array:
	var output: Array = LibSM64.mario_tick(mario.id, inputs)
	mario._mario_interpolator.mario_state_current = output[0]
	mario._mario_interpolator.mario_state_previous = output[0]
	mario._mario_interpolator.array_mesh_triangles_current = output[1]
	mario.palm_positions_current = output[2]
	mario.palm_positions_previous = output[2]
	mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	return output

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	check(LibSM64Global.init(), "native library initializes")
	SaveManager.active_save = SaveManager.empty_record()
	SaveManager.active_save.purple_switch_enabled = true
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(400, 1, 400)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var surfaces := LibSM64StaticSurfacesHandler.new()
	add_child(surfaces)
	surfaces.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.interpolate = false
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	mario.teleport(Vector3(0, 20, 0))
	mario.action = LibSM64.ACT_FREEFALL
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 60.0, false)
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var output := _sample(mario, inputs)
	check(mario.has_purple_wing_cap(), "wing power requires the Purple Switch")
	var ribbons = mario._purple_wing_trails
	ribbons.set_process(false)
	ribbons._process(1.0 / 60.0)
	check(ribbons.trails.size() == 2 and ribbons.trails[0] is Trail3D, "two native Trail3D palm ribbons exist")
	check(ribbons.trails[0].emitting and is_equal_approx(ribbons.trails[0].lifetime, 0.1), "before spinning the red trails are short")
	# Reproduce the transition from ordinary Wing Cap controls and camera mode.
	check(LibSM64.camera_init(mario.id, 0, 1, 16), "free-roam camera initializes before Wing Cap launch")
	LibSM64.camera_set_initial_view(mario.id, mario.global_position + Vector3(6, 2, 0), mario.global_position + Vector3.UP)
	mario.action = LibSM64.ACT_FLYING
	mario.forward_velocity = 9.6
	inputs.stick = Vector2(0, 0.6)
	for tick in 5:
		_sample(mario, inputs)
	var incoming_velocity := mario.velocity
	inputs.stick = Vector2.ZERO
	check(mario.try_spin(), "spin input accepts the Purple Wing Cap state")
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	check(mario.is_purple_flying(), "L spin with the wing cap selects Petari flight")
	check(mario.velocity.length() > incoming_velocity.length() * 0.85, "Wing Cap transition preserves launch speed")
	check(mario.velocity.normalized().dot(incoming_velocity.normalized()) > 0.98, "Wing Cap transition preserves launch direction")
	var camera_pitch_peak := 0.0
	var uses_flight_pose := true
	for tick in 20:
		output = _sample(mario, inputs)
		uses_flight_pose = uses_flight_pose and int(output[0].anim_id) == LibSM64.MARIO_ANIM_WING_CAP_FLY
		var view := LibSM64.camera_tick(mario.id, 0, 0, Vector2.ZERO)
		var look: Vector3 = view.focus - view.position
		camera_pitch_peak = maxf(camera_pitch_peak, absf(look.normalized().y))
	check(camera_pitch_peak < 0.9, "flight camera keeps the horizon instead of looking vertically under Mario")
	check(uses_flight_pose, "entry spin retains the gliding pose instead of a twirl/somersault clip")
	var held_direction := mario.velocity.normalized()
	for tick in 10:
		_sample(mario, inputs)
	check(mario.velocity.normalized().dot(held_direction) > 0.999, "neutral stick holds the incoming flight pitch")
	var level_direction := mario.velocity.normalized().y
	inputs.stick = Vector2(0, 0.8)
	for tick in 12:
		_sample(mario, inputs)
	check(mario.velocity.normalized().y > level_direction + 0.05, "pulling back climbs with the normal Wing Cap pitch controls")
	inputs.stick = Vector2.ZERO
	for tick in 35:
		output = _sample(mario, inputs)
	check(mario.is_purple_flying() and mario.action != LibSM64.ACT_FLYING, "flight persists with its own action after the initial spin")
	check(mario.velocity.length() > 6.0, "Petari jet accelerates into flight")
	check((output[2] as PackedVector3Array).size() == 2, "native renderer exports both animated palms")
	var vertices: PackedVector3Array = output[1][Mesh.ARRAY_VERTEX]
	for palm in output[2]:
		var distance := INF
		for vertex in vertices:
			distance = minf(distance, palm.distance_to(vertex))
		check(distance < 0.35, "palm anchor lies within the rendered glove geometry")
	ribbons._process(1.0 / 60.0)
	check(is_equal_approx(ribbons.trails[0].lifetime, 0.65), "flight uses longer palm trails")
	check(ribbons.trails[0].global_position.distance_to(mario.rendered_palm_positions()[0]) < 0.001, "ribbon follows the rendered palm")
	var initial_yaw := mario.face_angle
	inputs.stick = Vector2(1, -1)
	for tick in 8:
		output = _sample(mario, inputs)
	check(absf(angle_difference(initial_yaw, mario.face_angle)) > 0.05, "stick input steers flight")
	var cruise_speed := mario.velocity.length()
	inputs.button_a = true
	for tick in 30:
		output = _sample(mario, inputs)
	check(mario.velocity.length() < cruise_speed * 0.1 and mario.is_purple_flying(), "holding A brakes into a hover without Wing Cap gravity")
	var hover_speed := mario.velocity.length()
	inputs.button_a = false
	for tick in 10:
		output = _sample(mario, inputs)
	check(mario.velocity.length() > maxf(hover_speed * 2, 1.0), "releasing A applies Petari's jet boost")
	var flight_position := mario.global_position
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_TWIRLING, LibSM64Mario.PETARI_FLY_ARG)
	output = _sample(mario, inputs)
	check(mario.global_position.distance_to(flight_position) > 0.1, "another spin retains flight momentum")
	inputs.button_z = true
	output = _sample(mario, inputs)
	check(not mario.is_purple_flying(), "Z exits flight")
	var exit_view := LibSM64.camera_tick(mario.id, 0, 0, Vector2.ZERO)
	check(int(exit_view.mode) == 16, "exiting flight restores the free-roam camera")
	inputs.button_z = false
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_TWIRLING, LibSM64Mario.PETARI_FLY_ARG)
	_sample(mario, inputs)
	mario.flags = LibSM64.MARIO_NORMAL_CAP
	_sample(mario, inputs)
	check(not mario.is_purple_flying(), "losing the wing cap ends flight")
	ribbons._process(1.0 / 60.0)
	check(not ribbons.trails[0].emitting, "losing the cap clears the red trails")
	mario.delete()
	print("Purple wing flight: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
