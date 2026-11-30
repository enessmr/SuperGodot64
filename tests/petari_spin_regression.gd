extends Node3D

const SPIN_GROUND := 0x0000047F
const SPIN_AIR := 0x000008BF
const GROUND_ARG := 0x534D4701
const AIR_ARG := 0x534D4702

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	check(LibSM64Global.init(), "native library initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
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
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	var input := LibSM64MarioInputs.new()
	input.cam_look = Vector2(0, 1)
	mario.action = LibSM64.ACT_IDLE
	LibSM64.mario_tick(mario.id, input)
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_TWIRLING, GROUND_ARG)
	var ground: LibSM64MarioState = LibSM64.mario_tick(mario.id, input)[0]
	check(int(ground.action) == SPIN_GROUND, "ground spin enters Petari ground action")
	check(absf(ground.velocity.y) < 0.1, "ground spin does not launch Mario")
	for tick in 11:
		ground = LibSM64.mario_tick(mario.id, input)[0]
	check(int(ground.action) == SPIN_GROUND, "ground spin remains active through 24 Petari frames")
	ground = LibSM64.mario_tick(mario.id, input)[0]
	check(int(ground.action) != SPIN_GROUND, "ground spin ends after 25 Petari frames")
	LibSM64.set_mario_position(mario.id, Vector3(0, 6, 0))
	mario.action = LibSM64.ACT_FREEFALL
	mario.face_angle = 0.0
	mario.forward_velocity = 7.8 # 26 SM64 units per 30 Hz frame.
	mario.velocity = Vector3(0, 0, 7.8)
	LibSM64.set_mario_action_arg(mario.id, LibSM64.ACT_TWIRLING, AIR_ARG)
	var air: LibSM64MarioState = LibSM64.mario_tick(mario.id, input)[0]
	check(int(air.action) == SPIN_AIR, "air spin enters Petari air action")
	check(absf(air.velocity.y - 6.9) < 0.1, "air spin uses two Petari gravity steps")
	check(absf(air.velocity.x + 3.0) < 0.1, "air launch uses the Petari speed ratio")
	var first_horizontal := air.velocity.x
	input.stick = Vector2(1, 0) # Opposite the launch direction.
	for tick in 9:
		air = LibSM64.mario_tick(mario.id, input)[0]
	check(air.velocity.x > first_horizontal and air.velocity.x < 0.0, "backward input reduces forward spin travel")
	check(int(air.action) == SPIN_AIR, "air spin lasts 24 Petari frames")
	for tick in 2:
		air = LibSM64.mario_tick(mario.id, input)[0]
	check(int(air.action) != SPIN_AIR, "air spin ends after 24 Petari frames")
	mario.delete()
	print("Petari spin: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
