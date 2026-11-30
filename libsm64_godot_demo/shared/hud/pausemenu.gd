extends CanvasLayer
## SM64 course pause options and castle score browser, drawn at window resolution.
const DIALOG = preload("res://assets/sm64_dialog.gd")
const DATA = preload("res://assets/star_select/native_data.json")
const RENDER96_HUD = preload("res://assets/render96_hud_text.gd")
const STAR_TEXTURE = preload("res://assets/textures/segment2/segment2.05C00.rgba16.png")
const COINS = preload("res://assets/coin_rotation_frames.tres")
const STEP := 1.0 / 30.0
@export var current: CanvasLayer
@export_enum("Automatic", "Course", "Castle") var menu_context := 0
@export var pause_actions: Array[StringName] = [&"libsm64_menu_actions_start", &"ui_cancel"]
var pause_menu_open := false
var _mario: LibSM64Mario
var pause_menu_panel: PanelContainer
var castle_mode := false
var selected := 0
var camera_selection := 1
var browser_courses: Array[int] = []
var browser_index := 0
var ticks := 0
var _accumulator := 0.0
var _hold_direction := 0
var _hold_timer := 0
var _old_mouse_mode := Input.MOUSE_MODE_CAPTURED
var _audio_modes: Dictionary = {}
var _view: Control
var _gameplay_hud: CanvasLayer
var _gameplay_hud_was_visible := false
static var last_browser_course := 1

class PauseView extends Control:
	var menu: CanvasLayer
	func _draw() -> void:
		menu.draw_menu(self)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 60
	pause_menu_panel = get_node_or_null("%PauseMenuPanel") as PanelContainer
	if pause_menu_panel != null:
		pause_menu_panel.hide()
	_resolve_mario()
	_view = PauseView.new()
	_view.menu = self
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.hide()
	TouchControls.set_pause_menu(self)

func _resolve_mario() -> void:
	if is_instance_valid(_mario):
		return
	var scene := get_tree().current_scene
	if owner != null:
		_mario = owner.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if _mario == null and scene != null:
		_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario

func _is_castle() -> bool:
	if menu_context != 0:
		return menu_context == 2
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path.get_file().get_basename() in ["castle_interior", "peach_castle", "peachcastle"]

func can_open() -> bool:
	_resolve_mario()
	return is_instance_valid(_mario) and _mario.id >= 0 and not get_tree().paused and _mario.play_mode == LibSM64Mario.PlayMode.NORMAL and not _mario.is_collecting_star() and get_tree().get_first_node_in_group("sm64_dialog") == null and (_mario.action & LibSM64.ACT_FLAG_INTANGIBLE) == 0

func open_menu() -> bool:
	if pause_menu_open or not can_open():
		return false
	castle_mode = _is_castle()
	selected = 0
	ticks = 0
	_accumulator = 0
	_hold_direction = 0
	_hold_timer = 0
	camera_selection = _mario.camera.get_r_mode() if is_instance_valid(_mario.camera) and _mario.camera.has_method("get_r_mode") else 1
	browser_courses.clear()
	for course in range(1,16):
		if _star_count(course) > 0:
			browser_courses.append(course)
	browser_courses.append(0)
	browser_index = maxi(0, browser_courses.find(last_browser_course))
	_old_mouse_mode = Input.mouse_mode
	_mario.pause_game()
	# Gameplay freezes as a whole; the native mixer keeps its 30 Hz producer.
	for audio in get_tree().root.find_children("*", "LibSM64AudioStreamPlayer", true, false):
		_audio_modes[audio] = audio.process_mode
		audio.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_menu_open = true
	get_tree().paused = true
	_gameplay_hud = get_parent().get_node_or_null("HUD") as CanvasLayer
	if is_instance_valid(_gameplay_hud):
		_gameplay_hud_was_visible = _gameplay_hud.visible
		_gameplay_hud.hide()
	TouchControls.release_inputs()
	_view.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_PAUSE)
	_view.queue_redraw()
	return true

