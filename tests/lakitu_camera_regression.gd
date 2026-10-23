extends Node3D
const RIG = preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.tscn")
var checks := 0
var failures := 0
var mario: LibSM64Mario
var rig: Node3D
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func step(count := 1) -> void:
	for frame in count:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
func c_press(action: String) -> void:
	Input.action_press(action)
	step()
	Input.action_release(action)
	step()
func check_camera_remapping() -> void:
	var properties := ["camera_actions_left", "camera_actions_right", "camera_actions_up", "camera_actions_down", "camera_actions_r"]
	var buttons := [rig.C_LEFT, rig.C_RIGHT, rig.C_UP, rig.C_DOWN, rig.BUTTON_R]
	for index in properties.size():
		var property: String = properties[index]
		var original: StringName = rig.get(property)
		var custom := StringName("test_" + property)
		InputMap.add_action(custom)
		rig.set(property, custom)
		Input.action_press(original)
		check((rig._buttons_down() & buttons[index]) == 0, "reassigned camera action ignores its former action")
		Input.action_release(original)
		Input.action_press(custom)
		check((rig._buttons_down() & buttons[index]) != 0, "exported camera action forwards its native button")
		Input.action_release(custom)
		var event := InputEventAction.new()
		event.action = custom
		event.pressed = true
		rig._unhandled_input(event)
		check((rig._queued_buttons & buttons[index]) != 0, "remapped action queues taps between native ticks")
		rig._queued_buttons = 0
		rig.set(property, original)
		InputMap.erase_action(custom)
	var action: StringName = rig.camera_actions_left
	var previous_events := InputMap.action_get_events(action)
	InputMap.action_erase_events(action)
	var replacement := InputEventKey.new()
	replacement.physical_keycode = KEY_J
	replacement.pressed = true
	InputMap.action_add_event(action, replacement)
	add_child(preload("res://libsm64_godot_demo/shared/input_config/input_config.gd").new())
	check(InputMap.action_get_events(action).size() == 1 and replacement.is_action_pressed(action), "runtime setup preserves custom Input Map bindings")
	rig._unhandled_input(replacement)
	check(rig._queued_buttons == rig.C_LEFT, "a replacement physical binding reaches the camera through Input Map")
	rig._queued_buttons = 0
	InputMap.action_erase_events(action)
	for event in previous_events:
		InputMap.action_add_event(action, event)

func scene_transform(scene: PackedScene, path: NodePath) -> Transform3D:
	var state := scene.get_state()
	for index in state.get_node_count():
		if state.get_node_path(index) == path:
			for property in state.get_node_property_count(index):
				if state.get_node_property_name(index, property) == &"transform":
					return state.get_node_property_value(index, property)
	return Transform3D.IDENTITY

