extends CanvasLayer
## Render96ex course-complete menu; gameplay timing comes from ingame_menu.c.
signal chosen(option: int)
const SCROLL = preload("res://assets/sm64_menu_scrolling.gd")
const DIALOG = preload("res://assets/sm64_dialog.gd")
const RENDER96_HUD = preload("res://assets/render96_hud_text.gd")
const POST_STAR_FANFARE = preload("res://assets/audio/render96_jingles/event_star_fanfare.wav")
const OPTIONS := ["SAVE & CONTINUE", "SAVE & QUIT", "CONTINUE, DON'T SAVE", "SAVE & EXIT GAME"]
const STEP := 1.0 / 30.0
enum State { TALLY, OPTIONS, CLOSED }
var state := State.TALLY
var mario: LibSM64Mario
var result: Dictionary
var _previous_mode: int
var _previous_process_mode: int
var _was_paused := false
var _old_mouse_mode: int
var _audio_modes: Dictionary = {}
var _selected := 0
var _ticks := 0
var _alpha := 0
var _coins := 0
var _coin_equal := false
var _fanfare_played := false
var _accumulator := 0.0
var _confirm := false
var _owns_player := false
var _scroll = SCROLL.new()
var _view: Control
var _fanfare_player: AudioStreamPlayer

class SaveView extends Control:
	var menu: CanvasLayer
	func _draw() -> void:
		menu._draw_menu(self)

func open(player: LibSM64Mario, course_result: Dictionary) -> void:
	mario = player
	result = course_result.duplicate(true)
	_previous_mode = mario.play_mode
	_previous_process_mode = mario.process_mode
	_was_paused = get_tree().paused
	_old_mouse_mode = Input.mouse_mode
	_owns_player = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Time stop still allows Mario's cap animation and the native audio mixer.
	mario.process_mode = Node.PROCESS_MODE_ALWAYS
	for audio in get_tree().root.find_children("*", "LibSM64AudioStreamPlayer", true, false):
		_audio_modes[audio] = audio.process_mode
		audio.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	add_to_group("sm64_dialog")
	TouchControls.release_inputs()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	layer = 60
	_view = SaveView.new()
	_view.menu = self
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fanfare_player = AudioStreamPlayer.new()
	_fanfare_player.stream = POST_STAR_FANFARE
	_fanfare_player.volume_db = -3.0
	_fanfare_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_fanfare_player.finished.connect(_resume_background_music)
	add_child(_fanfare_player)

func _process(delta: float) -> void:
	if not _owns_player or state == State.CLOSED:
		return
	if not is_instance_valid(mario) or mario.id < 0:
		queue_free()
		return
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and state != State.CLOSED:
		_accumulator -= STEP
		_tick()
	_view.queue_redraw()

func _tick() -> void:
	# The counter is drawn before it advances, as in print_hud_course_complete_coins.
	var total := int(result.get("coins", 0))
	if _coins >= total:
		_coins = total
		_coin_equal = true
	elif (_ticks & 1) != 0 or total > 70:
		_coins += 1
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_YOSHI_GAIN_LIVES)
		if _coins in [50, 100, 150]:
			mario.add_lives(1)
			LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COLLECT_1UP)
		if _coins == total and result.get("high_score", false):
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_MARIO_CASTLE_WARP2)
	if _coins == total and result.get("new_star", false) and not _fanfare_played:
		_fanfare_played = true
		LibSM64.stop_all_music()
		_fanfare_player.play()
	if state == State.TALLY:
		if _ticks > 100 and _coin_equal:
			state = State.OPTIONS
			_alpha = 0
			mario.pause_game()
	elif state == State.OPTIONS:
		var axis := Input.get_action_raw_strength(mario.mario_inputs_stick_down) - Input.get_action_raw_strength(mario.mario_inputs_stick_up)
		var direction: int = _scroll.step(axis)
		var next := clampi(_selected + direction, 0, OPTIONS.size() - 1)
		if next != _selected:
			_selected = next
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
		if _ticks > 110 and _confirm:
			state = State.CLOSED
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND)
			_restore_player()
			chosen.emit(_selected)
			queue_free()
	_confirm = false
	_alpha = mini(250, _alpha + 25)
	_ticks += 1

func _resume_background_music() -> void:
	var music := get_tree().get_first_node_in_group("level_globals") as LevelGlobals
	if is_instance_valid(music) and is_instance_valid(mario):
		music.play_musik(mario.flags)

