extends Node3D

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
	var wipe = CustomGlobals.transition
	wipe.set_physics_process(false)
	check(wipe.get_parent() == CustomGlobals and wipe.layer == 128, "transition survives scene changes and overlays HUD and dialogue")
	for shape in ["star", "circle", "mario", "bowser", "color"]:
		wipe.start(shape, 20, Color.WHITE)
		check(wipe.rect.visible and wipe.frame == 0, "transition starts at its initial frame")
		for frame in 19:
			wipe.step()
		check(wipe.active and wipe.rect.visible, "closing transition holds until the final tick")
		wipe.step()
		check(not wipe.active and wipe.rect.visible, "closing transition covers scene loading")
		wipe.start(shape, 16, Color.WHITE, true)
		for frame in 16:
			wipe.step()
		check(not wipe.active and not wipe.rect.visible, "opening transition reveals and releases the destination")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes")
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
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	for action in [LibSM64.ACT_STANDING_DEATH, LibSM64.ACT_DEATH_ON_BACK, LibSM64.ACT_DEATH_ON_STOMACH, LibSM64.ACT_ELECTROCUTION, LibSM64.ACT_SUFFOCATION, LibSM64.ACT_WATER_DEATH, LibSM64.ACT_QUICKSAND_DEATH]:
		mario.water_level = 5.0 if action == LibSM64.ACT_WATER_DEATH else -1000.0
		mario.teleport(Vector3.ZERO)
		mario.health = 0xFF
		mario.action = action
		var requested := false
		for frame in 150:
			LibSM64.mario_tick(mario.id, inputs)
			var request := LibSM64.mario_take_warp_request(mario.id)
			if request != 0:
				check(request == 0x12, "native death animation requests WARP_OP_DEATH")
				check(LibSM64.mario_take_warp_request(mario.id) == 0, "warp request is consumed once per Mario")
				requested = true
				break
		check(requested, "native death animation reaches its warp trigger")
	mario.health = LibSM64Mario.FULL_HEALTH
	mario.teleport(Vector3(0, 10, 0))
	mario.lives = 6
	mario.action = LibSM64.ACT_SPECIAL_DEATH_EXIT
	var pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
	check(is_equal_approx(pose.velocity.y, 64.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)), "VCUTM launch death starts with native Y velocity 64")
	for frame in 11:
		pose = LibSM64.mario_tick(mario.id, inputs)[0]
	check(is_equal_approx(pose.forward_velocity, -24.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)), "VCUTM launch death uses native backward speed 24 after its delay")
	for frame in 180:
		pose = LibSM64.mario_tick(mario.id, inputs)[0]
		mario._mario_interpolator.mario_state_current = pose
		mario._update_non_lerped_members_from_mario_state()
	check(mario.lives == 5, "native launch death removes one life on landing")
	mario.delete()
	LibSM64Global.terminate()
	print("Warp transitions: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
