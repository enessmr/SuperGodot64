extends CanvasLayer
## US SM64 rotating dialog boxes, running at the original 30 Hz menu rate.
signal closed
signal response_chosen(response: int)
const DATA = preload("res://assets/dialogs/data.json")
const FONT = preload("res://assets/dialogs/font.png")

static func font_region(rect: Rect2) -> Rect2:
	var scale := float(FONT.get_width()) / 256.0
	return Rect2(rect.position * scale, rect.size * scale)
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
var _star_save := false
var _native_clip: Control
var _previous_angle := 90.0
var _previous_scale := 19.0
var _previous_scroll := 0.0
var _response_sent := false
var _was_paused := false
var _audio_modes: Dictionary = {}
var _response_scroll = preload("res://assets/sm64_menu_scrolling.gd").new()
var _dialog_camera: Node

static func mario_ready_to_speak(player: LibSM64Mario) -> bool:
	if not is_instance_valid(player) or player.id < 0 or player.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return false
	if player.grounded_frames < 2:
		return false
	var action := int(player.action)
	var group := action & LibSM64.ACT_GROUP_MASK
	return (group == LibSM64.ACT_GROUP_STATIONARY or group == LibSM64.ACT_GROUP_MOVING or action == LibSM64.ACT_WAITING_FOR_DIALOG) \
		and (action & (LibSM64.ACT_FLAG_AIR | LibSM64.ACT_FLAG_RIDING_SHELL | LibSM64.ACT_FLAG_INVULNERABLE)) == 0 \
		and action != LibSM64.ACT_FIRST_PERSON

class DialogView extends Control:
	var dialog: CanvasLayer
	func _draw() -> void:
		dialog.draw_dialog(self)

class NativeTextView extends Control:
	var dialog: CanvasLayer
	func _draw() -> void:
		dialog.draw_native_contents(self)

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
	if player.play_mode == LibSM64Mario.PlayMode.NORMAL and player.grounded_frames < 2:
		return false
	if not bool(options.get("preserve_action", false)) and player.play_mode != LibSM64Mario.PlayMode.PAUSED and not mario_ready_to_speak(player):
		return false
	_star_save = bool(options.get("star_save", false)) and _with_star_save_id(options)
	if player.is_collecting_star() and not _star_save:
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
	if not _preserve_action:
		mario.forward_velocity = 0.0
		mario.velocity = Vector3.ZERO
		mario.action = LibSM64.ACT_READING_NPC_DIALOG
	mario.pause_for_dialog()
	if not _preserve_action and not _star_save:
		var speaker := options.get("target", get_parent()) as Node3D
		if is_instance_valid(speaker) and speaker != mario:
			mario.face_toward_global_position(speaker.global_position)
			_dialog_camera = preload("res://assets/npc_dialog_camera.gd").new()
			add_child(_dialog_camera)
			if not _dialog_camera.call("begin", mario, speaker, float(options.get("focus_height", 1.2))):
				_dialog_camera.queue_free()
				_dialog_camera = null
	_owns_player = true
	if _star_save:
		_was_paused = get_tree().paused
		for audio in get_tree().root.find_children("*", "LibSM64AudioStreamPlayer", true, false):
			_audio_modes[audio] = audio.process_mode
			audio.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().paused = true
	lines_per_page = clampi(int(options.get("lines", 4)), 1, 8)
	left = float(options.get("left", 30))
	top = float(options.get("top", 200))
	lines.assign(encode_buttons(message.replace("/", "  " if _star_save else " ") if _with_response else message).split("\n") if options.get("preformatted", false) else wrap_message(message))
	layer = 50
	_view = DialogView.new()
	_view.dialog = self
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _star_save:
		_native_clip = NativeTextView.new()
		_native_clip.dialog = self
		_native_clip.clip_contents = true
		_native_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_native_clip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_native_clip)
		_update_native_clip()
	state = State.OPENING
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_APPEAR)
	return true

func _with_star_save_id(options: Dictionary) -> bool:
	# Only the star handler may bypass the ordinary dialogue interruption guard.
	return options.get("preserve_action", false) and options.get("response", false)

