extends CanvasLayer
## US SM64 rotating dialog boxes, running at the original 30 Hz menu rate.
signal closed
signal response_chosen(response: int)
const DATA = preload("res://assets/dialogs/data.json")
const FONT = preload("res://assets/dialogs/font.png")
const STEP := 1.0 / 30.0
enum State { OPENING, OPEN, SCROLLING, CLOSING, CLOSED }
var mario: LibSM64Mario
var previous_mode: int
var previous_action: int
var state := State.CLOSED
var lines_per_page := 4
var left := 30.0
var top := 200.0
var lines: Array[String] = []
var page := 0
var angle := 90.0
var box_scale := 19.0
var scroll := 0.0
var ticks := 0
var _accumulator := 0.0
var _confirm := false
var _owns_player := false
var _preserve_action := false
var _with_response := false
var _white_dialog := false
var _response := 1
var dialog_id := -1
var _view: Control

class DialogView extends Control:
	var dialog: CanvasLayer
	func _draw() -> void:
		dialog.draw_dialog(self)

func show_dialog(player: LibSM64Mario, dialog_id_value: int, extra_options: Dictionary = {}) -> bool:
	var entry: Dictionary = DATA.data.dialogs.get(str(dialog_id_value), {})
	if entry.is_empty():
		push_warning("Missing SM64 dialog %d" % dialog_id_value)
		queue_free()
		return false
	var options := entry.duplicate()
	options.merge(extra_options, true)
	if not extra_options.has("preformatted"):
		options["preformatted"] = true
	var message: String = options.text
	if options.has("variable"):
		message = message.replace("[%]", str(int(options.variable)))
	if not show_message(player, message, options):
		return false
	dialog_id = dialog_id_value
	# audio/external.c: BOWS1 speaks dialogs 21 through 29.
	if dialog_id >= 21 and dialog_id <= 29:
		LibSM64.play_sound_global(LibSM64.SOUND_OBJ_BOWSER_INTRO_LAUGH)
		LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV, LibSM64.SEQ_EVENT_KOOPA_MESSAGE)
	return true

func show_message(player: LibSM64Mario, message: String, options: Dictionary = {}) -> bool:
	if state != State.CLOSED or not is_instance_valid(player) or player.id < 0:
		return false
	if player.is_collecting_star():
		queue_free()
		return false
	if get_tree().get_first_node_in_group("sm64_dialog") != null:
		queue_free()
		return false
	add_to_group("sm64_dialog")
	mario = player
	previous_mode = mario.play_mode
	previous_action = mario.action
	_preserve_action = bool(options.get("preserve_action", false))
	_with_response = bool(options.get("response", false))
	_white_dialog = bool(options.get("white", false))
	mario.pause_game()
	if not _preserve_action:
		mario.action = LibSM64.ACT_READING_NPC_DIALOG
	_owns_player = true
	lines_per_page = clampi(int(options.get("lines", 4)), 1, 8)
	left = float(options.get("left", 30))
	top = float(options.get("top", 200))
	lines.assign(encode_buttons(message.replace("/", " ") if _with_response else message).split("\n") if options.get("preformatted", false) else wrap_message(message))
	layer = 50
	_view = DialogView.new()
	_view.dialog = self
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	state = State.OPENING
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_APPEAR)
	return true

func _input(event: InputEvent) -> void:
	if not _owns_player or not is_instance_valid(mario) or event.is_echo():
		return
	if _with_response and state == State.OPEN and (page + 1) * lines_per_page >= lines.size():
		for direction in ["libsm64_mario_inputs_stick_left", "libsm64_mario_inputs_stick_right", "ui_left", "ui_right"]:
			if InputMap.has_action(direction) and event.is_action_pressed(direction):
				_response = 3 - _response
				LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
				get_viewport().set_input_as_handled()
				return
	for action in [mario.mario_inputs_button_a, mario.mario_inputs_button_b, &"ui_accept"]:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			if state == State.OPEN:
				_confirm = true
			get_viewport().set_input_as_handled()
			return

func _process(delta: float) -> void:
	if not _owns_player:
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
	ticks += 1
	match state:
		State.OPENING:
			angle = maxf(0, angle - 7.5)
			box_scale = maxf(1, box_scale - 1.5)
			if angle == 0:
				state = State.OPEN
		State.OPEN:
			if _confirm:
				if (page + 1) * lines_per_page < lines.size():
					state = State.SCROLLING
					LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_NEXT_PAGE)
				else:
					state = State.CLOSING
					LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_DISAPPEAR)
		State.SCROLLING:
			scroll += lines_per_page * 2
			if scroll >= lines_per_page * 16:
				page += 1
				scroll = 0
				state = State.OPEN
		State.CLOSING:
			angle = minf(90, angle + 10)
			box_scale += 2
			if angle == 90:
				state = State.CLOSED
				_restore_player()
				if _with_response:
					response_chosen.emit(_response)
				closed.emit()
				queue_free()
	_confirm = false

func _restore_player() -> void:
	if not _owns_player:
		return
	_owns_player = false
	if is_instance_valid(mario) and mario.id >= 0:
		if not _preserve_action:
			mario.action = previous_action
		if previous_mode == LibSM64Mario.PlayMode.NORMAL:
			mario.resume_game()
		else:
			mario.play_mode = previous_mode

func _exit_tree() -> void:
	_restore_player()

static func glyph_width(character: String) -> float:
	return float(DATA.data.glyphs.get(character, DATA.data.glyphs["?"]).advance)

