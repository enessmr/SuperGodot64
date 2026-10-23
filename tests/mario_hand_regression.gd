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
	mario.hand_state = LibSM64.MARIO_HAND_PEACE_SIGN
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	var input := LibSM64MarioInputs.new()
	input.cam_look = Vector2(0, 1)
	for frame in 12:
		LibSM64.mario_tick(mario.id, input)
		check(LibSM64.get_mario_hand_state(mario.id) == 2, "peace override persists after action resets")
	var peace_geometry: Array = LibSM64.mario_tick(mario.id, input)[1]
	mario.hand_state = LibSM64.MARIO_HAND_AUTOMATIC
	var fist_geometry: Array = LibSM64.mario_tick(mario.id, input)[1]
	check(LibSM64.get_mario_hand_state(mario.id) == 0, "automatic restores idle fists")
	check(peace_geometry[Mesh.ARRAY_VERTEX] != fist_geometry[Mesh.ARRAY_VERTEX], "peace changes actual mesh geometry")
	mario.hand_state = 2
	mario.action = LibSM64.ACT_WALKING
	LibSM64.mario_tick(mario.id, input)
	check(LibSM64.get_mario_hand_state(mario.id) == 2, "action change preserves override")
	mario._tick()
	check(mario._mario_interpolator.array_mesh_triangles_previous == mario._mario_interpolator.array_mesh_triangles_current, "hand transition skips mesh topology blending")
	var second_id := LibSM64.mario_create(Vector3(5, 0, 0))
	LibSM64.mario_tick(second_id, input)
	check(LibSM64.get_mario_hand_state(second_id) == 0, "override is per Mario")
	LibSM64.set_mario_hand_state(mario.id, 99)
	check(LibSM64.get_mario_hand_state(mario.id) == 2, "invalid hand value leaves override intact")
	check(LibSM64.get_mario_hand_state(-1) == -1, "invalid Mario getter is safe")
	LibSM64.mario_delete(second_id)
	mario.delete()
	mario.hand_state = -1
	mario.create()
	LibSM64.mario_tick(mario.id, input)
	check(LibSM64.get_mario_hand_state(mario.id) == 0, "recreated instance starts with automatic hands")
	mario.delete()
	mario.queue_free()
	floor_mesh.queue_free()
	handler.queue_free()
	await get_tree().process_frame
	print("Mario hands: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
