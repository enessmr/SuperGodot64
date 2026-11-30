extends Node3D

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var yoshi := preload("res://models/yoshi3d.tscn").instantiate() as Yoshi3D
	add_child(yoshi)
	yoshi.set_process(false)
	yoshi.set_physics_process(false)
	
	# 1. Shadow check
	for mesh in yoshi.meshes:
		assert(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED, "Mesh %s must cast double-sided dynamic shadow" % mesh.name)
	
	# 2. Walk animation speed scaling check
	var mock_mario := Node3D.new()
	mock_mario.set_script(preload("res://addons/libsm64_godot/libsm64_mario/libsm64_mario.gd"))
	mock_mario._id = 0
	mock_mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	yoshi.mario = mock_mario
	yoshi.mounted = true
	
	# Fake state interpolator current pose: slow walk (2.4 units/s)
	var slow_state := LibSM64MarioState.new()
	slow_state.velocity = Vector3(2.4, 0, 0)
	slow_state.action = LibSM64.ACT_WALKING
	mock_mario._mario_interpolator.mario_state_current = slow_state
	
	yoshi.animation_index = 1
	yoshi.animation_frame = 0.0
	yoshi._process(0.1) # 0.1s step
	var slow_frame_advance := yoshi.animation_frame
	
	# Fast run (12.0 units/s)
	var fast_state := LibSM64MarioState.new()
	fast_state.velocity = Vector3(12.0, 0, 0)
	fast_state.action = LibSM64.ACT_WALKING
	mock_mario._mario_interpolator.mario_state_current = fast_state
	
	yoshi.animation_index = 1
	yoshi.animation_frame = 0.0
	yoshi._process(0.1) # 0.1s step
	var fast_frame_advance := yoshi.animation_frame
	
	print("Walk animation advance in 0.1s: slow (2.4 u/s) = %f, fast (12.0 u/s) = %f" % [slow_frame_advance, fast_frame_advance])
	assert(fast_frame_advance > slow_frame_advance * 2.0, "Fast speed must advance walking animation significantly faster than slow speed")
	
	print("Yoshi features regression test passed!")
	get_tree().quit(0)