static func encode_buttons(message: String) -> String:
	for i in 4:
		message = message.replace("[C]" + ["▲", "▼", "◀", "▶"][i], String.chr(0xe005 + i))
	for i in 5:
		message = message.replace("[%s]" % ["A", "B", "C", "Z", "R"][i], String.chr(0xe000 + i))
	return message

static func wrap_message(message: String) -> Array[String]:
	message = encode_buttons(message)
	var result: Array[String] = []
	for paragraph in message.replace("\r", "").split("\n"):
		var line := ""
		var width := 0.0
		for word in paragraph.split(" ", false):
			var word_width := 0.0
			for character in word:
				word_width += glyph_width(character)
			if width > 0 and width + word_width > 128:
				result.append(line)
				line = ""
				width = 0
			for character in word:
				if width + glyph_width(character) > 128:
					result.append(line)
					line = ""
					width = 0
				width += glyph_width(character)
				line += character
			line += " "
			width += glyph_width(" ")
		result.append(line.strip_edges(false, true))
	return result

# A single layout owns the background, text clipping and footer. All drawing
# goes straight to the window canvas; these are reference dimensions only.
func dialog_layout(screen: Vector2) -> Dictionary:
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	var padding := Vector2(8, 6)
	var widest := 0.0
	for line in lines:
		var cursor := 0.0
		for character in line:
			var glyph: Dictionary = DATA.data.glyphs.get(character, DATA.data.glyphs["?"])
			if glyph.has("rect"):
				widest = maxf(widest, cursor + float(glyph.rect[2]))
			cursor += float(glyph.advance)
	var first := page * lines_per_page
	var page_lines := mini(lines_per_page, lines.size() - first)
	# Blank lines within an original page are intentional. The last page needs
	# no empty trailing slots underneath its final sentence.
	while first + lines_per_page >= lines.size() and page_lines > 1 and lines[first + page_lines - 1].is_empty():
		page_lines -= 1
	if state == State.SCROLLING:
		page_lines = lines_per_page
	var content_height := float(maxi(1, page_lines) * 16)
	var size := Vector2(maxf(143, widest + padding.x * 2), content_height + padding.y * 2 + 12)
	var origin := (screen - Vector2(320, 240) * factor) * 0.5 + Vector2(left - 7, 240 - top - 5) * factor
	var margin := 6.0 * factor
	origin.x = clampf(origin.x, margin, maxf(margin, screen.x - size.x * factor - margin))
	origin.y = clampf(origin.y, margin, maxf(margin, screen.y - size.y * factor - margin))
	origin = origin.round()
	return {"factor": factor, "origin": origin, "size": size, "padding": padding,
		"text_height": content_height, "arrow": Vector2(size.x - padding.x - 8, padding.y + content_height + 2)}

func draw_dialog(view: Control) -> void:
	if state == State.CLOSED:
		return
	var layout := dialog_layout(view.get_viewport_rect().size)
	var factor: float = layout.factor
	var origin: Vector2 = layout.origin
	var padding: Vector2 = layout.padding
	var colors := dialog_colors()
	view.draw_set_transform(origin, -deg_to_rad(angle * 4), Vector2.ONE * factor / box_scale)
	view.draw_rect(Rect2(Vector2.ZERO, layout.size), colors.background)
	view.draw_set_transform(origin + padding * factor, 0, Vector2.ONE * factor)
	var first := page * lines_per_page
	var count := lines_per_page * 2 if state == State.SCROLLING else lines_per_page
	var visible_height: float = layout.text_height
	if state in [State.OPEN, State.SCROLLING]:
		for i in mini(count, lines.size() - first):
			var x := 0.0
			var y := float(i * 16) - scroll
			for character in lines[first + i]:
				var glyph: Dictionary = DATA.data.glyphs.get(character, DATA.data.glyphs["?"])
				if glyph.has("rect"):
					var r: Array = glyph.rect
					var crop_top := maxf(0, -y)
					var height := minf(float(r[3]) - crop_top, visible_height - maxf(0, y))
					if height > 0:
						view.draw_texture_rect_region(FONT, Rect2(x, maxf(0, y), r[2], height), Rect2(r[0], r[1] + crop_top, r[2], height), colors.foreground)
				x += float(glyph.advance)
		if _with_response and state == State.OPEN and (page + 1) * lines_per_page >= lines.size():
			var choice_y := float((lines.size() - first - 1) * 16 + 3)
			var choice_line: String = lines[lines.size() - 1]
			var label_start := choice_line.find("Yes" if _response == 1 else "No")
			var choice_x := -8.0
			for character in choice_line.substr(0, maxi(0, label_start)):
				choice_x += glyph_width(character)
			view.draw_colored_polygon(PackedVector2Array([Vector2(choice_x, choice_y), Vector2(choice_x, choice_y + 8), Vector2(choice_x + 5, choice_y + 4)]), colors.foreground)
		elif state == State.OPEN and (ticks & 15) < 8:
			view.draw_set_transform(origin, 0, Vector2.ONE * factor)
			var arrow: Vector2 = layout.arrow
			var triangle := PackedVector2Array([arrow, arrow + Vector2(8, 0), arrow + Vector2(4, 5)]) if (page + 1) * lines_per_page < lines.size() else PackedVector2Array([arrow, arrow + Vector2(0, 8), arrow + Vector2(5, 4)])
			view.draw_colored_polygon(triangle, colors.foreground)

func dialog_colors() -> Dictionary:
	return {
		"background": Color(1, 1, 1, 150.0 / 255.0) if _white_dialog else Color(0, 0, 0, 150.0 / 255.0),
		"foreground": Color.BLACK if _white_dialog else Color.WHITE,
	}
