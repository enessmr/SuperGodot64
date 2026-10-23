extends Node3D

var mario: LibSM64Mario
const TEST_SCENE := "res://tests/death_plane_regression.tscn"

func check(value: bool, message: String) -> void:
	CustomGlobals.set_meta("death_checks", int(CustomGlobals.get_meta("death_checks", 0)) + 1)
	if not value:
		CustomGlobals.set_meta("death_failures", int(CustomGlobals.get_meta("death_failures", 0)) + 1)
		push_error(message)
	else:
		print("PASS: ", message)

func _ready() -> void:
	_run.call_deferred()

func _exit_tree() -> void:
	if is_instance_valid(mario):
		mario.delete()
	LibSM64Global.terminate()

func _run() -> void:
	CustomGlobals.course_number = 0
	var stage := int(CustomGlobals.get_meta("death_stage", 0))
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes after scene transition")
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
	mario = LibSM64Mario.new()
	mario.position.y = 0.1
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.create()
	check(mario.id >= 0, "native Mario creates")
	await get_tree().process_frame
	var plane := DeathPlane3D.new()
	add_child(plane)
	plane.set_physics_process(false)
	plane._mario = mario
	plane.exit_delay = 0
	if stage == 0:
		check(plane.contains_fall(Vector3(9, -5, 9)), "plane detects a fall far from its center")
		check(not plane.contains_fall(Vector3(11, -5, 0)), "plane excludes falls outside its footprint")
		check(not plane.contains_fall(Vector3(0, 1, 0)), "plane excludes Mario above its surface")
		plane.scale = Vector3(2, 1, 3)
		check(plane.contains_fall(Vector3(19, -5, 29)), "scaled footprint detects its full extent")
		plane.infinite_plane = true
		check(plane.contains_fall(Vector3(1000, -5, 1000)), "infinite plane catches falls anywhere")
		var legacy := DeathPlane.new()
		legacy.secret_level_plane = true
		check(legacy.secret_course, "old secret death planes use the new recovery behavior")
		legacy.free()
		CustomGlobals.remember_course_return(TEST_SCENE, Transform3D(Basis.IDENTITY, Vector3(3, 0, 4)))
		CustomGlobals.set_meta("death_stage", 1)
		plane._die()
		return
	check(CustomGlobals.pending_course_exit.is_empty(), "destination consumes the pending exit once")
	check(mario.lives == (4 if stage == 1 else 3), "life loss waits for native death landing")
	check(mario.global_position.is_equal_approx(Vector3(3, 0, 4)), "destination places Mario at the remembered entrance")
	if stage == 1:
		check(mario.action == LibSM64.ACT_DEATH_EXIT, "normal death uses the native painting ejection action")
	else:
		check(mario.action == LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE and mario.health == LibSM64Mario.FULL_HEALTH, "secret warp-floor return uses its airborne spawn without losing health")
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	for frame in 150:
		var pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
		mario._mario_interpolator.mario_state_current = pose
		mario._update_non_lerped_members_from_mario_state()
	check(mario.lives == 3, "landing and recovery do not subtract another life")
	check(mario.health == LibSM64Mario.FULL_HEALTH, "native landing recovery finishes at full health")
	if stage == 1:
		plane.secret_course = true
		CustomGlobals.set_meta("death_stage", 2)
		plane._die()
		return
	var failures := int(CustomGlobals.get_meta("death_failures", 0))
	print("DEATH PLANE REGRESSION: %d checks, %d failures" % [int(CustomGlobals.get_meta("death_checks", 0)), failures])
	get_tree().quit(1 if failures else 0)
