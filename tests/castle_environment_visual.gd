extends Node3D
## GPU smoke test and reproducible waterfall screenshot.
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	CustomGlobals.never_entered_castle = false
	var level := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().physics_frame
	var water: Node3D = level.castle_water
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	var camera := Camera3D.new()
	add_child(camera)
	var target := water.to_global(Vector3(-63,8,-60))
	camera.global_position = target+Vector3(31,23,38)
	camera.look_at(target)
	camera.make_current()
	for i in 45:
		water._physics_process(1.0/30.0)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/castle-waterfall.png")
	print("Castle waterfall rendered to /tmp/castle-waterfall.png")
	get_tree().quit()