func _input(event: InputEvent) -> void:
	if not _owns_player or not is_instance_valid(mario) or event.is_echo():
		return
	if not _star_save and _with_response and state == State.OPEN and (page + 1) * lines_per_page >= lines.size():
		for direction in ["libsm64_mario_inputs_stick_left", "libsm64_mario_inputs_stick_right", "ui_left", "ui_right"]:
			if InputMap.has_action(direction) and event.is_action_pressed(direction):
				_response = 3 - _response
				LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
				get_viewport().set_input_as_handled()
				return
	var confirm_actions: Array = [mario.mario_inputs_button_a, mario.mario_inputs_button_b]
	if not _star_save:
		confirm_actions.append(&"ui_accept")
	for action in confirm_actions:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			if state == State.OPEN:
				_confirm = true
			get_viewport().set_input_as_handled()
			return

func _process(delta: float) -> void:
	if state == State.CLOSED:
		return
	if not is_instance_valid(mario) or mario.id < 0:
		queue_free()
		return
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and state != State.CLOSED:
		_accumulator -= STEP
		_tick()
	_view.queue_redraw()
	if _star_save:
		_update_native_clip()
		_native_clip.queue_redraw()

func _tick() -> void:
	_previous_angle = angle
	_previous_scale = box_scale
	_previous_scroll = scroll
	ticks += 1
	match state:
		State.OPENING:
			angle = maxf(0, angle - 7.5)
			box_scale = maxf(1, box_scale - 1.5)
			if angle == 0:
				state = State.OPEN
		State.OPEN:
			if _star_save and (page + 1) * lines_per_page >= lines.size():
				var axis := Input.get_action_raw_strength(mario.mario_inputs_stick_right) - Input.get_action_raw_strength(mario.mario_inputs_stick_left)
				var next := clampi(_response + _response_scroll.step(axis), 1, 2)
				if next != _response:
					_response = next
					LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)
			if _confirm:
				if (page + 1) * lines_per_page < lines.size():
					state = State.SCROLLING
					LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_NEXT_PAGE)
				else:
					state = State.CLOSING
					if not _star_save:
						LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_DISAPPEAR)
		State.SCROLLING:
			scroll += lines_per_page * 2
			if scroll >= lines_per_page * 16:
				page += 1
				scroll = 0
				_previous_scroll = 0
				state = State.OPEN
		State.CLOSING:
			if _star_save and angle == 20.0 and not _response_sent:
				_response_sent = true
				LibSM64.play_sound_global(LibSM64.SOUND_MENU_MESSAGE_DISAPPEAR)
				_restore_player()
				response_chosen.emit(_response)
			angle = minf(90, angle + 10)
			box_scale += 2
			if angle == 90:
				state = State.CLOSED
				_restore_player()
				if _with_response and not _response_sent:
					response_chosen.emit(_response)
				closed.emit()
				queue_free()
	_confirm = false

