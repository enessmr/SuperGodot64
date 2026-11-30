extends Node3D
## Title control from title_screen.c and shape_helper.c. No playable demos
## are shipped in this port; exhausting the demo table returns to the splash.
const VISUAL_INTERPOLATOR = preload("res://assets/sm64_visual_interpolator.gd")
@export var interpolate := true
const LOGO := "res://models/Nintendo 64 - Super Mario 64 - Miscellaneous - Logo/Logo/intro_logo.tscn"
const FILE_SELECT := "res://assets/file_select/file_select.tscn"
const GAME_OVER_MUSIC := LibSM64.SEQ_MENU_TITLE_SCREEN | 0x80
const FLIP_ORDER := [0, 1, 2, 3, 7, 11, 10, 9, 8, 4, 5, 6]
const CAMERA_FOCUS := Vector3(0.0, 2.0, 0.0)
const CAMERA_DISTANCE := 20.0
var game_over := false
var state := 0
var animation_frame := 1.0
var sequence := 0
var nods := 5
var still_timer := 0
var demo_countdown := 0
var background_frame := 0
var background_index := -2
var background_tiles: Array[bool] = []
var _accumulator := 0.0
var _loading := false
var _file_select_pending := false
var _initialized := false
var _intro_ticks := 20
var _held: Dictionary = {}
var _background: Control
var _prompt: Control
var _menu_ticks := 0
var _pointer := Vector2(160, 120)
var _button_a := false
var _grab_sources: Dictionary = {}
var _touch_cursors: Dictionary = {}
var _camera_angles := Vector2.ZERO
var _camera_offset := Vector3(0.0, 0.0, CAMERA_DISTANCE)
var _previous_camera_offset := Vector3(0.0, 0.0, CAMERA_DISTANCE)
var _hand_open := preload("res://assets/textures/intro_raw/hand_open.rgba16.png")
var _hand_closed := preload("res://assets/textures/intro_raw/hand_closed.rgba16.png")
const LETTERS := {
	"P": preload("res://assets/textures/segment2/segment2.03200.rgba16.png"),
	"R": preload("res://assets/textures/segment2/segment2.03600.rgba16.png"),
	"E": preload("res://assets/textures/segment2/segment2.01C00.rgba16.png"),
	"S": preload("res://assets/textures/segment2/segment2.03800.rgba16.png"),
	"T": preload("res://assets/textures/segment2/segment2.03A00.rgba16.png"),
	"A": preload("res://assets/textures/segment2/segment2.01400.rgba16.png"),
}
var _title_rows: Array[Texture2D] = []
var _over_rows: Array[Texture2D] = []
var _audio: LibSM64AudioStreamPlayer
@onready var head: Node3D = $MarioHead

func _ready() -> void:
	CustomGlobals.TitleWindow = false
	CustomGlobals._exit_in_progress = false
	game_over = game_over or CustomGlobals.title_game_over
	CustomGlobals.title_game_over = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in 12:
		background_tiles.append(game_over)
	for suffix in ["001C0", "00E40", "01AC0", "02740"]:
		_title_rows.append(load("res://assets/textures/title_screen_bg/title_screen_bg." + suffix + ".rgba16.png"))
	for suffix in ["033C0", "04040", "04CC0", "05940"]:
		_over_rows.append(load("res://assets/textures/title_screen_bg/title_screen_bg." + suffix + ".rgba16.png"))
	var background_layer := CanvasLayer.new()
	background_layer.layer = -1
	add_child(background_layer)
	_background = Control.new()
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.draw.connect(_draw_background)
	background_layer.add_child(_background)
	var foreground := CanvasLayer.new()
	add_child(foreground)
	_prompt = Control.new()
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	foreground.add_child(_prompt)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prompt.draw.connect(_draw_foreground)
	if LibSM64Global.rom.is_empty() and SaveManager.has_cached_rom():
		LibSM64Global.load_rom_file(SaveManager.get_rom_path())
	if LibSM64Global.rom.is_empty():
		var picker := preload("res://libsm64_godot_demo/shared/rom_picker_dialog/rom_picker_dialog.tscn").instantiate()
		add_child(picker)
		picker.rom_loaded.connect(_start)
		picker.pick_rom()
	else:
		_start()

func _start() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_initialized = LibSM64Global.init()
	if not _initialized:
		return
	_audio = LibSM64AudioStreamPlayer.new()
	add_child(_audio)
	_audio.play()
	head.pose(1 if game_over else 0, 1.0, false)
	head.reset_interpolation()
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, GAME_OVER_MUSIC if game_over else LibSM64.SEQ_MENU_TITLE_SCREEN)
	CustomGlobals.prepare_scene(FILE_SELECT)
	CustomGlobals.pending_reveal.clear()
	CustomGlobals.transition.start("star", 20, Color.BLACK, true)

