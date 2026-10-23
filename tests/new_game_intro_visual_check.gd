extends Node
var mario: LibSM64Mario
var intro: NewGameIntro

func _ready() -> void:
	_run.call_deferred()

func step(frames: int) -> void:
	for i in frames:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	mario._update_lerped_members_from_mario_state(1.0)
	mario._update_mesh(1.0)
	intro.render_intro(1.0)
	print("Visual intro frame ", intro._camera_fly_frame, " native ", LibSM64.mario_intro_state(mario.id, 0), " Mario ", mario.global_position)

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
	CustomGlobals.new_game_intro = true
	var castle := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	mario = castle.get_node("LibSM64Mario")
	intro = castle.get_node("NewGameIntro")
	mario.set_process(false)
	mario.set_physics_process(false)
	intro.set_process(false)
	mario.get_node("CameraRig").set_process(false)
	mario.get_node("CameraRig").set_physics_process(false)
	step(115)
	await capture("/tmp/sm64-castle-letter.png")
	step(47)
	await capture("/tmp/sm64-castle-peach-blink.png")
	step(408)
	intro.render_intro(0.0)
	await capture("/tmp/sm64-castle-interpolation-0.png")
	intro.render_intro(0.5)
	await capture("/tmp/sm64-castle-interpolation-half.png")
	intro.render_intro(1.0)
	await capture("/tmp/sm64-castle-lakitu-close.png")
	step(400)
	await capture("/tmp/sm64-castle-lakitu.png")
	step(400)
	await capture("/tmp/sm64-castle-pipe.png")
	step(70)
	var dialog = intro._dialog
	dialog.set_process(false)
	for i in 400:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			break
	await get_tree().process_frame
	step(19)
	await capture("/tmp/sm64-castle-camera-before-handoff.png")
	var rig = mario.get_node("CameraRig")
	var handoff_eye: Vector3 = rig.camera.global_position
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	print("Castle handoff displacement ", handoff_eye.distance_to(rig.camera.global_position))
	await capture("/tmp/sm64-castle-camera-after-handoff.png")
	rig.set_process(true)
	for i in 4:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		rig._process(0)
		print("Castle gameplay camera displacement ", handoff_eye.distance_to(rig.camera.global_position))
	await capture("/tmp/sm64-castle-camera-gameplay.png")
	get_tree().quit()
