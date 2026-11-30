extends Node3D
const DOOR = preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Doors/Doors/door.tscn")
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var static_handler := LibSM64StaticSurfacesHandler.new()
	add_child(static_handler)
	static_handler.load_static_surfaces()
	var handler := LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	var door = DOOR.instantiate()
	door.full_game_required = false
	add_child(door)
	door.set_physics_process(false)
	await get_tree().process_frame
	var types := {"cabinet_door":"Cabinet Doors", "castle_door":"Castle Doors", "metal_door":"Metal Doors", "spooky_door":"Spooky Door", "H_M_C_door":"HMC Door", "wood_door":"Wood Door", "castle_star_door":"Castle Star Doors", "double_locked_door":"Locked Door", "double_star_door":"Star Door (yes, this is one part)"}
	for prop in types:
		for other in types:
			door.set(other, other == prop)
		await get_tree().process_frame
		var visible_models := 0
		for mesh_parent in door.get_children():
			if mesh_parent is Node3D and mesh_parent.name.begins_with("Parent"):
				for model in mesh_parent.get_children():
					if model.is_visible_in_tree():
						visible_models += 1
						check(model.name == types[prop], "correct model visible for " + prop)
		check(visible_models == 1, "only selected model visible")
	door.double_star_door = false
	door.castle_door = true
	await get_tree().process_frame
	check(handler.get_surface_object_id(door._collision) >= 0, "closed door has native collision")
	for swimming_action in [LibSM64.ACT_WATER_IDLE, LibSM64.ACT_BREASTSTROKE, LibSM64.ACT_FLUTTER_KICK, LibSM64.ACT_WATER_PUNCH]:
		mario.action = swimming_action
		check(not door.try_open(mario), "swimming action cannot open a door")
		check(mario.external_motion_controller == null and door._frame < 0 and handler.get_surface_object_id(door._collision) >= 0, "swimming leaves Mario control and closed-door collision intact")
	mario.action = LibSM64.ACT_IDLE
	mario.teleport(Vector3(0.4, 0, 0.8))
	mario.face_angle = -PI / 2.0
	mario._tick()
	var approach_position: Vector3 = mario._mario_interpolator.mario_state_current.position
	var original_yaw := mario.face_angle
	check(door.try_open(mario), "door accepts interaction")
	check(is_equal_approx(door.to_local(door._start).x, door._bounds.get_center().x), "front interaction centers Mario on the doorway")
	check(mario._mario_interpolator.mario_state_current.position.is_equal_approx(door._start), "aligned position reaches native and render state immediately")
	check(is_equal_approx(door._start.y, approach_position.y) and is_equal_approx(door._start.z, approach_position.z), "alignment keeps native floor height and approach distance")
	check(handler.get_surface_object_id(door._collision) < 0, "open door removes collision")
	check(mario.external_motion_controller == door, "door owns Mario motion")
	var hinge_before: Vector3 = door._selected_model.transform * door._hinge_pivot
	check(door._hinge_pivot.x < door._model_bounds.get_center().x, "hinge mirrored to opposite panel edge")
	door._frame = 35
	door._animate_door()
	check((door._selected_model.transform * door._hinge_pivot).is_equal_approx(hinge_before), "mirrored hinge stays fixed as door swings")
	check(absf(door._selected_model.rotation.y) > 0.5, "original door yaw animation opens model")
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.action == LibSM64.ACT_PULLING_DOOR, "Mario displays door action safely")
	door._frame = 79
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.position.z < 0, "Mario crosses door along his -X forward axis")
	check(is_equal_approx(mario._mario_interpolator.mario_state_current.face_angle, original_yaw), "door does not rotate native Mario")
	check(is_equal_approx(mario.global_rotation.y, original_yaw), "door does not rotate the Mario node")
	door._finish()
	check(mario.external_motion_controller == null and mario.action == LibSM64.ACT_IDLE, "Mario regains control")
	check(handler.get_surface_object_id(door._collision) >= 0 and is_zero_approx(door._selected_model.rotation.y), "door closes and restores collision")
	door._cooldown = 0
	door.required_stars = 3
	mario.stars_collected = 2
	check(not door.try_open(mario), "star requirement enforced")
	var requirement_dialog = door._locked_dialog
	requirement_dialog.set_process(false)
	for i in 100:
		requirement_dialog._confirm = true
		requirement_dialog._tick()
		if requirement_dialog.state == requirement_dialog.State.CLOSED:
			break
	await get_tree().process_frame
	door._cooldown = 0
	mario.stars_collected = 3
	check(door.try_open(mario), "enough stars permits entry")
	door._finish()
	door.required_stars = 0
	door.castle_door = false
	door.double_star_door = true
	await get_tree().process_frame
	door._cooldown = 0
	check(door.try_open(mario), "double star door opens")
	door._frame = 16
	door._animate_door()
	var moved := 0
	for mesh in door._meshes:
		if not mesh.transform.is_equal_approx(door._meshes[mesh]):
			moved += 1
	check(moved == door._meshes.size(), "both star door panels slide apart")
	door._finish()
	# Align in door coordinates, so translated, rotated and scaled entrances
	# work from both sides as well as an axis-aligned doorway.
	var rest_transform: Transform3D = door.transform
	door.transform = Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3(1.5, 1, 1.2)), Vector3(4, 0, -3))
	for side in [-1.0, 1.0]:
		door._cooldown = 0
		var approach: Vector3 = door.to_global(Vector3(door._bounds.get_center().x + 0.4, 0, side * 0.8))
		mario.teleport(approach)
		check(door.try_open(mario), "transformed star door accepts either side")
		var aligned_local: Vector3 = door.to_local(door._start)
		check(is_equal_approx(aligned_local.x, door._bounds.get_center().x), "transformed door centers Mario in its local passage")
		check(is_equal_approx(aligned_local.z, side * 0.8) and is_equal_approx(door._start.y, approach.y), "transformed alignment preserves side, depth and floor height")
		door._finish()
	door.transform = rest_transform
	door.castle_door = true
	door.double_star_door = false
	await get_tree().process_frame
	door._cooldown = 0
	mario.teleport(Vector3(door._bounds.get_center().x, 0, -0.8))
	mario.face_angle = PI / 2.0
	mario.forward_velocity = 8
	mario.action = LibSM64.ACT_WALKING
	door._physics_process(1.0 / 30.0)
	check(door._frame == 0, "walking toward the back automatically interacts")
	check(is_equal_approx(mario.face_angle, PI / 2.0), "back entry preserves Mario local -X facing")
	door._frame = 35
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.action == LibSM64.ACT_PUSHING_DOOR, "back side uses pushing animation")
	check(is_equal_approx(mario._mario_interpolator.mario_state_current.face_angle, PI / 2.0), "native back pose faces the passage direction")
	check(mario._mario_interpolator.array_mesh_triangles_previous == mario._mario_interpolator.array_mesh_triangles_current, "door pose change skips geometry interpolation")
	door._frame = 79
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.position.z > 0, "back entry moves Mario forward through door")
	check(is_equal_approx(mario._mario_interpolator.mario_state_current.face_angle, PI / 2.0), "later ticks preserve the approach yaw")
	door._finish()
	door._cooldown = 0
	mario.teleport(Vector3(door._bounds.get_center().x, 0, 0.8))
	mario.face_angle = PI / 2.0
	mario.forward_velocity = 8
	mario.action = LibSM64.ACT_WALKING
	door._physics_process(1.0 / 30.0)
	check(door._frame == -1, "facing away does not open door")
	for yaw in [-0.7, 0.7, -PI / 2.0, PI / 2.0, 2.6]:
		door._cooldown = 0
		mario.teleport(Vector3(door._bounds.get_center().x, 0, -0.8))
		mario.face_angle = yaw
		check(door.try_open(mario), "back approach starts at yaw %.2f" % yaw)
		var travel: Vector3 = (door._end - door._start).normalized()
		var forward := -Basis(Vector3.UP, mario.face_angle).x
		check(forward.dot(travel) > 0.999 and travel.dot(Vector3.BACK) > 0.999, "alignment follows door normal using Mario local -X at yaw %.2f" % yaw)
		check(signf(mario.face_angle) == signf(yaw), "alignment preserves rotation sign at yaw %.2f" % yaw)
		door._frame = 35
		mario._tick()
		var pose: LibSM64MarioState = mario._mario_interpolator.mario_state_current
		var pose_forward := -Basis(Vector3.UP, pose.face_angle).x
		check(pose_forward.dot(travel) > 0.999, "render pose faces the same direction as movement at yaw %.2f" % yaw)
		check(signf(pose.face_angle) == signf(yaw), "native angle wrapping preserves signed display yaw")
		var raw: Array = LibSM64.mario_tick(mario.id, LibSM64MarioInputs.new())
		var corrected: Array = raw[1].duplicate()
		var before: PackedVector3Array = corrected[Mesh.ARRAY_VERTEX].duplicate()
		var normals_before: PackedVector3Array = corrected[Mesh.ARRAY_NORMAL].duplicate()
		door._correct_push_pose_geometry(corrected, raw[0].position)
		var after: PackedVector3Array = corrected[Mesh.ARRAY_VERTEX]
		var normals_after: PackedVector3Array = corrected[Mesh.ARRAY_NORMAL]
		var vertex_index := mini(10, before.size() - 1)
		var origin: Vector3 = raw[0].position
		var expected := origin + Basis(Vector3.UP, PI) * (before[vertex_index] - origin)
		check(after[vertex_index].is_equal_approx(expected) and is_equal_approx(after[vertex_index].y, before[vertex_index].y), "push pose half-turn corrects facing without changing height")
		check(normals_after[vertex_index].is_equal_approx(Basis(Vector3.UP, PI) * normals_before[vertex_index]), "push pose correction also rotates lighting normals")
		door._finish()
	door.queue_free()
	await get_tree().process_frame
	var timed = DOOR.instantiate()
	timed.set_script(preload("res://tests/door_timing_stub.gd"))
	timed.full_game_required = false
	add_child(timed)
	timed.set_physics_process(false)
	await get_tree().process_frame
	var sounds: Array = []
	timed.sound_played.connect(func(sound_id: int, tick: int): sounds.append([sound_id, tick]))
	for side in [1.0, -1.0]:
		sounds.clear()
		timed._cooldown = 0
		mario.teleport(Vector3(timed._bounds.get_center().x, 0, side * 0.8))
		mario.face_angle = -PI / 2.0 if side > 0 else PI / 2.0
		check(timed.try_open(mario), "timed normal door starts")
		var clip_frames := 60 if side > 0 else 50
		for frame in clip_frames:
			mario._tick()
			if frame == 20:
				var model: Node3D = timed._selected_model
				var previous: Transform3D = timed._pose_previous[model]
				var current: Transform3D = timed._pose_current[model]
				timed._render_pose(0.5)
				check(model.transform.is_equal_approx(previous.interpolate_with(current, 0.5)), "door renders halfway between native poses")
				check(not model.transform.is_equal_approx(current), "door render interpolation is visible")
			if frame == 21:
				var previous: Transform3D = timed._pose_previous[timed._selected_model]
				var curve: Array = DoorAnimationData.PULL_YAW if side > 0 else DoorAnimationData.PUSH_YAW
				var basis := Basis(Vector3.UP, curve[20])
				var pivot: Vector3 = timed._hinge_pivot
				check(previous.is_equal_approx(timed._model_rest_transform * Transform3D(basis, pivot - basis * pivot)), "rendered pose never feeds back into native door timing")
		check(mario.external_motion_controller == timed, "Mario stays in the door until the original clip end")
		mario._tick()
		check(mario.external_motion_controller == null and mario.action == LibSM64.ACT_IDLE, "Mario released independently at original animation end")
		check(handler.get_surface_object_id(timed._collision) < 0, "door remains intangible after Mario's animation ends")
		var state: LibSM64MarioState = mario._mario_interpolator.mario_state_current
		check(state.position.distance_to(timed._start) > 3.8, "original root motion crosses over 380 SM64 units")
		while timed._frame <= 69:
			timed._physics_process(1.0 / 30.0)
		check(sounds.size() == 1 and sounds[0][1] == 0, "normal opening sound at timer zero only")
		timed._physics_process(1.0 / 30.0)
		check(sounds.size() == 2 and sounds[1][1] == 70, "normal close sound at original timer 70")
		while timed._frame <= 78:
			timed._physics_process(1.0 / 30.0)
		check(handler.get_surface_object_id(timed._collision) < 0, "collision stays off until near-end reset")
		timed._physics_process(1.0 / 30.0)
		check(timed._frame == -1 and handler.get_surface_object_id(timed._collision) >= 0, "collision restored on original near-end tick")
	timed._cooldown = 0
	timed.destination_scene = "res://assets/castle_interior.tscn"
	mario.teleport(Vector3(timed._bounds.get_center().x, 0, 0.8))
	check(timed.try_open(mario), "warp door starts")
	for frame in 16:
		mario._tick()
	check(not timed._warp_started, "warp does not start before action timer 16")
	mario._tick()
	check(timed._warp_started and timed.destination_requests == 0, "warp starts at timer 16 with delayed scene change")
	for frame in 19:
		mario._tick()
	check(timed.destination_requests == 0, "warp waits all twenty transition ticks")
	mario._tick()
	check(timed.destination_requests == 1 and timed.destination_request_tick == 36, "scene switch at timer 16 plus twenty ticks")
	timed._finish()
	# A configured destination must not extend the star-door Mario action.
	timed.destination_scene = "res://assets/castle_interior.tscn"
	timed.castle_door = false
	timed.double_star_door = true
	await get_tree().process_frame
	timed._cooldown = 0
	sounds.clear()
	mario.teleport(Vector3(timed._bounds.get_center().x, 0, 0.8))
	check(timed.try_open(mario), "timed star door starts")
	for frame in 14:
		mario._tick()
	check(mario._mario_interpolator.mario_state_current.position.is_equal_approx(timed._start), "star door holds Mario during original first-person phase")
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.position.distance_to(timed._start) > 0, "star door starts walking at action timer 15")
	for frame in 33:
		mario._tick()
	check(mario.external_motion_controller == null and timed._frame == 48, "star door releases Mario at action timer 48")
	while timed._frame <= 49:
		timed._physics_process(1.0 / 30.0)
	check(sounds.size() == 1 and sounds[0][1] == 1, "star door waits seventeen open plus thirty-two hold ticks")
	timed._physics_process(1.0 / 30.0)
	check(sounds.size() == 2 and sounds[1][1] == 50, "star door closes on original phase timer zero")
	while timed._frame <= 66:
		timed._physics_process(1.0 / 30.0)
	check(timed._frame == 67 and handler.get_surface_object_id(timed._collision) < 0, "star close phase runs seventeen ticks")
	timed._physics_process(1.0 / 30.0)
	check(timed._frame == -1 and handler.get_surface_object_id(timed._collision) >= 0, "star collision returns after its reset state")
	check(timed.destination_requests == 2, "star destination switches after closure without holding Mario")
	timed.double_star_door = false
	timed.castle_door = true
	await get_tree().process_frame
	for side in [1.0, -1.0]:
		box.size = Vector3(80, 1, 2)
		floor_mesh.position.z = side * 1.01
		static_handler.load_static_surfaces()
		timed._cooldown = 0
		mario.teleport(Vector3(timed._bounds.get_center().x, 0, side * 0.8))
		mario.action = LibSM64.ACT_IDLE
		check(timed.try_open(mario), "warp starts beside the source floor boundary")
		var requests_before: int = timed.destination_requests
		var death_requests := 0
		var follows_path := true
		for frame in 37:
			var expected: Vector3 = timed._door_mario_position(frame)
			var output: Array = timed.tick_mario(LibSM64MarioInputs.new())
			follows_path = follows_path and output[0].position.distance_to(expected) < 0.001
			if LibSM64.mario_take_warp_request(mario.id) == 0x12:
				death_requests += 1
		check(death_requests == 0, "door cutscene crossing missing floor must not request death, side %s: %d requests" % [side, death_requests])
		check(follows_path, "warp animation follows its path beyond source floor coverage")
		check(timed.destination_requests == requests_before + 1, "floor boundary does not interrupt the scheduled door warp")
		timed._finish()
	for side in [1, -1]:
		timed.arrival_side = side
		mario.teleport(Vector3(timed._bounds.get_center().x, 0, -side * 10.0))
		timed.arrive_from_warp(mario)
		check(timed._side == float(side) and signf(timed.to_local(timed._start).z - timed._bounds.get_center().z) == float(side), "arrival places Mario on the configured door side")
		timed._finish()
	timed.queue_free()
	await get_tree().process_frame
	mario.delete()
	mario.queue_free()
	for path in CustomGlobals.scene_loader._requests.keys():
		await CustomGlobals.scene_loader.fetch(path)
	print("Doors: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
