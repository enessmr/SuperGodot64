extends Node
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
	var castle := preload("res://assets/castle_interior.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	var dialog: CanvasLayer
	for i in 120:
		await get_tree().process_frame
		dialog = get_tree().get_first_node_in_group("sm64_dialog")
		if is_instance_valid(dialog):
			break
	if not is_instance_valid(dialog):
		push_error("Castle scene did not start Bowser's welcome")
		get_tree().quit(1)
		return
	dialog.set_process(false)
	for i in 12:
		dialog._tick()
	dialog._view.queue_redraw()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/sm64-castle-welcome.png")
	for i in 600:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			break
	await get_tree().process_frame
	if CustomGlobals.castle_welcome_pending or SaveManager.file_exists("d"):
		push_error("Welcome must be consumed without creating a save file")
		get_tree().quit(1)
		return
	print("Castle welcome scene integration passed")
	get_tree().quit()