func close_menu() -> void:
	if not pause_menu_open:
		return
	_restore()
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_PAUSE_2)

func _restore() -> void:
	if not pause_menu_open:
		return
	pause_menu_open = false
	if is_instance_valid(_gameplay_hud):
		_gameplay_hud.visible = _gameplay_hud_was_visible
	_gameplay_hud = null
	TouchControls.close_settings()
	get_tree().paused = false
	if is_instance_valid(_mario) and _mario.id >= 0:
		_mario.resume_game()
	for audio in _audio_modes:
		if is_instance_valid(audio):
			audio.process_mode = _audio_modes[audio]
	_audio_modes.clear()
	Input.mouse_mode = _old_mouse_mode
	if is_instance_valid(_view):
		_view.hide()

func _exit_tree() -> void:
	_restore()

func _input(event: InputEvent) -> void:
	var viewport := get_viewport()
	if viewport == null or event.is_echo():
		return
	_resolve_mario()
	if pause_menu_open and TouchControls.is_configuring():
		return
	if pause_menu_open and (event is InputEventKey and event.pressed and event.keycode == KEY_R or event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_SHOULDER or event.is_action_pressed(&"libsm64_camera_actions_r")):
		viewport.set_input_as_handled()
		TouchControls.open_settings(self)
		return
	for action in pause_actions:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			if pause_menu_open:
				viewport.set_input_as_handled()
				close_menu()
			elif can_open():
				viewport.set_input_as_handled()
				open_menu()
			return
	if not pause_menu_open or ticks < 2:
		return
	if InputMap.has_action(&"pause_frame_advance") and event.is_action_pressed(&"pause_frame_advance"):
		viewport.set_input_as_handled()
		_on_frame_advance_button_pressed()
		return
	if event.is_action_pressed(_mario.mario_inputs_button_a) or event.is_action_pressed(&"ui_accept"):
		# A scene change detaches this menu immediately. Consume input first.
		viewport.set_input_as_handled()
		if not castle_mode and selected == 1 and _can_exit():
			_exit_course()
		else:
			close_menu()
	elif event.is_action_pressed(_mario.mario_inputs_button_b):
		viewport.set_input_as_handled()
		close_menu()

func _process(delta: float) -> void:
	if not pause_menu_open or TouchControls.is_configuring():
		return
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		_tick()
	_view.queue_redraw()

func set_controls_open(open: bool) -> void:
	if not pause_menu_open:
		return
	_view.visible = not open
	_hold_direction = 0
	_hold_timer = 0
	_accumulator = 0.0

func _tick() -> void:
	ticks += 1
	var axis := Input.get_action_raw_strength(_mario.mario_inputs_stick_down) - Input.get_action_raw_strength(_mario.mario_inputs_stick_up)
	var direction := 1 if axis > 0.75 else (-1 if axis < -0.75 else 0)
	if direction != _hold_direction:
		_hold_direction = direction
		_hold_timer = 0
		if direction != 0:
			_move(direction)
	elif direction != 0:
		_hold_timer += 1
		if _hold_timer >= 11 and (_hold_timer - 11) % 3 == 0:
			_move(direction)
	if not castle_mode and selected == 2:
		var horizontal := Input.get_action_raw_strength(_mario.mario_inputs_stick_right) - Input.get_action_raw_strength(_mario.mario_inputs_stick_left)
		var choice := 2 if horizontal > 0.75 else (1 if horizontal < -0.75 else camera_selection)
		if choice != camera_selection:
			camera_selection = choice
			if is_instance_valid(_mario.camera) and _mario.camera.has_method("set_r_mode"):
				_mario.camera.set_r_mode(choice)
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)

func _move(direction: int) -> void:
	var old := browser_index if castle_mode else selected
	if castle_mode:
		browser_index = posmod(browser_index + direction, browser_courses.size())
		last_browser_course = browser_courses[browser_index]
	elif _can_exit():
		selected = clampi(selected + direction, 0, 2)
	if old != (browser_index if castle_mode else selected):
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)

