extends CanvasLayer
signal chosen(option: int)

const OPTIONS := ["SAVE AND CONTINUE", "SAVE AND QUIT", "CONTINUE WITHOUT SAVING"]
var mario: LibSM64Mario
var _previous_mode: int
var _selected := 0
var _view: Control

class SaveView extends Control:
	var menu: CanvasLayer
	func _draw() -> void:
		menu._draw_menu(self)

func open(player: LibSM64Mario) -> void:
	mario = player
	_previous_mode = mario.play_mode
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	layer = 110
	_view = SaveView.new()
	_view.menu = self
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_APPEAR)

func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("libsm64_mario_inputs_stick_up") or event.is_action_pressed("libsm64_mario_inputs_stick_left"):
		_selected = posmod(_selected - 1, OPTIONS.size())
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
		_view.queue_redraw()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("libsm64_mario_inputs_stick_down") or event.is_action_pressed("libsm64_mario_inputs_stick_right"):
		_selected = posmod(_selected + 1, OPTIONS.size())
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
		_view.queue_redraw()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("libsm64_mario_inputs_button_a") or event.is_action_pressed("libsm64_mario_inputs_button_b") or event.is_action_pressed("ui_accept"):
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_DISAPPEAR)
		if is_instance_valid(mario) and mario.id >= 0:
			mario.play_mode = _previous_mode
		chosen.emit(_selected)
		queue_free()
		get_viewport().set_input_as_handled()

func _draw_menu(view: Control) -> void:
	var center := view.get_viewport_rect().size * 0.5
	var scale_factor := minf(view.get_viewport_rect().size.x / 320.0, view.get_viewport_rect().size.y / 240.0)
	var size := Vector2(230, 88) * scale_factor
	var origin := (center - size * 0.5).round()
	view.draw_rect(Rect2(origin, size), Color(0.02, 0.04, 0.12, 0.92))
	view.draw_rect(Rect2(origin, size), Color.WHITE, false, maxf(1.0, scale_factor))
	var font := ThemeDB.fallback_font
	var font_size := maxi(12, roundi(9 * scale_factor))
	for index in OPTIONS.size():
		var y := origin.y + (25 + index * 23) * scale_factor
		var color := Color(1, 0.9, 0.35) if index == _selected else Color.WHITE
		var prefix := "> " if index == _selected else "  "
		view.draw_string(font, Vector2(origin.x + 20 * scale_factor, y), prefix + OPTIONS[index], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
