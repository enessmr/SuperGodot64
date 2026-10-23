extends Node
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()
func _run() -> void:
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("d")
	var castle := preload("res://assets/castle_interior.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	await get_tree().process_frame
	var mario := castle.get_node("LibSM64Mario") as LibSM64Mario
	var menu := castle.get_node("Interface/CanvasLayer") as CanvasLayer
	var audio := castle.get_node("LibSM64AudioStreamPlayer") as AudioStreamPlayer
	check(mario.id >= 0 and menu._mario == mario, "pause controller resolves the level's Mario through its Interface parent")
	mario.action = LibSM64.ACT_IDLE
	var sounds: Array[int] = []
	LibSM64.play_sound_function = func(bits: int, _position: Vector3): sounds.append(bits)
	mario.interact_cap(LibSM64.MARIO_WING_CAP,10,false)
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	check(sounds.has(int(LibSM64.SOUND_MARIO_HERE_WE_GO)), "ordinary cap pickups keep Here we go")
	check(sounds.has(int(LibSM64.SOUND_MENU_STAR_SOUND)), "cap pickup retains its native pickup sound")
	check(mario.action == LibSM64.ACT_PUTTING_ON_CAP and (int(mario.flags) & LibSM64.MARIO_WING_CAP) != 0, "cap animation and power remain intact")
	for cap in [LibSM64.MARIO_NORMAL_CAP, LibSM64.MARIO_WING_CAP, LibSM64.MARIO_METAL_CAP, LibSM64.MARIO_VANISH_CAP]:
		mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
		mario.action = LibSM64.ACT_IDLE
		sounds.clear()
		mario.set_starting_cap(cap,7,false)
		check(sounds.is_empty(), "starting cap queues neither voice nor pickup swoosh")
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		check(mario.action == LibSM64.ACT_IDLE, "starting cap preserves idle without a putting-on animation")
		check((int(mario.flags) & int(cap)) != 0 and (int(mario.flags) & LibSM64.MARIO_CAP_ON_HEAD) != 0 and (int(mario.flags) & LibSM64.MARIO_CAP_IN_HAND) == 0, "starting cap equips directly on Mario's head")
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_WING_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.action = LibSM64.ACT_FLYING
	sounds.clear()
	mario.set_starting_cap(LibSM64.MARIO_WING_CAP,40,false)
	check(mario.action == LibSM64.ACT_FLYING and sounds.is_empty(), "flying entrance keeps its action without pickup sounds")
	check(mario._cap_timer_ticks == 1200, "starting Wing Cap retains the forty-second timer")
	check(LibSM64.has_method("mario_set_starting_cap"), "silent starting cap is exposed through the native Godot API")
	LibSM64.play_sound_function = Callable()
	mario.action = LibSM64.ACT_IDLE
	mario.pause_game()
	await get_tree().process_frame
	check(not menu.pause_menu_open and not menu.pause_menu_panel.visible, "external freezes do not show the pause menu")
	check(not menu.open_menu(), "pause cannot steal an existing dialog freeze")
	mario.resume_game()
	menu.menu_context = 1
	CustomGlobals.course_number = 1
	CustomGlobals.course_name = "BOB-OMB BATTLEFIELD"
	SaveManager.set_star_collected("d",1,1)
	SaveManager.record_course_coin_score("d",1,88)
	check(menu.open_menu(), "course pause opens")
	check(get_tree().paused and mario.play_mode == LibSM64Mario.PlayMode.PAUSED and menu.pause_menu_open, "pause freezes the whole gameplay tree and Mario")
	check(audio.process_mode == Node.PROCESS_MODE_ALWAYS and audio.playing, "native audio continues producing samples during pause")
	check(menu._can_exit() and menu._star_count(1) == 1, "grounded course options and saved star counts are available")
	await get_tree().create_timer(0.1).timeout
	var playback := audio.get_stream_playback() as AudioStreamGeneratorPlayback
	var skips := playback.get_skips()
	await get_tree().create_timer(0.2).timeout
	check(playback.get_skips() == skips, "paused native audio does not underrun while gameplay is stopped")
	menu._move(1)
	check(menu.selected == 1, "down selects exit course")
	menu._move(1)
	check(menu.selected == 2, "down opens the R-camera option row")
	Input.action_press(mario.mario_inputs_stick_right)
	menu._tick()
	Input.action_release(mario.mario_inputs_stick_right)
	check(menu.camera_selection == 2 and mario.camera.get_r_mode() == 2 and LibSM64.has_method("camera_set_r_mode"), "right selects native Lakitu + Stop R behavior")
	Input.action_press(mario.mario_inputs_stick_left)
	menu._tick()
	Input.action_release(mario.mario_inputs_stick_left)
	check(menu.camera_selection == 1 and mario.camera.get_r_mode() == 1, "left restores native Lakitu + Mario R behavior")
	menu.close_menu()
	check(not get_tree().paused and mario.play_mode == LibSM64Mario.PlayMode.NORMAL and audio.process_mode == Node.PROCESS_MODE_INHERIT, "resume restores gameplay and audio processing modes")
	mario.action = LibSM64.ACT_FREEFALL
	check(menu.open_menu() and not menu._can_exit(), "airborne pause omits course exit options")
	menu._move(1)
	check(menu.selected == 0, "airborne menu cannot select hidden exit options")
	menu.close_menu()
	mario.action = LibSM64.ACT_IDLE
	menu.menu_context = 2
	check(menu.open_menu() and menu.castle_mode, "castle pause opens its score browser")
	check(menu.browser_courses == [1,0], "castle browser includes earned courses and secret stars")
	menu._move(-1)
	check(menu.browser_courses[menu.browser_index] == 0, "castle browser wraps to secret stars")
	if "--capture" in OS.get_cmdline_user_args():
		menu.ticks = 12
		menu._view.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sm64-pause-castle.png")
		menu.close_menu()
		menu.menu_context = 1
		menu.open_menu()
		menu.ticks = 12
		menu._view.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sm64-pause-course.png")
	menu.close_menu()
	var original_actions: Array[StringName] = menu.pause_actions.duplicate()
	InputMap.add_action(&"test_pause_start")
	menu.pause_actions.assign([&"test_pause_start"])
	var event := InputEventAction.new()
	event.action = &"test_pause_start"
	event.pressed = true
	menu._input(event)
	check(menu.pause_menu_open, "remapped pause action opens menu")
	menu._input(event)
	check(not menu.pause_menu_open and not get_tree().paused, "remapped pause action resumes")
	menu.pause_actions = original_actions
	InputMap.erase_action(&"test_pause_start")
	menu.menu_context = 1
	mario.lives = 7
	CustomGlobals.remember_course_return("res://assets/castle_interior.tscn", mario.global_transform)
	check(menu.open_menu(), "course can pause again before exiting")
	menu.selected = 1
	menu.ticks = 2
	event.action = mario.mario_inputs_button_a
	menu._input(event)
	check(not menu.is_inside_tree(), "confirming Exit Course detaches the old menu after consuming input")
	menu._input(event)
	check(not get_tree().paused, "detached menu ignores further input safely")
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	var returned := get_tree().current_scene.get_node("LibSM64Mario") as LibSM64Mario
	check(not get_tree().paused and returned.lives == 7 and returned.action != LibSM64.ACT_DEATH_EXIT, "pause exit loads the return scene without death or life loss")
	check(get_tree().current_scene.scene_file_path == "res://assets/castle_interior.tscn" and not CustomGlobals.pending_course_star_landing, "pause exit stays in the castle without queuing any post-star transition")
	print("SM64 pause menu: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