func _can_exit() -> bool:
	return is_instance_valid(_mario) and (_mario.action & LibSM64.ACT_FLAG_PAUSE_EXIT) != 0

func _exit_course() -> void:
	var target := CustomGlobals.course_return_scene
	if target.is_empty():
		target = "res://assets/castle_interior.tscn"
	if not ResourceLoader.exists(target):
		return
	var castle_drop := CustomGlobals.canonical_scene_path(target) == "res://assets/castle_interior.tscn"
	CustomGlobals.pending_course_exit = {"scene": target, "pause_exit": true, "secret": true, "lives": _mario.lives, "marker": "TOTWCReturn" if castle_drop else "", "use_entry_pose": not castle_drop and not CustomGlobals.course_return_scene.is_empty(), "pose": CustomGlobals.course_return_pose}
	if castle_drop:
		CustomGlobals.pending_course_exit["native_action"] = LibSM64.ACT_SPAWN_NO_SPIN_AIRBORNE
	_restore()
	CustomGlobals.change_scene_with_transition(target, "star", 16, Color.BLACK)

func _star_count(course: int) -> int:
	var count := 0
	for id in range(1,8):
		count += int(SaveManager.is_star_collected(SaveManager.active_slot, course, id))
	return count

func _secret_count() -> int:
	var count := 0
	for course in SaveManager.active_save.get("course_stars", {}):
		if int(course) > 15 or int(course) == 0:
			count += SaveManager.active_save.course_stars[course].size()
	return count

func _text(view: Control, at: Vector2, message: String, alpha: float) -> void:
	var x := at.x
	for character in DIALOG.encode_buttons(message):
		var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
		if glyph.has("rect"):
			var r: Array = glyph.rect
			view.draw_texture_rect_region(DIALOG.FONT, Rect2(x, at.y, r[2], r[3]),
				DIALOG.font_region(Rect2(r[0], r[1], r[2], r[3])), Color(1, 1, 1, alpha))
		x += float(glyph.advance)

func _triangle(view: Control, at: Vector2, direction := Vector2.RIGHT, alpha := 1.0) -> void:
	var side := Vector2(-direction.y, direction.x) * 4
	view.draw_colored_polygon(PackedVector2Array([at - side, at + side, at + direction * 8]),Color(1,1,1,alpha))

