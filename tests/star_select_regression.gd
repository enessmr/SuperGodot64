extends Node
const SELECT = preload("res://assets/star_select.tscn")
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
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Use XDG_DATA_HOME under /tmp to protect player saves")
		get_tree().quit(1)
		return
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "local ROM loads")
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	CustomGlobals.course_number = 1
	CustomGlobals.course_name = "BOB-OMB BATTLEFIELD"
	CustomGlobals.star_amount = 6
	CustomGlobals.star_ids = [1,2,3,4,5,6]
	CustomGlobals.star_names = null
	var screen = SELECT.instantiate()
	add_child(screen)
	screen.set_process(false)
	check(screen._libsm64_was_init, "actual menu initializes native sound")
	check(screen._visible_count == 1 and screen._selected_index == 0 and screen._selectable == [0], "new course shows and selects only its first blue star")
	check(screen.get_node("%CourseLabel").text == "BOB-OMB BATTLEFIELD" and screen.get_node("%StarLabel").text == "BIG BOB-OMB ON THE SUMMIT", "native course and mission strings")
	check(screen.find_children("*", "SubViewport", true, false).is_empty(), "star select has no offscreen menu viewport")
	check(screen.get_node("Camera3D").get_viewport() == get_viewport() and screen.get_node("%Stars").get_viewport() == get_viewport(), "camera and star meshes render directly in the main viewport")
	check(screen.get_node("%Fade").get_parent() is CanvasLayer and screen.get_node("%Fade").anchor_right == 1.0, "white transition covers the full window")
	check(screen.get_node("Camera3D").projection == Camera3D.PROJECTION_PERSPECTIVE, "main viewport camera uses perspective projection")
	for window_size in [Vector2i(960,720), Vector2i(1148,650), Vector2i(1920,1080), Vector2i(720,1280)]:
		var visible := Vector2(window_size)
		screen._update_layout(visible)
		var transform: Transform2D = screen.get_node("%Presentation").transform
		var bounds := Rect2(transform.origin, Vector2(320,240) * transform.get_scale())
		check(bounds.get_center().is_equal_approx(visible * 0.5), "direct UI stays centered when the window resizes")
		check(Rect2(Vector2.ZERO,visible).encloses(bounds), "menu layout fits widescreen, 4:3, and portrait windows")
		var star_viewport: Viewport = screen.get_node("%Stars").get_viewport()
		check(star_viewport == get_viewport(), "3D stars keep rendering in the full main viewport")
		var projection_height := 2.0 * 13.0 * tan(deg_to_rad(screen.get_node("Camera3D").fov) * 0.5)
		var reference_height := 2.0 * 13.0 * tan(deg_to_rad(45.0) * 0.5)
		check(is_equal_approx(visible.y / projection_height, 240.0 * transform.get_scale().y / reference_height), "3D camera and 2D UI maintain matching proportions")
	screen._update_layout()
	check(get_viewport().size_changed.is_connected(screen._update_layout), "window resize signal updates menu layout")
	# Exhaustive original visibility and selectable-star rules, including holes.
	for flags in 64:
		screen._collected.clear()
		var last := -1
		var first_missing := -1
		var count := 0
		for index in 6:
			var owned := (flags & (1 << index)) != 0
			screen._collected.append(owned)
			if owned:
				last = index
				count += 1
			elif first_missing < 0:
				first_missing = index
		var visible := last + 1
		if visible == count and count != 6:
			visible += 1
		var initial := first_missing if first_missing >= 0 else 5
		screen._compute_progress()
		check(screen._visible_count == visible and screen._selected_index == initial, "native reveal/default selection for flags %d" % flags)
		for index in visible:
			check(screen._selectable.has(index) == (((flags & (1 << index)) != 0) or index == initial), "only completed missions and the first missing mission are selectable")
	SaveManager.set_star_collected("d", 1, 1)
	SaveManager.set_star_collected("d", 1, 4)
	SaveManager.set_star_collected("d", 1, 7)
	SaveManager.record_course_coin_score("d", 1, 123)
	SaveManager.record_course_coin_score("d", 1, 45)
	screen._configure_course()
	check(screen._visible_count == 4 and screen._selectable == [0,1,3] and screen._selected_index == 1, "out-of-order save reveals blue gaps without unlocking them")
	check(screen._stars[0].collected and not screen._stars[1].collected and screen._stars[3].collected, "native gold and blue models match saved flags")
	check(screen._coin_star != null and screen._coin_star.selector_size == 0.8 and screen._coin_star.position.is_equal_approx(Vector3(3.7,0.24,-3)), "100-coin star uses its native size and location")
	check(screen.get_node("%CoinScore").text == "123" and screen.get_node("%MyScore").visible, "highest saved coin record rendered")
	check(SaveManager.get_course_coin_score("d", 1) == 123 and SaveManager.is_star_collected("d",1,4), "lower record preserves both high score and star progress")
	for index in 4:
		check(screen._stars[index].position.is_equal_approx(Vector3((-225+index*152)*0.01,2.48,-3)), "native star row spacing")
	screen._move_selection(1)
	check(screen._selected_index == 3, "selection skips an uncollected gap")
	screen._move_selection(1)
	check(screen._selected_index == 3, "selection stops at boundary without wrapping")
	screen._move_selection(-1)
	check(screen._selected_index == 1, "left skips unselectable gap")
	for frame in 15:
		screen._tick_menu()
	check(not screen.get_node("%Stars").visible and not screen._ready_for_input, "white entrance lasts original 16 frames")
	screen._tick_menu()
	check(screen.get_node("%Stars").visible and not screen._ready_for_input, "stars and music begin after entrance")
	for frame in 11:
		screen._tick_menu()
	check(screen._ready_for_input, "confirm unlocks after original greater-than-ten-frame delay")
	check(is_equal_approx(screen._stars[1].selector_size,1.3) and is_equal_approx(screen._stars[0].yaw,0), "selected star grows to 1.3 and only selected mission spins")
	var angle: float = screen._stars[1].yaw
	screen._tick_menu()
	check(is_equal_approx(screen._stars[1].yaw-angle,TAU/32), "native 0x800 yaw step per 30Hz frame")
	screen._move_selection(-1)
	screen._hold_index = 0
	screen._hold_timer = 0
	screen._tick_scroll(2)
	check(screen._selected_index == 1, "held direction moves immediately")
	for frame in 10:
		screen._tick_scroll(2)
	check(screen._selected_index == 1, "native initial hold delay")
	screen._tick_scroll(2)
	check(screen._selected_index == 3, "native hold repeats on frame twelve")
	var custom := &"test_menu_confirm"
	InputMap.add_action(custom)
	screen.menu_actions_confirm.assign([custom])
	var event := InputEventAction.new()
	event.action = custom
	event.pressed = true
	screen._input(event)
	check(screen._confirm_queued, "confirm uses configurable Input Map action")
	screen._confirm_queued = false
	Input.action_press(custom)
	screen._process(0.0)
	check(screen._confirm_queued, "virtual confirm reaches the selector without an input event")
	Input.action_release(custom)
	screen._process(0.0)
	InputMap.erase_action(custom)
	screen._confirm_queued = false
	# Existing courses use arbitrary IDs, including 7 as an ordinary mission.
	CustomGlobals.star_amount = 2
	CustomGlobals.star_ids = [4,7]
	CustomGlobals.star_names = ["Custom mission one", "Custom mission two"]
	screen._configure_course()
	check(screen._star_ids == [4,7] and screen._selected_index == 1, "custom mission IDs and order survive native progress rules")
	check(screen.get_node("%StarLabel").text == "CUSTOM MISSION TWO" and not is_instance_valid(screen._coin_star), "authored mission seven is not duplicated as a 100-coin badge")
	CustomGlobals.course_number = 10
	CustomGlobals.course_name = "SNOWMAN'S LAND"
	screen._configure_course()
	check(screen.get_node("%CourseNumber").text == "10" and screen.get_node("%CourseNumber").position == Vector2(143,158), "two-digit course number uses native placement")
	check(screen.get_node("%CourseLabel").get_theme_font("font").has_char(39), "native dialog punctuation renders without fallback boxes")
	CustomGlobals.course_number = 1
	CustomGlobals.course_name = "BOB-OMB BATTLEFIELD"
	CustomGlobals.star_amount = 6
	CustomGlobals.star_ids = [1,2,3,4,5,6]
	CustomGlobals.star_names = null
	screen._configure_course()
	# The visual runner can capture the same actual scene with a rendered driver.
	if "--capture" in OS.get_cmdline_user_args():
		screen._selected_index = 1
		screen._update_hover()
		screen.get_node("%Fade").color.a = 0.0
		await get_tree().create_timer(0.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sm64-star-select.png")
	# Verify confirmation and the full white exit transition into a real PackedScene.
	var fixture := Node.new()
	get_tree().root.add_child(fixture)
	get_tree().current_scene = fixture
	screen.level_path = "res://tests/star_select_target.tscn"
	screen._selected_index = 3
	screen._update_hover()
	screen._enter_level()
	check(screen._loading and CustomGlobals.selected_star_id == 2, "native loaded act clamps later collected missions to first missing act")
	screen._enter_level()
	for attempt in 120:
		if ResourceLoader.load_threaded_get_status(screen._load_path) == ResourceLoader.THREAD_LOAD_LOADED:
			break
		await get_tree().process_frame
	check(ResourceLoader.load_threaded_get_status(screen._load_path) == ResourceLoader.THREAD_LOAD_LOADED, "course loads on a background thread")
	for frame in 15:
		screen._tick_menu()
	check(get_tree().current_scene == fixture and screen._exit_frame == 15, "course is held until exit fade completes")
	screen._tick_menu()
	await get_tree().scene_changed
	check(get_tree().current_scene.scene_file_path == screen.level_path, "confirmation enters requested course after exactly 16 fade frames")
	screen.free()
	LibSM64Global.terminate()
	print("Star select: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
