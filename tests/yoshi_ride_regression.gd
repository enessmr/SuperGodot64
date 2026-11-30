extends Node3D

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	assert(ProjectSettings.globalize_path("user://").begins_with("/tmp/"))
	assert(SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64"))
	SaveManager.active_save = SaveManager.empty_record()
	assert(not SaveManager.yoshi_ride_unlocked())
	var level := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().physics_frame
	await get_tree().physics_frame
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	var yoshi: Node3D = level.castle_population.find_child("Yoshi", true, false)
	assert(mario.id >= 0 and yoshi != null)
	for node in [level] + level.find_children("*", "", true, false):
		node.set_physics_process(false)
		node.set_process(false)
	var approach: Vector3 = yoshi.global_position + Vector3(0, 0, 1)
	mario.teleport(approach)
	mario.face_angle = -PI * 0.5
	mario.action = LibSM64.ACT_IDLE
	var event := InputEventAction.new()
	event.action = mario.mario_inputs_button_a
	event.pressed = true
	yoshi._input(event)
	yoshi.actor._input(event)
	assert(yoshi.riding and mario.external_motion_controller == yoshi.actor)
	var inputs := LibSM64MarioInputs.new()
	var ride_output: Array = yoshi.actor.tick_mario(inputs)
	assert(int(ride_output[0].anim_id) == Yoshi3D.RIDER_POSE_BASE)
	var ride_vertices: PackedVector3Array = ride_output[1][Mesh.ARRAY_VERTEX]
	var rider_min_y := INF
	var rider_max_y := -INF
	for vertex in ride_vertices:
		rider_min_y = minf(rider_min_y, vertex.y)
		rider_max_y = maxf(rider_max_y, vertex.y)
	assert(rider_min_y - mario.global_position.y > 0.5)
	assert(rider_max_y - mario.global_position.y < 3.0)
	yoshi.actor._process(0.01)
	yoshi._tick()
	assert(yoshi.actor.global_position.distance_to(yoshi.mario_position()) < 0.05)
	var mario_forward := Vector3(-cos(mario.face_angle), 0.0, sin(mario.face_angle))
	var expected_seat: Vector3 = Vector3.UP * yoshi.actor.rider_height - mario_forward * yoshi.actor.rider_back_offset
	assert(mario._mesh_instance.global_position.distance_to(expected_seat) < 0.001)
	var yoshi_head: Node3D = yoshi.actor.get_node("Model/Skeleton3D/HeadAttachment")
	var yoshi_body: Node3D = yoshi.actor.get_node("Model/Skeleton3D/BodyAttachment")
	var max_forward := -INF
	for vertex in ride_vertices:
		var forward_depth: float = (vertex - mario.global_position).dot(mario_forward)
		max_forward = maxf(max_forward, forward_depth)
	assert((yoshi_head.global_position - yoshi_body.global_position).dot(mario_forward) > 0.0)
	assert((yoshi_head.global_position - mario.global_position).dot(mario_forward) - (max_forward - yoshi.actor.rider_back_offset) > 0.35)
	inputs.button_z = true
	yoshi.actor.tick_mario(inputs)
	assert(not yoshi.riding and mario.external_motion_controller == null)
	assert(mario._mesh_instance.global_position == Vector3.ZERO)
	mario.action = LibSM64.ACT_IDLE
	var standalone := preload("res://models/yoshi3d.tscn").instantiate() as Yoshi3D
	standalone.mario = mario
	level.add_child(standalone)
	standalone.global_position = mario.global_position + Vector3(0, 0, -1)
	assert(standalone.debug_ride_without_unlock and standalone._ride_collider != null)
	assert(standalone.animation_player.get_animation("Jump").loop_mode == Animation.LOOP_NONE)
	assert(not bool(standalone.data.animations[2].loop))
	for clip_name in ["Flutter", "Fall", "FallStatic"]:
		assert(standalone.animation_player.has_animation(clip_name))
		assert(standalone.animation_player.get_animation(clip_name).get_track_count() == 48)
	assert(standalone.animation_player.get_animation("Flutter").loop_mode == Animation.LOOP_LINEAR)
	assert(standalone.animation_player.get_animation("Fall").loop_mode == Animation.LOOP_NONE)
	assert(standalone.animation_player.get_animation("FallStatic").loop_mode == Animation.LOOP_NONE)
	standalone.pose_animation(2, 100.0)
	assert(standalone.animation_player.current_animation_position <= standalone.animation_player.get_animation("Jump").length)
	standalone.pose_animation(0, 0.0)
	standalone.debug_ride_without_unlock = false
	assert(not standalone.can_mount())
	standalone.debug_ride_without_unlock = true
	standalone._input(event)
	assert(standalone.mounted and mario.external_motion_controller == standalone)
	assert(standalone._ride_collider.collision_layer == 0)
	standalone._process(0.033)
	assert(standalone.global_position.distance_to(mario.global_position) < 0.05)
	var solo_inputs := LibSM64MarioInputs.new()
	solo_inputs.button_z = true
	standalone.tick_mario(solo_inputs)
	assert(not standalone.mounted and standalone._ride_collider.collision_layer != 0)
	assert(standalone.autoplay)
	mario.teleport(standalone.global_position + Vector3.UP * 1.8)
	mario.action = LibSM64.ACT_FREEFALL
	mario.velocity = Vector3(0, -2, 0)
	standalone._physics_process(0.016)
	assert(standalone.mounted)
	standalone.dismount()
	for pose_index in 5:
		LibSM64.call("set_mario_animation", mario.id, Yoshi3D.RIDER_POSE_BASE + pose_index)
		var pose_output: Array = LibSM64.mario_tick(mario.id, LibSM64MarioInputs.new())
		assert(int(pose_output[0].anim_id) == Yoshi3D.RIDER_POSE_BASE + pose_index)
		assert((pose_output[1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0)
	LibSM64.call("set_mario_animation", mario.id, -1)
	print("Yoshi ride: mount, follow, seat, dismount passed")
	get_tree().quit()
