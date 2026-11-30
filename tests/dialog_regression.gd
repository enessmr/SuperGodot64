extends Node3D
const DIALOG = preload("res://assets/sm64_dialog.gd")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func press(dialog: CanvasLayer, action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	dialog._input(event)
	dialog._tick()
func finish(dialog: CanvasLayer, action: StringName) -> void:
	for frame in 1200:
		if dialog.state == dialog.State.CLOSED:
			return
		if dialog.state == dialog.State.OPEN:
			press(dialog, action)
		else:
			dialog._tick()
	check(false, "dialog must close in bounded time")
func _run() -> void:
	check(DIALOG.DATA.data.dialogs.size() == 170, "all original US dialogs are available")
	check(DIALOG.DATA.data.glyphs.has("a") and DIALOG.DATA.data.glyphs.has(String.chr(0xe000)), "font contains lowercase and native button icons")
	for line in DIALOG.wrap_message("Hello [A]!\n\n" + "A".repeat(100)):
		var width := 0.0
		for character in line:
			width += DIALOG.glyph_width(character)
		check(width <= 128, "custom text including long words fits native box width")
	check(DIALOG.wrap_message("one\n\ntwo") == ["one", "", "two"], "explicit blank lines survive pagination")
	LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64")
	check(LibSM64Global.init(), "native Mario initialized")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera_rig := Node3D.new()
	mario.add_child(camera_rig)
	mario.camera = camera_rig
	mario.create()
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	mario.action = LibSM64.ACT_IDLE
	mario.grounded_frames = 1
	check(not DIALOG.mario_ready_to_speak(mario), "one grounded frame still allows a jump before dialog")
	mario.grounded_frames = 2
	check(DIALOG.mario_ready_to_speak(mario), "dialog becomes available after two grounded frames")
	var dialog := DIALOG.new()
	add_child(dialog)
	check(dialog.show_dialog(mario, 133), "original castle welcome dialog opens")
	dialog.set_process(false)
	check(mario.play_mode == LibSM64Mario.PlayMode.DIALOG and mario.action == LibSM64.ACT_READING_NPC_DIALOG, "conversation locks Mario in NPC reading pose without pausing the world")
	var duplicate := DIALOG.new()
	add_child(duplicate)
	check(not duplicate.show_message(mario, "Overlap"), "only one conversation can own Mario")
	press(dialog, mario.mario_inputs_button_b)
	check(dialog.state == dialog.State.OPENING, "opening input cannot skip a page")
	for frame in 11:
		dialog._tick()
	check(dialog.state == dialog.State.OPEN and dialog.box_scale == 1, "native rotating opening takes twelve 30 Hz ticks")
	if OS.get_environment("SM64_DIALOG_PREVIEW") == "1":
		if OS.get_environment("SM64_DIALOG_PREVIEW_LAST") == "1":
			dialog.page = (dialog.lines.size() - 1) / dialog.lines_per_page
			dialog.ticks = 16
		RenderingServer.set_default_clear_color(Color(0.3, 0.4, 0.55))
		dialog._view.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sm64-dialog-preview.png")
	# Every original page must share bounds for background, glyphs and footer,
	# across the window shapes used by the game.
	var saved_lines: Array[String] = dialog.lines.duplicate()
	var saved_count: int = dialog.lines_per_page
	for id in [133, 134, 135]:
		var entry: Dictionary = DIALOG.DATA.data.dialogs[str(id)]
		dialog.lines.assign(dialog.encode_buttons(entry.text).split("\n"))
		dialog.lines_per_page = int(entry.lines)
		for page_index in ceili(float(dialog.lines.size()) / dialog.lines_per_page):
			dialog.page = page_index
			for screen in [Vector2(960,720), Vector2(1148,650), Vector2(1920,1080), Vector2(720,1280)]:
				var layout: Dictionary = dialog.dialog_layout(screen)
				var box_bounds := Rect2(layout.origin, layout.size * layout.factor)
				check(Rect2(Vector2.ZERO, screen).encloses(box_bounds), "dialog remains in screen bounds")
				check(layout.arrow.y >= layout.padding.y + layout.text_height and layout.arrow.y + 8 <= layout.size.y - 2, "arrow has its own padded footer inside the box")
				check(layout.padding.x >= 6 and layout.padding.y >= 6, "text shares consistent box insets")
				var fits := true
				var start: int = page_index * dialog.lines_per_page
				for line_index in mini(dialog.lines_per_page, dialog.lines.size() - start):
					var cursor := 0.0
					for character in dialog.lines[start + line_index]:
						var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
						if glyph.has("rect"):
							fits = fits and cursor + float(glyph.rect[2]) + layout.padding.x * 2 <= layout.size.x + 0.01
						cursor += float(glyph.advance)
				check(fits, "all page glyphs fit padded box width")
	dialog.lines = saved_lines
	dialog.lines_per_page = saved_count
	dialog.page = 0
	press(dialog, mario.mario_inputs_button_a)
	check(dialog.state == dialog.State.SCROLLING, "A advances to scrolling")
	for frame in 8:
		dialog._tick()
	check(dialog.page == 1 and dialog.state == dialog.State.OPEN, "page scroll takes eight native ticks")
	finish(dialog, mario.mario_inputs_button_b)
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL and mario.action == LibSM64.ACT_IDLE, "closing restores gameplay and prior action")
	await get_tree().process_frame
	var white_dialog := DIALOG.new()
	add_child(white_dialog)
	check(white_dialog.show_message(mario, "White dialog", {"white": true}), "white dialog opens through the shared dialog flow")
	check(white_dialog._white_dialog and white_dialog.lines == ["White dialog"], "white dialog keeps standard text and layout behavior")
	var white_colors := white_dialog.dialog_colors()
	check(white_colors.background == Color(1, 1, 1, 150.0 / 255.0) and white_colors.foreground == Color.BLACK, "white dialog uses a white panel and black text")
	white_dialog.set_process(false)
	finish(white_dialog, mario.mario_inputs_button_a)
	await get_tree().process_frame
	var aborted := DIALOG.new()
	add_child(aborted)
	mario.pause_game()
	check(aborted.show_message(mario, "Interrupted"), "dialog can retain an existing pause")
	aborted.free()
	check(mario.play_mode == LibSM64Mario.PlayMode.PAUSED, "interrupted dialog preserves previous pause")
	mario.resume_game()
	var response_dialog := DIALOG.new()
	add_child(response_dialog)
	check(response_dialog.show_dialog(mario, 10, {"response": true}), "cap switch uses original response dialog")
	response_dialog.set_process(false)
	var responses: Array[int] = []
	response_dialog.response_chosen.connect(func(response: int): responses.append(response))
	response_dialog.page = (response_dialog.lines.size() - 1) / response_dialog.lines_per_page
	response_dialog.state = response_dialog.State.OPEN
	press(response_dialog, &"ui_right")
	check(response_dialog._response == 2, "right selects No on cap save question")
	finish(response_dialog, mario.mario_inputs_button_a)
	check(responses == [2], "No response is emitted exactly once")
	await get_tree().process_frame
	var toad := preload("res://models/toad.tscn").instantiate() as Toad
	toad.player = mario
	toad.can_patrol = false
	toad.can_run_away = false
	add_child(toad)
	toad.set_physics_process(false)
	toad.position = mario.position + Vector3(0, 0, 2)
	mario.face_angle = PI
	check(not toad.can_talk(mario), "Mario must face Toad")
	mario.face_angle = 0
	check(toad.can_talk(mario), "nearby grounded Mario can talk")
	mario.action = LibSM64.ACT_JUMP
	check(not toad.can_talk(mario), "airborne Mario cannot start a conversation")
	mario.action = LibSM64.ACT_IDLE
	toad.talk_action = &"test_toad_talk"
	InputMap.add_action(toad.talk_action)
	var event := InputEventAction.new()
	event.action = mario.mario_inputs_button_b
	event.pressed = true
	toad._unhandled_input(event)
	check(not is_instance_valid(toad._dialog), "Toad respects a remapped talk action")
	event.action = toad.talk_action
	toad._unhandled_input(event)
	check(is_instance_valid(toad._dialog) and toad._action == Toad.ToadAction.TALKING, "mapped interaction opens Toad's actual conversation")
	if is_instance_valid(toad._dialog):
		toad._dialog.set_process(false)
		finish(toad._dialog, mario.mario_inputs_button_b)
	check(not is_instance_valid(toad._dialog) and toad._action == Toad.ToadAction.STANDING and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "Toad returns to idle and releases Mario after talking")
	check(not toad.can_talk(mario), "close input cannot immediately reopen the conversation")
	InputMap.erase_action(toad.talk_action)
	toad.queue_free()
	mario.delete()
	LibSM64Global.terminate()
	print("SM64 dialogs: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
