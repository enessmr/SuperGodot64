extends Node
func _ready() -> void:
	_run.call_deferred()
func capture(path: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
	CustomGlobals.new_game_intro = false
	var castle := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	var mario: LibSM64Mario = castle.get_node("LibSM64Mario")
	var rig = mario.get_node("CameraRig")
	var bridge = castle.get_node("BridgeLakitu")
	mario.set_process(false)
	mario.set_physics_process(false)
	rig.set_process(false)
	rig.set_physics_process(false)
	bridge.set_process(false)
	bridge.set_physics_process(false)
	await get_tree().process_frame
	await get_tree().physics_frame
	mario.teleport(castle.get_node("castleSCALEVERTEX").global_transform * Vector3(0, 10, -10))
	mario.face_angle = PI
	mario.action = LibSM64.ACT_IDLE
	for i in 20:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	rig._scene_start_pending = false
	rig._reset_native()
	rig._initialize_native()
	rig._process(0)
	print("Bridge trigger world position ", mario.global_position, " eligible ", bridge.can_trigger())
	for i in 1000:
		bridge.tick()
		if is_instance_valid(bridge.dialog):
			break
	if not is_instance_valid(bridge.dialog):
		push_error("Bridge did not reach tutorial")
		get_tree().quit(1)
		return
	bridge.dialog.set_process(false)
	for i in 12:
		bridge.tick()
		bridge.dialog._tick()
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	mario._update_mesh(1.0)
	bridge.render_pose(1.0)
	await capture("/tmp/sm64-bridge-dialog.png")
	var dialog = bridge.dialog
	for i in 90:
		if dialog.state == dialog.State.OPEN and dialog.page == 0:
			dialog._confirm = true
		dialog._tick()
		bridge.tick()
		if dialog.page >= 1 and dialog.state == dialog.State.OPEN:
			break
	if dialog.page != 1:
		push_error("Bridge dialog did not reach its second page")
		get_tree().quit(1)
		return
	for i in 24:
		bridge.tick()
	mario._update_lerped_members_from_mario_state(1.0)
	mario._update_mesh(1.0)
	bridge.render_pose(1.0)
	dialog._view.queue_redraw()
	await capture("/tmp/sm64-bridge-dialog-page-two.png")
	for i in 600:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			break
	await get_tree().process_frame
	for i in 15:
		bridge.tick()
	for i in 2:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	mario._update_mesh(1.0)
	bridge.render_pose(1.0)
	await capture("/tmp/sm64-bridge-finished.png")
	print("Bridge visual check completed")
	get_tree().quit()