func _restore_player() -> void:
	if not _owns_player:
		return
	_owns_player = false
	if is_instance_valid(_dialog_camera):
		_dialog_camera.call("finish")
	if _star_save:
		get_tree().paused = _was_paused
		for audio in _audio_modes:
			if is_instance_valid(audio):
				audio.process_mode = _audio_modes[audio]
		_audio_modes.clear()
	if is_instance_valid(mario) and mario.id >= 0:
		if not _preserve_action:
			mario.action = LibSM64.ACT_IDLE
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
	if _star_save:
		draw_native_box(view)
		return
	var layout := dialog_layout(view.get_viewport_rect().size)
	var factor: float = layout.factor
	var origin: Vector2 = layout.origin
	var padding: Vector2 = layout.padding
	var colors := dialog_colors()
	var fraction := clampf(_accumulator / STEP, 0.0, 1.0)
	var rendered_angle := lerpf(_previous_angle, angle, fraction)
	var rendered_scale := lerpf(_previous_scale, box_scale, fraction)
	var rendered_scroll := lerpf(_previous_scroll, scroll, fraction)
	view.draw_set_transform(origin, -deg_to_rad(rendered_angle * 4), Vector2.ONE * factor / rendered_scale)
	view.draw_rect(Rect2(Vector2.ZERO, layout.size), colors.background)
	view.draw_set_transform(origin + padding * factor, 0, Vector2.ONE * factor)
	var first := page * lines_per_page
	var count := lines_per_page * 2 if state == State.SCROLLING else lines_per_page
	var visible_height: float = layout.text_height
	if state in [State.OPEN, State.SCROLLING]:
		for i in mini(count, lines.size() - first):
			var x := 0.0
			var y := float(i * 16) - rendered_scroll
			for character in lines[first + i]:
				var glyph: Dictionary = DATA.data.glyphs.get(character, DATA.data.glyphs["?"])
				if glyph.has("rect"):
					var r: Array = glyph.rect
					var crop_top := maxf(0, -y)
					var height := minf(float(r[3]) - crop_top, visible_height - maxf(0, y))
					if height > 0:
						view.draw_texture_rect_region(FONT, Rect2(x, maxf(0, y), r[2], height), font_region(Rect2(r[0], r[1] + crop_top, r[2], height)), colors.foreground)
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

# Star save dialogues retain the decomp's fixed box, scissors and response slots.
func _native_transform() -> Transform2D:
	var screen := _view.get_viewport_rect().size
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	var fraction := clampf(_accumulator / STEP, 0, 1)
	var rotation_angle := lerpf(_previous_angle, angle, fraction)
	var zoom := lerpf(_previous_scale, box_scale, fraction)
	return Transform2D(-deg_to_rad(rotation_angle * 4), Vector2.ONE * factor / zoom, 0,
		(screen - Vector2(320, 240) * factor) * 0.5 + Vector2(left, 240 - top) * factor)

func _update_native_clip() -> void:
	var screen := _view.get_viewport_rect().size
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	_native_clip.position = (screen - Vector2(320, 240) * factor) * 0.5 + Vector2(0, 240 - top) * factor
	_native_clip.size = Vector2(320, lines_per_page * 16) * factor

func draw_native_box(view: Control) -> void:
	view.draw_set_transform_matrix(_native_transform())
	view.draw_rect(Rect2(-7, -5, 143, lines_per_page * 16 + 8), Color(0, 0, 0, 150.0 / 255.0))
	if state == State.OPEN and (page + 1) * lines_per_page < lines.size() and (ticks & 8) == 0:
		# render_dialog_string_color: rotating triangle at the page footer.
		var at := Vector2(178, lines_per_page * 16 - 5)
		view.draw_colored_polygon(PackedVector2Array([at, at + Vector2(6.4, 6.4), at + Vector2(12.8, 0)]), Color.WHITE)

func draw_native_contents(view: Control) -> void:
	if state == State.CLOSED:
		return
	var transform := _native_transform()
	transform.origin -= _native_clip.position
	view.draw_set_transform_matrix(transform)
	var first := page * lines_per_page
	var count := lines_per_page * 2 if state == State.SCROLLING else lines_per_page
	var offset := lerpf(_previous_scroll, scroll, clampf(_accumulator / STEP, 0, 1))
	for i in mini(count, lines.size() - first):
		var x := 0.0
		for character in lines[first + i]:
			var glyph: Dictionary = DATA.data.glyphs.get(character, DATA.data.glyphs["?"])
			if glyph.has("rect"):
				var r: Array = glyph.rect
				view.draw_texture_rect_region(FONT, Rect2(x, i * 16 - 2 - offset, r[2], r[3]), font_region(Rect2(r[0], r[1], r[2], r[3])))
			x += float(glyph.advance)
	if first + lines_per_page >= lines.size():
		var at := Vector2(_response * 56 - 47, (lines.size() - first) * 16 - 18)
		view.draw_colored_polygon(PackedVector2Array([at, at + Vector2(8, 8), at + Vector2(0, 16)]), Color.WHITE)