func check_scene_start_views() -> void:
	rig._reset_native()
	mario.action = LibSM64.ACT_IDLE
	var vcutm := load("res://assets/vcutm.tscn") as PackedScene
	var rig_pose := scene_transform(vcutm, ^"LibSM64Mario/CameraRig")
	var child_pose := scene_transform(vcutm, ^"LibSM64Mario/CameraRig/Camera3D")
	for offset in [Vector3.ZERO, Vector3(2.5, 0.75, -1.0)]:
		var authored_rig := rig_pose
		authored_rig.origin += offset
		var authored_camera := authored_rig * child_pose
		var eye: Vector3 = mario.global_position + authored_camera.origin
		var focus := eye - authored_camera.basis.z.normalized() * maxf(authored_camera.origin.length(), 1.0)
		check(LibSM64.camera_init(mario.id), "native camera initializes before a scene start")
		var seeded := LibSM64.camera_set_initial_view(mario.id, eye, focus)
		check((seeded.position as Vector3).is_equal_approx(eye) and (seeded.focus as Vector3).is_equal_approx(focus), "native initial view round-trips authored world coordinates")
		check(LibSM64.camera_set_initial_view(-1, eye, focus).is_empty() and LibSM64.camera_set_initial_view(mario.id, eye, eye).is_empty(), "invalid IDs and degenerate initial views are rejected")
		check(LibSM64.camera_set_initial_view(mario.id, Vector3(NAN,0,0), focus).is_empty(), "non-finite starting views are rejected")
		var expected_frames: Array[Dictionary] = []
		for frame in 30:
			expected_frames.append(LibSM64.camera_tick(mario.id, 0, 0, Vector2.ZERO))
		var placed := RIG.instantiate()
		placed.transform = authored_rig
		placed.get_node("Camera3D").transform = child_pose
		mario.add_child(placed)
		check(placed._initialize_native(), "scene camera initializes with its saved transform")
		check((placed._current_view.position as Vector3).is_equal_approx(eye), "VCUTM rig pitch and translated rig position seed the starting eye")
		placed._process(0.0)
		var child := placed.get_node("Camera3D") as Camera3D
		check(child.global_position.is_equal_approx(eye) and child.global_basis.z.normalized().dot(authored_camera.basis.z.normalized()) > 0.99999, "rendered first view matches the authored camera position and direction")
		for frame in 30:
			placed._on_mario_tick()
			check((placed._current_view.position as Vector3).is_equal_approx(expected_frames[frame].position) and (placed._current_view.focus as Vector3).is_equal_approx(expected_frames[frame].focus), "following frames are native Lakitu without a permanent scene offset")
		check((placed._current_view.position as Vector3).distance_to(eye) > 0.01 and not placed._scene_start_pending, "Lakitu takes over from the authored start")
		placed.set_locked(true)
		placed.unlock_rig()
		placed._initialize_native()
		check(not (placed._current_view.position as Vector3).is_equal_approx(eye), "cutscene unlock does not replay the scene's starting placement")
		check(child.transform.is_equal_approx(child_pose), "scene start and handoff preserve Camera3D's local transform")
		placed.free()
	rig._initialize_native()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	add_child(preload("res://libsm64_godot_demo/shared/input_config/input_config.gd").new())
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(100, 1, 100)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.position = Vector3(10, 0.1, -10)
	rig = RIG.instantiate()
	mario.add_child(rig)
	mario.camera = rig
	check_camera_remapping()
	mario.create()
	step() # Prime native initialization before selecting the test action.
	mario.action = LibSM64.ACT_IDLE
	var camera := rig.get_node("Camera3D") as Camera3D
	var authored := camera.transform
	step(5)
	check(not rig._current_view.is_empty() and rig._native_id == mario.id, "rig receives original native Lakitu output")
	rig._process(0.0)
	check(camera.transform.is_equal_approx(authored), "native view preserves Camera3D's local transform")
	var view: Dictionary = rig._current_view
	check(view.position.is_finite() and view.focus.is_finite() and view.position.distance_to(view.focus) > 0.1, "native camera produces a finite view at a distant spawn")
	check(rig.camera_mode == rig.CameraMode.LAKITU, "original camera starts in Lakitu angle")
	c_press("libsm64_camera_actions_r")
	check(rig.camera_mode == rig.CameraMode.MARIO and rig._current_view.angle == 1, "R switches the native camera to Mario angle")
	c_press("libsm64_camera_actions_r")
	check(rig.camera_mode == rig.CameraMode.LAKITU and rig._current_view.angle == 2, "R switches the native camera back to Lakitu")
	c_press("libsm64_camera_actions_down")
	check((int(rig._current_view.movement_flags) & 2) != 0, "native C-Down selects far zoom")
	c_press("libsm64_camera_actions_up")
	check((int(rig._current_view.movement_flags) & 2) == 0 and not rig.first_person, "native C-Up first returns from far to normal")
	c_press("libsm64_camera_actions_up")
	step(30)
	check(rig.first_person and mario.action == LibSM64.ACT_FIRST_PERSON and rig._current_view.mode == 6, "C-Up enters native ACT_FIRST_PERSON and native C-Up camera mode")
	var before := mario._mario_interpolator.mario_state_current.position
	Input.action_press(mario.mario_inputs_stick_right)
	step(20)
	Input.action_release(mario.mario_inputs_stick_right)
	check(mario._mario_interpolator.mario_state_current.position.distance_to(before) < 0.01, "original first-person action uses stick for looking without walking")
	check(rig._current_view.position.is_finite(), "native look limits keep the view finite")
	c_press("libsm64_camera_actions_down")
	step(30)
	check(not rig.first_person and mario.action != LibSM64.ACT_FIRST_PERSON, "C-Down exits native C-Up and returns Mario to idle")
	var eye_before: Vector3 = rig._current_view.position
	c_press("libsm64_camera_actions_left")
	step(20)
	check(rig._current_view.position.distance_to(eye_before) > 0.1, "native C-Left actually rotates Lakitu")
	rig.set_locked(true)
	var frozen := rig.global_transform
	step(3)
	rig._process(0.0)
	check(rig.global_transform.is_equal_approx(frozen) and rig._native_id == -1, "cutscene lock suspends the native camera")
	rig.unlock_rig()
	step(2)
	check(rig._native_id == mario.id and not rig._current_view.is_empty(), "unlock reinitializes native Lakitu")
	rig._process(0.0)
	check(camera.transform.is_equal_approx(authored), "mode switches and locks preserve the child transform")
	# Direct API and rig must expose exactly the same native pose for the same input.
	mario.action = LibSM64.ACT_IDLE
	rig._reset_native()
	check(LibSM64.camera_init(mario.id, 0, 1, 16, Vector3.ZERO), "direct native camera initializes")
	var direct := LibSM64.camera_tick(mario.id, 0, 0, Vector2.ZERO)
	check(rig._initialize_native(), "rig initializes through the same native API")
	check((rig._current_view.position as Vector3).is_equal_approx(direct.position) and (rig._current_view.focus as Vector3).is_equal_approx(direct.focus), "rig has no extra follow algorithm: its initial pose equals native camera.c")
	check(not LibSM64.camera_init(-1) and LibSM64.camera_tick(-1, 0, 0, Vector2.ZERO).is_empty(), "invalid Mario IDs are rejected safely")
	check(not LibSM64.camera_init(mario.id, -1), "invalid level IDs cannot index native camera tables")
	check_scene_start_views()
	rig.play_lakitu_intro()
	check(camera.transform.is_equal_approx(authored) and camera.global_position.is_equal_approx(rig._current_position), "existing intro moves the rig without changing Camera3D")
	rig._intro_stage = 1
	rig._intro_frame = rig.INTRO_PIPE_TO_DIALOG_END - 1
	var endpoint: Vector3 = camera.global_position
	rig._update_intro_frame_forward()
	check(not rig._intro_playing and not rig._locked and rig._native_id == mario.id, "intro hands control to an initialized native Lakitu camera")
	check((rig._current_view.position as Vector3).distance_to(endpoint) < 0.0001, "generic cutscene completion seeds its endpoint instead of resetting the view")
	rig._reset_native()
	mario.delete()
	LibSM64Global.terminate()
	print("Native Lakitu camera: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
