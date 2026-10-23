extends Node3D
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func geometry(offset: Vector3, eye_cell: int = 5) -> Array:
	var result: Array = []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = PackedVector3Array([offset, offset + Vector3.RIGHT, offset + Vector3.UP])
	result[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
	result[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	result[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2((eye_cell + 0.1) / 11.0, 0.1), Vector2((eye_cell + 0.4) / 11.0, 0.1), Vector2((eye_cell + 0.1) / 11.0, 0.4)])
	return result

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var history := LibSM64MarioInterpolator.new()
	history.mario_state_previous = LibSM64MarioState.new()
	history.mario_state_current = LibSM64MarioState.new()
	history.mario_state_current.position = Vector3(2, 0, 0)
	history.array_mesh_triangles_previous = geometry(Vector3.ZERO)
	history.array_mesh_triangles_current = geometry(Vector3(2, 0, 0))
	check(history.interpolate_array_mesh_triangles(0.5)[Mesh.ARRAY_VERTEX][0].is_equal_approx(Vector3.RIGHT), "ordinary movement renders the midpoint")
	for eye_cell in [6, 7, 8]:
		history.array_mesh_triangles_current = geometry(Vector3(2, 0, 0), eye_cell)
		var blended: Array = history.interpolate_array_mesh_triangles(0.5)
		check(blended[Mesh.ARRAY_VERTEX][0].is_equal_approx(Vector3.RIGHT), "eye texture %d preserves movement interpolation" % eye_cell)
		check(blended[Mesh.ARRAY_TEX_UV] == history.array_mesh_triangles_current[Mesh.ARRAY_TEX_UV], "eye texture changes remain discrete")
	history.array_mesh_triangles_current = geometry(Vector3(2, 0, 0), 9)
	var transition: Array = history.interpolate_array_mesh_triangles(0.5)
	check(transition[Mesh.ARRAY_VERTEX][0].is_equal_approx(Vector3.RIGHT), "incompatible topology still interpolates world movement")
	check(transition[Mesh.ARRAY_TEX_UV] == history.array_mesh_triangles_current[Mesh.ARRAY_TEX_UV], "incompatible topology uses current UVs")
	check(history.array_mesh_triangles_current[Mesh.ARRAY_VERTEX][0].is_equal_approx(Vector3(2, 0, 0)), "fallback does not mutate simulation geometry")
	var changed := geometry(Vector3(2, 0, 0))
	changed[Mesh.ARRAY_VERTEX].append(Vector3(2, 2, 0))
	history.array_mesh_triangles_current = changed
	check(history.interpolate_array_mesh_triangles(0.5)[Mesh.ARRAY_VERTEX].size() == 4, "vertex count changes keep the complete current mesh")
	await _native_blinks(history)
	print("Mario interpolation: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func _native_blinks(history: LibSM64MarioInterpolator) -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var id := LibSM64.mario_create(Vector3.ZERO)
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	inputs.stick = Vector2(0, -0.7)
	var previous: Array = LibSM64.mario_tick(id, inputs)
	var blink_frames := 0
	var smooth := true
	for frame in 160:
		var current: Array = LibSM64.mario_tick(id, inputs)
		history.mario_state_previous = previous[0]
		history.mario_state_current = current[0]
		history.array_mesh_triangles_previous = previous[1]
		history.array_mesh_triangles_current = current[1]
		if previous[1][Mesh.ARRAY_TEX_UV] != current[1][Mesh.ARRAY_TEX_UV] and previous[1][Mesh.ARRAY_VERTEX].size() == current[1][Mesh.ARRAY_VERTEX].size():
			blink_frames += 1
			var vertices: PackedVector3Array = history.interpolate_array_mesh_triangles(0.5)[Mesh.ARRAY_VERTEX]
			var expected: Vector3 = previous[1][Mesh.ARRAY_VERTEX][0].lerp(current[1][Mesh.ARRAY_VERTEX][0], 0.5)
			smooth = smooth and vertices[0].is_equal_approx(expected)
		previous = current
	check(blink_frames > 0, "moving native Mario exercises actual eye texture changes")
	check(smooth, "native blinking never snaps the moving body to the current tick")
	LibSM64.mario_delete(id)
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	var move_action := StringName("mario_interpolation_test_move")
	InputMap.add_action(move_action)
	mario.mario_inputs_stick_up = move_action
	mario.create()
	mario.action = LibSM64.ACT_WALKING
	Input.action_press(move_action, 0.7)
	for frame in 15:
		mario._tick()
	mario.hand_state = LibSM64.MARIO_HAND_PEACE_SIGN
	mario._tick()
	var old_position: Vector3 = mario._mario_interpolator.mario_state_previous.position
	var new_position: Vector3 = mario._mario_interpolator.mario_state_current.position
	check(old_position.distance_to(new_position) > 0.001, "hand change exercises moving Mario")
	mario._update_mesh(0.5)
	var rendered: PackedVector3Array = mario._mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var current_vertices: PackedVector3Array = mario._mario_interpolator.array_mesh_triangles_current[Mesh.ARRAY_VERTEX]
	check(rendered[0].is_equal_approx(current_vertices[0] + (old_position - new_position) * 0.5), "explicit hand change preserves interpolated movement")
	Input.action_release(move_action)
	InputMap.erase_action(move_action)
	mario.delete()
