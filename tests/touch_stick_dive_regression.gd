extends Node3D
var failures := 0
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	assert(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"))
	assert(LibSM64Global.init())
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
	var stick = load("res://assets/touch_control.gd").new()
	# Test each octagon edge midpoint, where the original gate lost strength.
	for i in 8:
		var direction := Vector2.RIGHT.rotated((i + 0.5) * PI / 4)
		var input := LibSM64MarioInputs.new()
		input.cam_look = Vector2(0, 1)
		var id := LibSM64.mario_create(Vector3(0, 0.1, 0))
		if id < 0:
			push_error("Mario creation failed")
			get_tree().quit(1)
			return
		input.stick = stick._octagon_limit(direction * stick.OCTAGON_APOTHEM)
		var output: Array
		for frame in 150: output = LibSM64.mario_tick(id, input)
		input.button_b = true
		output = LibSM64.mario_tick(id, input)
		if output[0].action != LibSM64.ACT_DIVE:
			failures += 1
			push_error("Edge midpoint %d failed to dive, action %s speed %s" % [i, output[0].action, output[0].forward_velocity])
		LibSM64.mario_delete(id)
	stick.free()
	print("Touch stick native dive: 8 directions, %d failures" % failures)
	get_tree().quit(1 if failures else 0)