func _input(event: InputEvent) -> void:
	if OS.has_feature("mobile") and event is InputEventMouse:
		return
	if event is InputEventMouseMotion:
		_pointer = head.screen_to_menu(event.position)
		head.cursor = _pointer
		head.move_drag(event.position)
	if event.is_echo():
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		var key := ""
		if event is InputEventKey:
			key = "key:%s" % event.keycode
		elif event is InputEventJoypadButton:
			key = "joy:%s:%s" % [event.device, event.button_index]
		else:
			key = "mouse:%s" % event.button_index
		if event.is_pressed():
			_held[key] = true
		else:
			_held.erase(key)
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT) or event.is_action("libsm64_mario_inputs_button_a"):
		var source := "mouse" if event is InputEventMouseButton else "action"
		var was_pressed := _button_a
		if event.is_pressed():
			_grab_sources[source] = true
		else:
			_grab_sources.erase(source)
		_button_a = not _grab_sources.is_empty()
		if _button_a and not was_pressed:
			head.begin_drag(head.menu_to_screen(_pointer), $Camera3D)
		elif not _button_a and was_pressed:
			head.end_drag()
	if _initialized and not _loading and not _file_select_pending and _intro_ticks == 0 and event.is_pressed() and (event.is_action("libsm64_menu_actions_start") or (event is InputEventKey and event.keycode == KEY_ENTER)):
		_file_select_pending = true
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND)
		_open_file_select()

func _open_file_select() -> void:
	# Keep the title visible until its threaded scene load has completed.
	var packed: PackedScene = await CustomGlobals.scene_loader.fetch(FILE_SELECT)
	if not is_inside_tree():
		return
	if packed == null:
		_file_select_pending = false
		push_error("File select did not finish loading")
		return
	_file_select_pending = false
	_loading = true
	CustomGlobals.change_scene_with_transition(FILE_SELECT, "color", 16, Color.WHITE, "color", 16, Color.WHITE)

func on_scene_warp_failed() -> void:
	_loading = false
	_file_select_pending = false

func _unhandled_input(event: InputEvent) -> void:
	if not _initialized or _loading:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_cursors[event.index] = head.screen_to_menu(event.position)
			head.begin_touch_drag(event.index, event.position, $Camera3D)
		else:
			_touch_cursors.erase(event.index)
			head.end_touch_drag(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _touch_cursors.has(event.index):
		_touch_cursors[event.index] = head.screen_to_menu(event.position)
		head.move_touch_drag(event.index, event.position)
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if not _initialized:
		return
	var fraction := 1.0 if _loading else VISUAL_INTERPOLATOR.fraction(_accumulator, interpolate)
	_render_title_camera(fraction)
	head.render(fraction)
	_prompt.queue_redraw()

func _physics_process(delta: float) -> void:
	if not _initialized or _loading:
		return
	_accumulator += delta
	while _accumulator >= 1.0 / 30.0 and not _loading:
		_accumulator -= 1.0 / 30.0
		_tick()

func _tick() -> void:
	_menu_ticks += 1
	var camera_left := Input.is_action_pressed("libsm64_camera_actions_left")
	var camera_right := Input.is_action_pressed("libsm64_camera_actions_right")
	var camera_up := Input.is_action_pressed("libsm64_camera_actions_up")
	var camera_down := Input.is_action_pressed("libsm64_camera_actions_down")
	_tick_title_camera(camera_left, camera_right, camera_up, camera_down)
	var keyboard_stick := Input.get_vector("libsm64_mario_inputs_stick_left", "libsm64_mario_inputs_stick_right", "libsm64_mario_inputs_stick_up", "libsm64_mario_inputs_stick_down")
	if not keyboard_stick.is_zero_approx():
		_pointer = (_pointer + keyboard_stick * 5.0).clamp(Vector2.ZERO, Vector2(320, 240))
		head.cursor = _pointer
		if _button_a:
			head.move_drag(head.menu_to_screen(_pointer))
	for device in Input.get_connected_joypads():
		var stick := Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		if stick.length() > 0.2:
			_pointer = (_pointer + stick * 5.0).clamp(Vector2.ZERO, Vector2(320, 240))
			head.cursor = _pointer
			if _button_a:
				head.move_drag(head.menu_to_screen(_pointer))
	head.tick_grabbers(Input.is_action_pressed("libsm64_camera_actions_r") or Input.is_key_pressed(KEY_R) or Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER))
	_animate_head(not head.drag_joint.is_empty() or not head.touch_drags.is_empty())
	head.pose(sequence, animation_frame, state == 7, false)
	_tick_background()
	_background.queue_redraw()
	if _intro_ticks > 0:
		_intro_ticks -= 1
		if _intro_ticks == 0:
			LibSM64.play_sound_global(LibSM64.SOUND_MARIO_GAME_OVER if game_over else (LibSM64.SOUND_MARIO_PRESS_START_TO_PLAY if CustomGlobals.title_has_greeted else LibSM64.SOUND_MARIO_HELLO))
			CustomGlobals.title_has_greeted = true
		return
	var active := _file_select_pending or not _held.is_empty() or not keyboard_stick.is_zero_approx() or camera_left or camera_right or camera_up or camera_down
	for device in Input.get_connected_joypads():
		active = active or Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y)).length() > 0.2
	demo_countdown = 0 if active else demo_countdown + 1
	if demo_countdown == 800:
		_loading = true
		CustomGlobals.change_scene_with_transition(LOGO, "star", 20, Color.BLACK, "color", 16, Color.BLACK)
	_prompt.queue_redraw()


