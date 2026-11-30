extends Node3D
const RIG = preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.tscn")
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
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.position = Vector3(0, 10, 0)
	var rig = RIG.instantiate()
	mario.add_child(rig)
	mario.camera = rig
	mario.create()
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	rig._initialize_native()
	rig._process(0.0)
	var lens := rig.get_node("Camera3D") as Camera3D
	var initial := lens.global_transform
	var initial_native: Dictionary = rig._current_view.duplicate(true)
	check(not initial_native.is_empty(), "SM64 camera starts normally")
	check(rig.set_freecam_active(true), "debug freecam activates")
	check(lens.global_transform.is_equal_approx(initial), "entry starts at the existing lens, including its child offset")
	check(rig.debug_camera_driver == 1, "Inspector shows active freecam driver")
	Input.action_press(&"debug_freecam_forward")
	Input.action_press(mario.mario_inputs_stick_up)
	Input.action_press(mario.mario_inputs_button_a)
	var inputs := mario._make_mario_inputs()
	check(inputs.stick == Vector2.ZERO and not inputs.button_a, "freecam movement never controls Mario")
	check(not mario.try_spin(), "debug controls cannot spin Mario")
	rig._process(0.5)
	var distance: float = lens.global_position.distance_to(initial.origin)
	check(is_equal_approx(distance, rig.freecam_speed * 0.5), "movement speed uses elapsed time")
	rig._on_mario_tick()
	check(rig._current_view == initial_native, "native camera history is held while freecam owns view")
	Input.action_press(&"debug_freecam_boost")
	var before_boost := lens.global_position
	rig._process(0.25)
	check(is_equal_approx(lens.global_position.distance_to(before_boost), rig.freecam_speed * rig.freecam_boost * 0.25), "Shift boosts freecam speed")
	Input.action_release(&"debug_freecam_boost")
	Input.action_release(&"debug_freecam_forward")
	Input.action_press(&"debug_freecam_up")
	var before_up := lens.global_position
	rig._process(0.25)
	check(lens.global_position.is_equal_approx(before_up + Vector3.UP * rig.freecam_speed * 0.25), "E ascends in world space")
	Input.action_release(&"debug_freecam_up")
	Input.action_release(mario.mario_inputs_stick_up)
	Input.action_release(mario.mario_inputs_button_a)
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	rmb.pressed = true
	rig._unhandled_input(rmb)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(40, -100000)
	rig._unhandled_input(motion)
	rig._process(0.0)
	check(lens.global_transform.basis.is_finite() and absf(rig._freecam_pitch) < PI * 0.5, "mouse look clamps pitch without flipping")
	rmb.pressed = false
	rig._unhandled_input(rmb)
	check(not rig._freecam_looking, "releasing right mouse ends look capture")
	check(rig.set_freecam_active(false), "can return to SM64")
	check(lens.global_transform.is_equal_approx(initial), "return restores original SM64 view")
	check(rig._current_view == initial_native, "switching preserves native mode and history")
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	rig._process(0.0)
	check(rig._native_id == mario.id and not rig._current_view.is_empty() and lens.global_transform.origin.is_finite() and lens.global_transform.basis.is_finite(), "native SM64 camera ticks resume after leaving freecam")
	Input.action_press(mario.mario_inputs_button_a)
	check(mario._make_mario_inputs().button_a, "Mario controls resume")
	Input.action_release(mario.mario_inputs_button_a)
	var toggle := InputEventAction.new()
	toggle.action = &"debug_freecam_toggle"
	toggle.pressed = true
	rig._unhandled_input(toggle)
	check(rig.is_freecam_active(), "F7 action enters freecam")
	rig._unhandled_input(toggle)
	check(not rig.is_freecam_active(), "F7 action returns to SM64")
	rig.debug_camera_driver = 1
	check(rig.is_freecam_active(), "Inspector can select freecam")
	rig.set_locked(true)
	check(not rig.is_freecam_active() and not rig.set_freecam_active(true), "cutscenes take ownership and prevent freecam entry")
	rig.set_locked(false)
	rig.debug_freecam_enabled = false
	check(not rig.set_freecam_active(true), "Inspector debug checkbox disables freecam")
	rig.debug_freecam_enabled = true
	rig.set_freecam_active(true)
	rig.debug_freecam_enabled = false
	rig._process(0.0)
	check(not rig.is_freecam_active(), "disabling active debug mode restores SM64")
	mario.delete()
	print("Debug freecam: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