func _input(event: InputEvent) -> void:
	if not _owns_player or state == State.CLOSED or event.is_echo():
		return
	if event.is_action_pressed(mario.mario_inputs_button_a) or event.is_action_pressed("libsm64_menu_actions_start"):
		# Never buffer a press made during the tally or the opening lockout.
		_confirm = state == State.OPTIONS and _ticks > 110
		get_viewport().set_input_as_handled()
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction:
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if not _owns_player or state != State.OPTIONS or event is not InputEventScreenTouch or not event.pressed:
		return
	var screen := _view.get_viewport_rect().size
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	var point: Vector2 = (event.position - (screen - Vector2(320, 240) * factor) * 0.5) / factor
	for index in OPTIONS.size():
		if Rect2(88, 132 + index * 20, 224, 20).has_point(point):
			if _selected != index:
				_selected = index
				LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
			_confirm = _ticks > 110
			get_viewport().set_input_as_handled()
			break

func _restore_player() -> void:
	if not _owns_player:
		return
	_owns_player = false
	get_tree().paused = _was_paused
	if is_instance_valid(mario) and mario.id >= 0:
		mario.process_mode = _previous_process_mode
		if _previous_mode == LibSM64Mario.PlayMode.NORMAL:
			mario.resume_game()
		else:
			mario.play_mode = _previous_mode
	for audio in _audio_modes:
		if is_instance_valid(audio):
			audio.process_mode = _audio_modes[audio]
	_audio_modes.clear()
	Input.mouse_mode = _old_mouse_mode

func _exit_tree() -> void:
	_restore_player()

func _text(view: Control, at: Vector2, message: String, color: Color) -> void:
	var x := at.x
	for character in DIALOG.encode_buttons(message):
		var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
		if glyph.has("rect"):
			var r: Array = glyph.rect
			view.draw_texture_rect_region(DIALOG.FONT, Rect2(x, at.y, r[2], r[3]),
				DIALOG.font_region(Rect2(r[0], r[1], r[2], r[3])), color)
		x += float(glyph.advance)

func _shadow_text(view: Control, at: Vector2, message: String, alpha: float) -> void:
	_text(view, at + Vector2(2, 2), message, Color(0, 0, 0, alpha))
	_text(view, at, message, Color(1, 1, 1, alpha))

func _hud(view: Control, at: Vector2, message: String, color := Color.WHITE) -> void:
	RENDER96_HUD.draw_hud_line(view, at, message, 16.0, color, 318.0 - at.x)

func _draw_menu(view: Control) -> void:
	if state == State.CLOSED:
		return
	var screen := view.get_viewport_rect().size
	if state == State.OPTIONS:
		view.draw_rect(Rect2(Vector2.ZERO, screen), Color(0, 0, 0, 110.0 / 255.0))
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	view.draw_set_transform((screen - Vector2(320, 240) * factor) * 0.5, 0, Vector2.ONE * factor)
	var alpha := float(_alpha) / 255.0
	var course := int(result.get("course", 0))
	var key_course := course in [16, 17]
	var pulse := (sin(float(_ticks * 0x1000) * TAU / 65536.0) * 50.0 + 200.0) / 255.0
	if key_course:
		var name := "   BOWSER IN THE DARK WORLD" if course == 16 else "   BOWSER IN THE FIRE SEA"
		_shadow_text(view, Vector2(69, 92), name + "  CLEAR", alpha)
		_hud(view, Vector2(70, 67), "CONGRATULATIONS", Color(pulse, pulse, pulse))
	else:
		if course >= 1 and course <= 15:
			_shadow_text(view, Vector2(63, 57), "COURSE", alpha)
			_shadow_text(view, Vector2(102, 57), str(course), alpha)
		_hud(view, Vector2(55, 77), "*", Color(1, 1, 1, alpha))
		_shadow_text(view, Vector2(74, 77), String(result.get("name", "ONE OF THE CASTLE'S SECRET STARS!")), alpha)
	var coin_y := 111 if key_course else 103
	_hud(view, Vector2(118, coin_y), "$")
	_hud(view, Vector2(134, coin_y), "x")
	_hud(view, Vector2(150, coin_y), str(_coins))
	if _coin_equal and result.get("high_score", false):
		_hud(view, Vector2(109, 36), "HI SCORE", Color(pulse, pulse, pulse))
	if state == State.OPTIONS:
		for index in OPTIONS.size():
			_text(view, Vector2(112, 138 + index * 20), OPTIONS[index], Color(1, 1, 1, alpha))
		var y := 138.0 + _selected * 20.0
		view.draw_colored_polygon(PackedVector2Array([Vector2(100, y + 16), Vector2(108, y + 8), Vector2(100, y)]), Color(1, 1, 1, alpha))