func _tick_title_camera(left: bool, right: bool, up: bool, down: bool) -> void:
	# Goddard's controllable title camera: four degrees per C-button tick,
	# pitch limited to 80 degrees, and one-quarter easing toward the orbit.
	_camera_angles.y += 4.0 * (int(left) - int(right))
	_camera_angles.x = clampf(_camera_angles.x + 4.0 * (int(up) - int(down)), -80.0, 80.0)
	var pitch := deg_to_rad(_camera_angles.x)
	var yaw := deg_to_rad(_camera_angles.y)
	var horizontal := CAMERA_DISTANCE * cos(pitch)
	var target_offset := Vector3(horizontal * sin(yaw), -CAMERA_DISTANCE * sin(pitch), horizontal * cos(yaw))
	_previous_camera_offset = _camera_offset
	_camera_offset = _camera_offset.lerp(target_offset, 0.25)


func _render_title_camera(fraction: float) -> void:
	var camera := $Camera3D as Camera3D
	camera.position = CAMERA_FOCUS + _previous_camera_offset.lerp(_camera_offset, clampf(fraction, 0.0, 1.0))
	camera.look_at(CAMERA_FOCUS, Vector3.UP)

func _animate_head(dragging: bool) -> void:
	if game_over and sequence == 1 or game_over and state == 0:
		if state == 0:
			animation_frame = 1.0
			sequence = 1
			state = 1
		else:
			animation_frame += 1.0
			if animation_frame == 166.0:
				animation_frame = 69.0
				state = 4
				sequence = 0
		return
	match state:
		0:
			animation_frame = 1.0
			sequence = 0
			state = 2
			nods = 5
		2:
			if dragging:
				state = 5
			animation_frame += 1.0
			if animation_frame == 810.0:
				animation_frame = 750.0
				nods -= 1
				if nods == 0:
					state = 3
		3:
			animation_frame += 1.0
			if animation_frame == 820.0:
				animation_frame = 69.0
				state = 4
		4:
			animation_frame += 1.0
			if animation_frame == 660.0:
				animation_frame = 661.0
				state = 2
				nods = 5
		5:
			if animation_frame == 660.0:
				state = 7
			else:
				animation_frame += -1.0 if animation_frame > 660.0 else 1.0
			still_timer = 150
		7:
			if dragging:
				still_timer = 300
			else:
				still_timer -= 1
				if still_timer == 0:
					state = 6
			animation_frame = 660.0
		6:
			state = 2
			nods = 5

func _tick_background() -> void:
	if not game_over:
		return
	if background_index == -2:
		if background_frame == 180:
			background_index = -1
			background_frame = 0
	elif background_index != 11 and (background_frame & 1) == 0:
		background_index += 1
		background_tiles[FLIP_ORDER[background_index]] = false
	if background_index != 11:
		background_frame += 1

func _draw_background() -> void:
	var size := get_viewport().get_visible_rect().size / Vector2(320, 240)
	for tile in 12:
		var rows := _over_rows if background_tiles[tile] else _title_rows
		for row in 4:
			var at := Vector2((tile % 4) * 80, floori(tile / 4.0) * 80 + row * 20)
			_background.draw_texture_rect(rows[row], Rect2(at * size, Vector2(80, 20) * size), false)

func _draw_foreground() -> void:
	# A height-based uniform scale keeps glyphs and the hand square on wide
	# windows. Use the inverse of this same transform for mouse/eye input.
	_prompt.draw_set_transform_matrix(head.menu_transform_for_size(get_viewport().get_visible_rect().size))
	if (_menu_ticks & 31) < 20:
		for line in 2:
			var text := "PRESS" if line == 0 else "START"
			for index in text.length():
				_prompt.draw_texture_rect(LETTERS[text[index]], Rect2(Vector2(30 + index * 12, 186 + line * 18), Vector2(16, 16)), false)
	_prompt.draw_texture_rect(_hand_closed if _button_a else _hand_open, Rect2(_pointer - Vector2(8, 8), Vector2(32, 32)), false)
	for index in _touch_cursors:
		var position: Vector2 = _touch_cursors[index]
		_prompt.draw_texture_rect(_hand_closed if head.touch_drags.has(index) else _hand_open, Rect2(position - Vector2(8, 8), Vector2(32, 32)), false)

func _exit_tree() -> void:
	if _initialized:
		_audio.stop()
		LibSM64.stop_background_music(GAME_OVER_MUSIC if game_over else LibSM64.SEQ_MENU_TITLE_SCREEN)
		LibSM64Global.terminate()