func draw_menu(view: Control) -> void:
	if not pause_menu_open:
		return
	var screen := view.get_viewport_rect().size
	view.draw_rect(Rect2(Vector2.ZERO, screen), Color(0,0,0,110.0/255.0))
	var factor := minf(screen.x/320.0, screen.y/240.0)
	view.draw_set_transform((screen-Vector2(320,240)*factor)*0.5,0,Vector2.ONE*factor)
	var alpha := minf(1, ticks * 25.0 / 255.0)
	_text(view, Vector2(250, 14), "R: CONTROLS", alpha)
	if castle_mode:
		RENDER96_HUD.draw_hud_line(view, Vector2(123, 81), "PAUSE", 16.0, Color(1, 1, 1, alpha), 80.0)
		view.draw_rect(Rect2(82,129,156,64),Color(0,0,0,105.0/255.0))
		_triangle(view,Vector2(160,122),Vector2.UP,alpha)
		_triangle(view,Vector2(160,201),Vector2.DOWN,alpha)
		var course := browser_courses[browser_index]
		if course == 0:
			_text(view,Vector2(95,134),"CASTLE SECRET STARS",alpha)
			_text(view,Vector2(144,151),"★ x " + str(_secret_count()),alpha)
		else:
			_text(view,Vector2(95,134),str(course)+" "+String(DATA.data.courses[course-1].name),alpha)
			var stars := ""
			var last := 0
			var count := 0
			for id in range(1,7):
				if SaveManager.is_star_collected(SaveManager.active_slot,course,id):
					last = id
					count += 1
			for id in range(1,last+1):
				stars += "★ " if SaveManager.is_star_collected(SaveManager.active_slot,course,id) else "☆ "
			if count == last and count < 6:
				stars += "☆"
			_text(view,Vector2(118,151),stars,alpha)
			if SaveManager.is_star_collected(SaveManager.active_slot,course,7):
				_text(view,Vector2(193,169),"★",alpha)
			RENDER96_HUD.draw_hud_line(view, Vector2(138, 171), "$X" + str(SaveManager.get_course_coin_score(SaveManager.active_slot, course)), 16.0, Color(1, 1, 1, alpha))
	else:
		var course := int(CustomGlobals.course_number)
		if course >= 1 and course <= 15:
			_text(view,Vector2(63,67),"COURSE " + str(course),alpha)
			_text(view,Vector2(117,67),String(CustomGlobals.course_name),alpha)
			var index := 0
			if CustomGlobals.star_ids is Array:
				index = maxi(0, CustomGlobals.star_ids.find(CustomGlobals.selected_star_id))
			var title := String(DATA.data.courses[course-1].acts[clampi(index,0,5)])
			if CustomGlobals.star_names is Array and index < CustomGlobals.star_names.size():
				title = String(CustomGlobals.star_names[index])
			var star_id := int(CustomGlobals.selected_star_id) if CustomGlobals.selected_star_id != null else 1
			if course == 1 and star_id == 8:
				title = "PURPLE COINS ON THE BATTLEFIELD"
			_text(view,Vector2(98,84),"★" if SaveManager.is_star_collected(SaveManager.active_slot,course,star_id) else "☆",alpha)
			_text(view,Vector2(116,84),title,alpha)
			if _star_count(course) > 0:
				_text(view,Vector2(62,103),"MY SCORE",alpha)
			view.draw_texture_rect(STAR_TEXTURE,Rect2(118,103,16,16),false,Color(1,1,1,alpha))
			RENDER96_HUD.draw_hud_line(view, Vector2(134, 103), "X" + str(_star_count(course)), 16.0, Color(1, 1, 1, alpha))
			RENDER96_HUD.draw_hud_line(view, Vector2(178, 103), "$X" + str(SaveManager.get_course_coin_score(SaveManager.active_slot,course)), 16.0, Color(1, 1, 1, alpha))
		else:
			_text(view,Vector2(94,67),String(CustomGlobals.course_name),alpha)
		if _can_exit():
			_text(view,Vector2(109,133),"CONTINUE",alpha)
			_text(view,Vector2(109,148),"EXIT COURSE",alpha)
			if selected != 2:
				_text(view,Vector2(109,164),"SET CAMERA ANGLE WITH R",alpha)
				_triangle(view,Vector2(95,138+selected*15),Vector2.RIGHT,alpha)
			else:
				_text(view,Vector2(71,171),"LAKITU + MARIO",alpha)
				_text(view,Vector2(60,186),"(NORMAL)(UP-CLOSE)",alpha)
				_text(view,Vector2(181,171),"LAKITU + STOP",alpha)
				_text(view,Vector2(176,186),"(NORMAL)(FIXED)",alpha)
				_triangle(view,Vector2(57+(camera_selection-1)*110,176),Vector2.RIGHT,alpha)
		for i in clampi(CustomGlobals.red_coin_count,0,8):
			var texture := COINS.get_frame_texture(&"rotation",(ticks/2)%4)
			view.draw_texture_rect(texture,Rect2(278-i*20,208,16,16),false,Color(1,0.15,0.15,alpha))

# Preserve existing scene signal connections and optional debug controls.
func _toggle_pause_menu() -> void:
	if pause_menu_open:
		close_menu()
	else:
		open_menu()
func _on_resume_button_pressed() -> void:
	close_menu()
func _on_frame_advance_button_pressed() -> void:
	if pause_menu_open and is_instance_valid(_mario):
		_mario.advance_one_frame()
		_mario._physics_process(0)
func _on_return_button_pressed() -> void:
	_exit_course()
func _on_button_pressed() -> void:
	_exit_course()
