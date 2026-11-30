extends Node3D

var failures := 0
var checks := 0
var _gravity_yoshi: Yoshi3D
signal gravity_checked

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_gravity_yoshi):
		return
	var yoshi := _gravity_yoshi
	_gravity_yoshi = null
	yoshi.global_position = Vector3(12, 8, 0)
	yoshi.vertical_velocity = 0.0
	yoshi.step_unmounted_gravity(1.0 / 30.0)
	check(yoshi.position.y < 8.0 and yoshi.position.y > 7.9, "unmounted Yoshi begins falling instead of snapping to the floor")
	for tick in 120:
		yoshi.step_unmounted_gravity(1.0 / 30.0)
	check(yoshi.grounded and absf(yoshi.position.y) < 0.01, "standalone Yoshi lands on the floor")
	check(is_zero_approx(yoshi.vertical_velocity), "landing clears Yoshi's fall speed")
	var npc_root := Node3D.new()
	add_child(npc_root)
	yoshi.reparent(npc_root)
	yoshi.position = Vector3.ZERO
	npc_root.position = Vector3(12, 6, 0)
	yoshi.managed_by_npc = true
	yoshi.vertical_velocity = 5.0
	for tick in 120:
		yoshi.step_unmounted_gravity(1.0 / 30.0, npc_root)
	check(yoshi.grounded and absf(npc_root.position.y) < 0.01, "NPC root falls and lands after an airborne dismount")
	check(yoshi.position.is_zero_approx(), "NPC gravity keeps the model attached to its root")
	gravity_checked.emit()

func _step(mario: LibSM64Mario, yoshi: Yoshi3D, inputs: LibSM64MarioInputs) -> Array:
	var output := yoshi.tick_mario(inputs)
	mario._mario_interpolator.mario_state_current = output[0]
	mario._mario_interpolator.mario_state_previous = output[0]
	mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	return output

func _rider_geometry(action: int) -> PackedVector3Array:
	var id := LibSM64.mario_create(Vector3.ZERO)
	LibSM64.set_mario_action(id, action)
	LibSM64.set_mario_face_angle(id, 0.0)
	LibSM64.set_mario_animation(id, Yoshi3D.RIDER_POSE_BASE)
	var output: Array = LibSM64.mario_tick(id, LibSM64MarioInputs.new())
	var vertices: PackedVector3Array = output[1][Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		vertices[i] -= output[0].position
	LibSM64.mario_delete(id)
	return vertices

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	check(LibSM64Global.init(), "native library initializes")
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
	var idle_vertices := _rider_geometry(LibSM64.ACT_IDLE)
	var turn_vertices := _rider_geometry(LibSM64.ACT_FINISH_TURNING_AROUND)
	check(idle_vertices.size() == turn_vertices.size(), "turnaround preserves rider mesh topology")
	var max_difference := 0.0
	for i in mini(idle_vertices.size(), turn_vertices.size()):
		max_difference = maxf(max_difference, idle_vertices[i].distance_to(turn_vertices[i]))
	check(max_difference < 0.02, "turnaround does not turn the rider backward or distort his pose")
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	var yoshi := preload("res://models/yoshi3d.tscn").instantiate() as Yoshi3D
	yoshi.mario = mario
	add_child(yoshi)
	yoshi.set_process(false)
	yoshi.set_physics_process(false)
	check(yoshi.mount(), "standalone Yoshi mounts")
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	_step(mario, yoshi, inputs)
	mario.action = LibSM64.ACT_FINISH_TURNING_AROUND
	mario.forward_velocity = 2.4
	for tick in 40:
		_step(mario, yoshi, inputs)
	check(mario.action != LibSM64.ACT_FINISH_TURNING_AROUND, "rider override lets the turnaround animation finish")
	mario.teleport(Vector3.ZERO)
	mario.face_angle = 0.0
	mario.action = LibSM64.ACT_WALKING
	mario.forward_velocity = 9.6
	inputs.stick = Vector2(1, 0)
	_step(mario, yoshi, inputs)
	check(mario.action == LibSM64.ACT_TURNING_AROUND, "reversing while running opens the side flip window")
	inputs.button_a = true
	var output := _step(mario, yoshi, inputs)
	check(mario.action == LibSM64.ACT_SIDE_FLIP, "A during reversal starts a side flip")
	check(yoshi._side_flip_active and yoshi.mounted, "Yoshi remains mounted during the side flip")
	inputs.button_a = false
	output = _step(mario, yoshi, inputs)
	check(int(output[0].anim_id) == Yoshi3D.RIDER_POSE_BASE + 2, "side flip keeps Mario's seated airborne pose")
	yoshi._process(yoshi.side_flip_duration * 0.5)
	check(yoshi._model.transform.basis.y.normalized().dot(Vector3.UP) < -0.99, "Yoshi rolls upside down halfway through")
	check(mario._mesh_instance.global_basis.y.dot(Vector3.UP) < -0.99, "Mario rolls with Yoshi")
	yoshi._process(yoshi.side_flip_duration)
	check(yoshi._model.transform.is_equal_approx(yoshi._model_rest_transform), "Yoshi completes one roll and returns upright")
	check(mario._mesh_instance.global_basis.is_equal_approx(Basis.IDENTITY), "Mario completes the same roll")
	for tick in 60:
		_step(mario, yoshi, inputs)
		yoshi._process(1.0 / 30.0)
	check((int(mario.action) & LibSM64.ACT_FLAG_AIR) == 0, "Yoshi lands after the flip")
	check(not yoshi._side_flip_active and yoshi.mounted, "landing clears the flip and retains the rider")
	# Dismount during a second roll must clear both visual transforms immediately.
	mario.action = LibSM64.ACT_SIDE_FLIP
	_step(mario, yoshi, inputs)
	yoshi._process(yoshi.side_flip_duration * 0.5)
	yoshi.dismount()
	check(mario._mesh_instance.global_transform.is_equal_approx(Transform3D.IDENTITY), "dismount restores Mario's transform")
	check(yoshi._model.transform.is_equal_approx(yoshi._model_rest_transform), "dismount restores Yoshi's transform")
	output = LibSM64.mario_tick(mario.id, inputs)
	check(int(output[0].anim_id) < Yoshi3D.RIDER_POSE_BASE, "dismount restores native Mario animation")
	_gravity_yoshi = yoshi
	await gravity_checked
	mario.delete()
	print("Yoshi side flip: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
