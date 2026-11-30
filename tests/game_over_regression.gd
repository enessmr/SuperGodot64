extends Node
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
	check(ProjectSettings.globalize_path("user://").begins_with("/tmp/"), "test saves are isolated")
	if failures:
		get_tree().quit(1)
		return
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "ROM initializes")
	# Keep this runner outside the replaceable current scene.
	var stage := Node3D.new()
	get_tree().root.add_child(stage)
	get_tree().current_scene = stage
	var mario := LibSM64Mario.new()
	stage.add_child(mario)
	mario.set_physics_process(false)
	CustomGlobals.start_game()
	CustomGlobals.course_number = 1
	mario.lives = 0
	CustomGlobals.begin_course_exit(mario, true, "", "", false, 0)
	check(CustomGlobals.title_game_over and CustomGlobals.pending_course_exit.is_empty(), "zero lives schedules game over without another death ejection")
	await get_tree().scene_changed
	var title := get_tree().current_scene
	title.set_physics_process(false)
	check(title.scene_file_path == CustomGlobals.TITLE_SCENE and title.game_over, "death warps to Mario's Head in game-over mode")
	check(CustomGlobals.session_lives == 0, "title does not reset the exhausted session")
	title._intro_ticks = 0
	var start := InputEventKey.new()
	start.keycode = KEY_ENTER
	start.pressed = true
	title._input(start)
	for frame in 600:
		if CustomGlobals.transition.active and not CustomGlobals.transition.opening and CustomGlobals.transition.kind == "color":
			break
		await get_tree().process_frame
	check(CustomGlobals.transition.active and not CustomGlobals.transition.opening and CustomGlobals.transition.kind == "color", "file-select cover starts after preload")
	for tick in 16:
		CustomGlobals.transition.step()
	await get_tree().scene_changed
	var menu := get_tree().current_scene
	check(menu.scene_file_path == "res://assets/file_select/file_select.tscn", "Start from game over enters file select")
	menu.set_physics_process(false)
	check(CustomGlobals.pending_reveal.is_empty() and CustomGlobals.transition.active and CustomGlobals.transition.opening and CustomGlobals.transition.kind == "color", "file select consumes the incoming cover and starts its white reveal")
	check(CustomGlobals.transition.rect.material.get_shader_parameter("fade_color") == Color.WHITE and CustomGlobals.transition.duration == 16, "file reveal uses the decomp's sixteen-frame white fade")
	var capture := "--capture-file-fade" in OS.get_cmdline_user_args()
	if capture:
		CustomGlobals.transition.set_physics_process(false)
		CustomGlobals.transition.set_process(false)
	for tick in 8:
		CustomGlobals.transition.step()
	var midpoint: float = CustomGlobals.transition.rect.material.get_shader_parameter("progress")
	check(midpoint > 0.0 and midpoint < 1.0 and CustomGlobals.transition.rect.visible, "white cover fades gradually during file-select entry")
	if capture:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/file-fade-midpoint.png")
	for tick in 8:
		CustomGlobals.transition.step()
	check(not CustomGlobals.transition.active and not CustomGlobals.transition.rect.visible, "white overlay clears completely after the file-select reveal")
	if capture:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/file-fade-complete.png")
		CustomGlobals.transition.set_physics_process(true)
		CustomGlobals.transition.set_process(true)
	menu._select_file("a")
	check(CustomGlobals.session_lives == 4, "choosing a file starts a fresh four-life game")
	# Test the empty demo table without waiting 800 real-time frames.
	get_tree().change_scene_to_file(CustomGlobals.TITLE_SCENE)
	await get_tree().scene_changed
	title = get_tree().current_scene
	title.set_physics_process(false)
	title._intro_ticks = 0
	title.demo_countdown = 799
	title._held["test"] = true
	title._tick()
	check(title.demo_countdown == 0, "held input resets the 800-frame demo countdown")
	title._held.clear()
	title.demo_countdown = 799
	title._tick()
	check(title._loading, "idle timeout begins the empty-table fallback")
	for tick in 20:
		CustomGlobals.transition.step()
	await get_tree().scene_changed
	var logo := get_tree().current_scene
	check(logo.scene_file_path == title.LOGO if is_instance_valid(title) else logo.scene_file_path.ends_with("/intro_logo.tscn"), "exhausted demo table returns to the splash logo")
	check(logo.playing and CustomGlobals.pending_reveal.is_empty() and CustomGlobals.transition.opening, "splash consumes the fade reveal and starts its animation")
	logo.frame = 91
	logo.advance_frame()
	await get_tree().scene_changed
	title = get_tree().current_scene
	check(title.scene_file_path == CustomGlobals.TITLE_SCENE and not title.game_over, "splash finishes at the regular Mario head")
	print("GAME OVER/DEMO: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
