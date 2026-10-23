extends SceneTree

var checks := 0
var failures := 0
var menu
var menus
var saves

func check(value: bool, message: String) -> void:
	checks += 1
	if value: print("PASS: " + message)
	else:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func tick(count: int = 31) -> void:
	for i in count: menus._tick()

func complete_flip() -> void:
	for i in 64:
		if not menu._loading: break
		menu._tick_selection()

func navigate(action: String) -> void:
	menus.navigate(action)
	check(menu._loading, action + " begins a tile flip")
	complete_flip()
	tick()

func click_slot(slot: String) -> void:
	var area: Area3D = menu.get_node("ButtonFile" + slot.to_upper() + "/FileInteraction")
	menu._pointed_area = area
	menu._file_click_consumed = false
	menu.mouse_shape.disabled = false
	menu._on_mouse_area_entered(area)

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Use an isolated /tmp XDG_DATA_HOME")
		quit(1)
		return
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	saves = root.get_node("SaveManager")
	for slot in ["a", "b", "c", "d"]: saves.delete_file(slot)
	saves._coin_score_ages.clear()
	saves._ages_loaded = true
	var original := {"empty": false, "stars": 4, "course_stars": {1: [1, 7], 2: [2], 16: [1]}, "course_coin_scores": {1: 100, 2: 5}, "cap_switches": 5, "cannons": [1, 2], "key_1": true}
	saves.save_file("a", original)
	saves.save_file("b", {"empty": false, "stars": 1, "course_stars": {1: [1]}, "course_coin_scores": {1: 100, 3: 255}})
	check(saves.select_file("a"), "source selected for cache tests")
	menu = load("res://assets/file_select/file_select.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu.set_physics_process(false)
	menus = menu.menus
	menus.set_physics_process(false)
	check(menus._actions == ["score", "copy", "erase", "sound"], "main menu exposes all four native actions")
	var camera: Camera3D = menu.get_node("Camera3D")
	var a_area: Area3D = menu.get_node("ButtonFileA/FileInteraction")
	check(menus._screen(a_area.global_position).distance_to(Vector2(62.33, 77.27)) < 0.1, "portrait position follows native projection")
	check(menus._screen(menus._navigation[3].get_node("FileInteraction").global_position).distance_to(Vector2(257.67, 173.41)) < 0.1, "fourth sound tile uses native row spacing")
	check(menus._font.glyphs.hud.S.rect[3] == 16 and menus._font.glyphs.dialog.S.rect[3] == 16 and menus._font.glyphs.menu.S.rect[3] == 8, "headings, dialog labels and small text retain their distinct native glyph sizes")
	check(menus._idle_hand.get_size() == Vector2(32, 32) and menus._grab_hand.get_size() == Vector2(32, 32), "file-select uses both original 32-pixel hand states")
	check(not saves.has_save_data("c"), "physical empty file is an empty destination")
	check(not saves.copy_file("c", "d") and not saves.copy_file("a", "a") and not saves.copy_file("a", "b"), "copy rejects empty source, same slot and occupied destination")
	check(saves.get_max_coin_score(1).slot == "a", "oldest equal coin record wins")
	check(saves.get_max_coin_score(3) == {"score": 0, "slot": ""}, "coin records without course stars are ignored")
	var copy_area: Area3D = menus._navigation[1].get_node("FileInteraction")
	menu._pointed_area = copy_area
	menu.mouse_shape.disabled = false
	menu._file_click_consumed = false
	menu._on_mouse_area_entered(copy_area)
	check(menu._loading, "main Copy collider starts menu navigation")
	complete_flip()
	tick()
	check(menus.mode == menus.Mode.COPY and saves.active_slot == "a", "Copy navigation does not start a game or select another save")
	click_slot("d")
	check(menus.phase == menus.Phase.SELECT and menus._next_message == "NO SAVED DATA EXISTS", "empty source buzzes")
	tick()
	click_slot("a")
	check(menus.phase == menus.Phase.DESTINATION, "existing source asks for a destination")
	tick()
	menus.navigate("return")
	check(not menu._loading and menus.mode == menus.Mode.COPY, "navigation blocked while choosing destination")
	click_slot("b")
	check(menus.phase == menus.Phase.DESTINATION and saves.load_file("b").stars == 1, "occupied destination cannot be overwritten")
	tick()
	click_slot("a")
	check(menus.phase == menus.Phase.SELECT, "clicking source again cancels copy")
	tick()
	click_slot("a")
	tick()
	click_slot("c")
	check(menus.phase == menus.Phase.COMPLETE and saves.load_file("c") == original, "copy preserves stars, coins, switches, cannons and keys")
	check(saves.get_max_coin_score(1).slot == "a", "copy does not steal an older equal high score")
	check(menu.get_node("ButtonFileC").get_node("%Mesh1").visible, "copied tile changes from NEW to saved")
	tick()
	check(menus.phase == menus.Phase.SELECT, "copy completion returns to source selection")
	saves.save_file("d", original)
	check(menus._base_message() == "NO EMPTY FILE", "all four occupied slots report no empty file")
	click_slot("a")
	check(menus.phase == menus.Phase.SELECT, "copy cannot begin when all slots occupied")
	navigate("erase")
	click_slot("c")
	check(menus.phase == menus.Phase.PROMPT and saves.has_save_data("c"), "erase prompts before modifying a save")
	menus.confirm_erase(true)
	check(saves.has_save_data("c"), "confirmation is gated until prompt appears")
	tick(5)
	if "--capture-menus" in OS.get_cmdline_user_args():
		tick(5)
		root.get_node("CustomGlobals").transition.active = false
		root.get_node("CustomGlobals").transition.rect.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/file-menu-erase.png")
	var no_click := InputEventMouseButton.new()
	no_click.button_index = MOUSE_BUTTON_LEFT
	no_click.pressed = true
	no_click.position = menus._canvas() * Vector2(199, 43)
	menu._input(no_click)
	check(menus.phase == menus.Phase.SELECT and saves.load_file("c") == original, "No keeps the complete save")
	tick()
	click_slot("a")
	tick()
	click_slot("b")
	check(menus.selected_slot == "a" and saves.has_save_data("b"), "other slots ignored during erase prompt")
	menu._pointer_position = menus._canvas() * Vector2(148, 43)
	var confirm := InputEventAction.new()
	confirm.action = &"libsm64_mario_inputs_button_a"
	confirm.pressed = true
	check(menus.handle_input(confirm), "A over YES consumes confirmation")
	check(not saves.has_save_data("a") and menus.phase == menus.Phase.ERASED, "Yes erases selected file")
	check(saves.active_save.empty and not saves._pending_save, "erase clears active cache and pending progress")
	check(not menu.get_node("ButtonFileA").get_node("%Mesh1").visible, "erased tile displays NEW immediately")
	tick()
	navigate("score")
	click_slot("a")
	check(not menu._loading and menus._next_message == "NO SAVED DATA EXISTS", "Score rejects an empty file")
	tick()
	click_slot("c")
	check(menu._loading, "Score file begins the selected tile animation")
	complete_flip()
	check(menus.score_slot == "c" and not menu.get_node("ButtonFileC").visible, "completed flip opens score detail")
	var rows: Array = menus.score_rows("c")
	check(rows.size() == 15 and rows[0].stars == 1 and rows[0].coin_star and rows[0].coins == 100, "score rows separate six act stars from 100-coin stars")
	check(menus.handle_input(confirm) and menus.high_scores, "A toggles HI SCORE")
	check(menus.score_rows("c")[0].owner == "b", "high scores display remaining oldest record owner")
	if "--capture-menus" in OS.get_cmdline_user_args():
		tick()
		root.get_node("CustomGlobals").transition.active = false
		root.get_node("CustomGlobals").transition.rect.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/file-menu-score.png")
	var back := InputEventAction.new()
	back.action = &"libsm64_mario_inputs_button_b"
	back.pressed = true
	check(menus.handle_input(back) and menu._selection_reverse, "B closes detail with reverse tile animation")
	complete_flip()
	check(menus.score_slot.is_empty() and menu.get_node("ButtonFileC").transform.is_equal_approx(menus._homes.c), "reverse animation restores tile exactly")
	tick()
	navigate("return")
	check(menus.mode == menus.Mode.MAIN and menus._actions == ["score", "copy", "erase", "sound"], "Return restores the main menu")
	navigate("sound")
	check(menus.mode == menus.Mode.SOUND and not menu.get_node("ButtonFileA").visible, "sound screen hides save files and offers three choices")
	menus.navigate("mono")
	check(menu._selection_reverse and menus._sound_mode == 1, "sound choice applies mono and shrinks back to main")
	complete_flip()
	tick()
	check(menus.mode == menus.Mode.MAIN and menus._sound_effect.pan_pullout == 0, "mono output and main menu are restored")
	navigate("sound")
	menus.navigate("stereo")
	complete_flip()
	tick()
	check(menus._sound_mode == 0 and menus._sound_effect.pan_pullout == 1, "stereo selection restores channel separation")
	# Confirm age metadata survives an application reload.
	var ages: Dictionary = saves._coin_score_ages.duplicate(true)
	saves._coin_score_ages.clear()
	saves._ages_loaded = false
	check(saves.get_max_coin_score(1).slot == "b" and saves._coin_score_ages == ages, "coin-score tie order persists on disk")
	check(saves.copy_file("c", "a") and saves.active_save == original and not saves._pending_save, "copy into active empty slot refreshes its cache")
	check(saves.select_file("c") and saves.stage_star_collected("c", 1, 1, 120) and saves.commit_pending_save(), "improved coin score commits through normal star save")
	check(saves.get_max_coin_score(1) == {"score": 120, "slot": "c"} and saves._score_ages(1)[2] == 0, "improved record becomes the newest high score")
	if "--capture-menus" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/file-menu-main.png")
	root.size = Vector2i(960, 720)
	await process_frame
	menus._layout_tiles()
	check(menus._screen(a_area.global_position).distance_to(Vector2(62.33, 77.27)) < 0.1, "4:3 window keeps original portrait position")
	var bounds: BoxShape3D = a_area.get_child(0).shape
	check(absf(absf((menus._screen(a_area.global_position + Vector3(bounds.size.x, 0, 0)) - menus._screen(a_area.global_position)).x) - 39.8) < 0.1, "portrait retains native size after leaving sound and resizing")
	if "--capture-menus" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/file-menu-4-3.png")
	root.size = Vector2i(1600, 720)
	await process_frame
	menus._layout_tiles()
	check(menus._screen(a_area.global_position).distance_to(Vector2(62.33, 77.27)) < 0.1, "wide window preserves centered native layout")
	for dimensions in [Vector2i(960, 720), Vector2i(1280, 720), Vector2i(1680, 720)]:
		root.size = dimensions
		await process_frame
		menus._layout_tiles()
		var probe: Node3D = menus._navigation[0]
		var closed := probe.transform
		menu.begin_selection(probe, func(): menu.finish_menu_selection(false))
		complete_flip()
		var opened: AABB = menus._mesh_bounds(probe)
		var start := camera.unproject_position(opened.position)
		var end := camera.unproject_position(opened.end)
		var extent := (end - start).abs()
		var view := root.get_visible_rect().size
		check(extent.distance_to(view) < 0.2, "opened box fits both window axes at " + str(dimensions))
		check(is_equal_approx(extent.x / extent.y, view.x / view.y), "opened box matches window aspect at " + str(dimensions))
		menu.reverse_selection(func(): menu.finish_menu_selection())
		complete_flip()
		check(probe.transform.is_equal_approx(closed), "closing restores tile dimensions at " + str(dimensions))
		var background: AABB = menus._mesh_bounds(menu.get_node("ButtonWood"))
		var background_extent := (camera.unproject_position(background.end) - camera.unproject_position(background.position)).abs()
		check(background_extent.distance_to(view) < 0.2, "menu background fits window at " + str(dimensions))
	print("File select menus: %d checks, %d failures" % [checks, failures])
	root.remove_child(menu)
	menu.queue_free()
	await process_frame
	quit(1 if failures else 0)
