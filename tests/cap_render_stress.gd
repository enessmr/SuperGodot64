extends Node3D

var mario: LibSM64Mario
var failures := 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") or not LibSM64Global.init():
		get_tree().quit(1)
		return
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 1, 20)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.14, 0.21, 0.26)
	floor_mesh.material_override = floor_material
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var surfaces := LibSM64StaticSurfacesHandler.new()
	add_child(surfaces)
	surfaces.load_static_surfaces()
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 1.4, 2.1)
	add_child(camera)
	camera.look_at(Vector3(0, 1.1, 0))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -30, 0)
	light.light_energy = 1.8
	add_child(light)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_SKY
	world.environment.sky = Sky.new()
	world.environment.sky.sky_material = ProceduralSkyMaterial.new()
	world.environment.background_color = Color(0.08, 0.1, 0.13)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.7
	add_child(world)
	mario = LibSM64Mario.new()
	_isolate_inputs(mario)
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.camera = camera
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	var modes := {"normal":0, "wing":8, "metal":4, "metal_wing":12, "metal_vanish_wing":14, "metal_wing_again":12, "normal_again":0}
	for label in modes:
		mario.flags = modes[label] | LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
		mario.extend_cap(60.0)
		var max_tick_us := 0
		var max_frame_us := 0
		var phase_started := Time.get_ticks_usec()
		for frame in 120:
			var frame_started := Time.get_ticks_usec()
			if frame % 2 == 0:
				var tick_started := Time.get_ticks_usec()
				mario._tick()
				mario._update_non_lerped_members_from_mario_state()
				max_tick_us = maxi(max_tick_us, Time.get_ticks_usec() - tick_started)
			mario._update_mesh(0.5 if frame % 2 == 0 else 1.0)
			await get_tree().process_frame
			max_frame_us = maxi(max_frame_us, Time.get_ticks_usec() - frame_started)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/cap-render-" + label + ".png")
		print("CAP_RENDER ", label, " native_max_us=", max_tick_us, " frame_max_us=", max_frame_us, " phase_us=", Time.get_ticks_usec() - phase_started)
		if max_frame_us > 2000000:
			failures += 1
	mario.delete()
	LibSM64Global.terminate()
	for child in get_children():
		child.free()
	await _run_battlefield()
	print("CAP_RENDER failures=", failures)
	get_tree().quit(1 if failures else 0)

func _run_battlefield() -> void:
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	var level: Node3D = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	_isolate_inputs(level.get_node("LibSM64Mario"))
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	for frame in 120:
		await get_tree().process_frame
	mario = level.get_node("LibSM64Mario")
	for cap in [LibSM64.MARIO_METAL_CAP, LibSM64.MARIO_WING_CAP, LibSM64.MARIO_VANISH_CAP]:
		print("CAP_RENDER BOB granting ", cap, " action=", mario.action_name)
		mario.interact_cap(cap, 60.0)
		print("CAP_RENDER BOB granted ", cap)
		var max_frame_us := 0
		for frame in 300:
			var started := Time.get_ticks_usec()
			await get_tree().process_frame
			max_frame_us = maxi(max_frame_us, Time.get_ticks_usec() - started)
			if frame % 60 == 0:
				print("CAP_RENDER BOB cap=", cap, " frame=", frame, " flags=", mario.flags, " action=", mario.action_name)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/cap-render-bob-" + str(cap) + ".png")
		print("CAP_RENDER BOB cap=", cap, " frame_max_us=", max_frame_us)
		if max_frame_us > 2000000:
			failures += 1
	# Exercise mesh interpolation during movement with all three caps active.
	print("CAP_RENDER BOB moving with MVWC")
	Input.action_press(mario.mario_inputs_stick_up, 0.6)
	Input.action_press(mario.mario_inputs_button_a)
	var movement_max_us := 0
	for frame in 240:
		if frame == 30:
			Input.action_release(mario.mario_inputs_button_a)
		if frame == 90:
			Input.action_release(mario.mario_inputs_stick_up)
		var started := Time.get_ticks_usec()
		await get_tree().process_frame
		movement_max_us = maxi(movement_max_us, Time.get_ticks_usec() - started)
	print("CAP_RENDER BOB MVWC movement frame_max_us=", movement_max_us)
	if movement_max_us > 2000000:
		failures += 1
	level.queue_free()
	await get_tree().process_frame

func _isolate_inputs(player: LibSM64Mario) -> void:
	# A focused render-test window must not pick up the user's gameplay keys.
	for suffix in ["stick_left", "stick_right", "stick_up", "stick_down", "button_a", "button_b", "button_z"]:
		var action := StringName("cap_render_test_" + suffix)
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		Input.action_release(action)
		player.set("mario_inputs_" + suffix, action)
