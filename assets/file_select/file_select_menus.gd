extends Node
## US file-select phases from src/menu/file_select.c. Rendering uses the
## existing Godot tiles and the original menu font; save operations stay on disk.
enum Mode { MAIN, SCORE, COPY, ERASE, SOUND }
enum Phase { SELECT, DESTINATION, COMPLETE, PROMPT, ERASED }
const FONT_RENDERER = preload("res://assets/file_select/file_select_font.gd")
const COURSE_DATA = preload("res://assets/star_select/native_data.json")

const YES_RECT := Rect2(140, 30, 29, 19)
const NO_RECT := Rect2(189, 30, 29, 19)
const WOOD_PATH := "res://models/Nintendo 64 - Super Mario 64 - Miscellaneous - File Select Menu/File Menu/"
const WOODS := [
	preload("res://assets/file_select/texures/main_menu_seg7.04468.rgba16.png"),
	preload("res://assets/file_select/texures/main_menu_seg7.04C68.rgba16.png"),
	preload("res://assets/file_select/texures/main_menu_seg7.03C68.rgba16.png"),
	preload("res://assets/file_select/texures/main_menu_seg7.03468.rgba16.png"),
	preload("res://assets/file_select/texures/main_menu_seg7.05468.rgba16.png")
]
const SLOTS := ["a", "b", "c", "d"]
var menu: Node3D
var mode := Mode.MAIN
var phase := Phase.SELECT
var phase_timer := 0
var selected_slot := ""
var score_slot := ""
var high_scores := false
var message := "SELECT FILE"
var _next_message := ""
var _fade := 0
var _temporary_message := false
var _accumulator := 0.0
var _view: Control
var _navigation: Array[Node3D] = []
var _actions: Array[String] = []
var _hit_rects: Dictionary = {}
var _homes: Dictionary = {}
var _zooms: Dictionary = {}
var _background_materials: Array[StandardMaterial3D] = []
var _files: Dictionary = {}
var _score_rows: Array[Dictionary] = []
var _font := FONT_RENDERER.new()
var _idle_hand: ImageTexture
var _grab_hand: ImageTexture
var _cursor_click := 0
var _base_alpha := 0
var _layout_size := Vector2.ZERO
var _sound_mode := 0
var _mode_snapshot: Dictionary = {}
var _transition_tile: Node3D
var _sound_effect: AudioEffectStereoEnhance

func _ready() -> void:
	_idle_hand = ImageTexture.create_from_image(Image.load_from_file("res://assets/file_select/native/hand_idle.png"))
	_grab_hand = ImageTexture.create_from_image(Image.load_from_file("res://assets/file_select/native/hand_grab.png"))
	var settings := ConfigFile.new()
	if settings.load("user://saves/menu_sound.cfg") == OK:
		_sound_mode = clampi(settings.get_value("audio", "mode", 0), 0, 2)
	_apply_sound_mode()
	for slot: String in SLOTS:
		_files[slot] = SaveManager.load_file(slot)
		_homes[slot] = menu.get_node("ButtonFile" + slot.to_upper()).transform
	for caption in ["Label3D", "Label3D2", "Label3D3", "Label3D4"]:
		menu.get_node(caption).hide()
	for mesh: MeshInstance3D in menu.get_node("ButtonWood").find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var original := mesh.get_active_material(surface) as StandardMaterial3D
			if original != null:
				var material := original.duplicate() as StandardMaterial3D
				material.metallic_specular = 0
				material.roughness = 1
				mesh.set_surface_override_material(surface, material)
				_background_materials.append(material)
	for index in 4:
		var tile := load(WOOD_PATH + "button_wood.tscn").instantiate() as Node3D
		tile.name = "FileMenuAction" + str(index)
		tile.position = Vector3(8.0 - index * 8.0, -6.5, -0.9)
		tile.rotation.y = PI
		tile.scale = Vector3.ONE * 0.13
		menu.add_child(tile)
		_create_action_area(tile)
		_navigation.append(tile)
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_view = Control.new()
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.draw.connect(_draw)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_refresh_navigation()
	menu._pointer_position = _canvas() * Vector2(160, 120)

func _create_action_area(tile: Node3D) -> void:
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in tile.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.visible:
			var at: AABB = mesh.global_transform * mesh.mesh.get_aabb()
			bounds = bounds.merge(at) if found else at
			found = true
	var area := Area3D.new()
	area.name = "FileInteraction"
	area.top_level = true
	area.collision_layer = menu.BUTTON_LAYER
	area.collision_mask = 0
	area.monitoring = false
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bounds.size.max(Vector3(0.1, 0.1, 0.2))
	collision.shape = box
	area.add_child(collision)
	tile.add_child(area)
	area.global_position = bounds.get_center()

func _canvas() -> Transform2D:
	var size := _logical_size()
	var factor: float = minf(size.y / 240.0, size.x / 320.0)
	var logical_size := Vector2(320.0, 240.0) * factor
	return Transform2D(Vector2(factor, 0), Vector2(0, factor), (size - logical_size) * 0.5)

func _logical_size() -> Vector2:
	return _view.size

func _screen(point: Vector3) -> Vector2:
	return _canvas().affine_inverse() * menu._camera.unproject_position(point)

func _sound(sound: int) -> void:
	if menu._libsm64_was_init:
		LibSM64.play_sound_global(sound)

func _set_message(text: String, temporary := false) -> void:
	_next_message = text
	_temporary_message = temporary

func _base_message() -> String:
	match mode:
		Mode.SCORE: return "CHECK FILE"
		Mode.COPY:
			return "NO EMPTY FILE" if _all_files_exist() else ("COPY IT TO WHERE?" if phase == Phase.DESTINATION else "COPY FILE")
		Mode.ERASE: return "ERASE FILE"
		Mode.SOUND: return "SOUND SELECT"
	return "SELECT FILE"

func _all_files_exist() -> bool:
	return SLOTS.all(func(slot): return SaveManager.has_save_data(slot))

func _refresh_navigation() -> void:
	match mode:
		Mode.MAIN: _actions.assign(["score", "copy", "erase", "sound"])
		Mode.SCORE: _actions.assign(["return", "copy", "erase"])
		Mode.COPY: _actions.assign(["return", "score", "erase"])
		Mode.ERASE: _actions.assign(["return", "score", "copy"])
		Mode.SOUND: _actions.assign(["stereo", "mono", "headset"])
	for index in _navigation.size():
		var tile := _navigation[index]
		tile.visible = index < _actions.size()
		tile.get_node("FileInteraction").collision_layer = menu.BUTTON_LAYER if tile.visible else 0
		if not tile.visible: continue
		var action: String = _actions[index]
		tile.get_node("FileInteraction").set_meta("menu_action", action)
		var texture: Texture2D = WOODS[["return", "score", "copy", "erase", "sound"].find(action)] if mode != Mode.SOUND else preload("res://assets/file_select/texures/main_menu_seg7.00018.rgba16.png")
		for mesh: MeshInstance3D in tile.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh == null: continue
			for surface in mesh.mesh.get_surface_count():
				var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
				if material != null:
					var tinted := material.duplicate() as StandardMaterial3D
					tinted.metallic_specular = 0
					tinted.roughness = 1
					tinted.albedo_texture = texture
					mesh.set_surface_override_material(surface, tinted)
	for index in _background_materials.size():
		_background_materials[index].albedo_texture = WOODS[mode]
	_layout_tiles()
	for slot: String in SLOTS:
		menu.get_node("ButtonFile" + slot.to_upper()).visible = mode != Mode.SOUND

func _set_tiles_visible(visible: bool) -> void:
	for slot: String in SLOTS:
		menu.get_node("ButtonFile" + slot.to_upper()).visible = visible
	for tile in _navigation:
		tile.visible = visible

func navigate(action: String) -> void:
	if mode == Mode.SOUND and action in ["stereo", "mono", "headset"] and not menu._loading:
		_sound_mode = ["stereo", "mono", "headset"].find(action)
		_apply_sound_mode()
		var settings := ConfigFile.new()
		settings.set_value("audio", "mode", _sound_mode)
		settings.save("user://saves/menu_sound.cfg")
		_return_from_sound()
		return
	if menu._loading or phase != Phase.SELECT or not score_slot.is_empty() or (mode == Mode.SCORE and phase_timer < 31):
		return
	var target: int = {"return": Mode.MAIN, "score": Mode.SCORE, "copy": Mode.COPY, "erase": Mode.ERASE, "sound": Mode.SOUND}.get(action, mode)
	if target == mode: return
	var index := _actions.find(action)
	if index < 0: return
	if mode == Mode.MAIN:
		_open_mode(target, index)
	else:
		_leave_mode(target)

func _open_mode(target: int, index: int) -> void:
	_zooms.clear()
	for slot: String in SLOTS:
		menu.get_node("ButtonFile" + slot.to_upper()).transform = _homes[slot]
	menu.begin_selection(_navigation[index], func() -> void:
		menu.finish_menu_selection()
		mode = target
		phase = Phase.SELECT
		phase_timer = 0
		selected_slot = ""
		_set_message(_base_message())
		_refresh_navigation()
	)
	_mode_snapshot = {"origin": menu._selection_origin, "target": menu._selection_target, "size": menu._selection_box_size}

func _leave_mode(target: int) -> void:
	# The colored full-screen parent shrinks back to its main-menu location;
	# crosslinks then grow the new main-menu parent, just like load_*_from_submenu.
	var previous := mode
	if _transition_tile == null:
		_transition_tile = load(WOOD_PATH + "button_wood.tscn").instantiate() as Node3D
		menu.add_child(_transition_tile)
		for mesh: MeshInstance3D in _transition_tile.find_children("*", "MeshInstance3D", true, false):
			for surface in mesh.mesh.get_surface_count():
				mesh.set_surface_override_material(surface, mesh.get_active_material(surface).duplicate())
	var tile := _transition_tile
	tile.show()
	for mesh: MeshInstance3D in tile.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			material.albedo_texture = WOODS[previous]
			material.metallic_specular = 0
			material.roughness = 1
			mesh.set_surface_override_material(surface, material)
	mode = Mode.MAIN
	phase = Phase.SELECT
	_refresh_navigation()
	menu._selected_button = tile
	menu._selection_origin = _mode_snapshot.origin
	menu._selection_target = _mode_snapshot.target
	menu._selection_box_size = _mode_snapshot.size
	menu._update_selection_fit()
	tile.position = menu._selection_target
	tile.basis = menu._selection_origin.basis.scaled_local(menu._selection_full_stretch) * Basis(Vector3.UP, PI)
	_sound(LibSM64.SOUND_MENU_CAMERA_ZOOM_OUT)
	menu.reverse_selection(func() -> void:
		menu.finish_menu_selection()
		tile.hide()
		phase_timer = 0
		_set_message(_base_message())
		if target != Mode.MAIN:
			_open_mode(target, target - 1)
	)

# True consumes the click; false allows the main menu to start the game.
func activate_slot(slot: String) -> bool:
	if mode == Mode.MAIN:
		return false
	if mode == Mode.SOUND:
		return true
	if menu._loading or phase_timer < 31 or phase in [Phase.COMPLETE, Phase.ERASED]:
		return true
	match mode:
		Mode.SCORE:
			if not SaveManager.has_save_data(slot):
				_buzz(slot, "NO SAVED DATA EXISTS")
			else:
				high_scores = false
				menu.begin_selection(menu.get_node("ButtonFile" + slot.to_upper()), func() -> void:
					menu.finish_menu_selection(false)
					score_slot = slot
					_score_rows = score_rows(slot)
					_set_tiles_visible(false)
				)
		Mode.COPY:
			if phase == Phase.SELECT:
				if _all_files_exist(): return true
				if not SaveManager.has_save_data(slot):
					_buzz(slot, "NO SAVED DATA EXISTS")
				else:
					selected_slot = slot
					phase = Phase.DESTINATION
					phase_timer = 0
					_zoom(slot, true)
					_set_message("COPY IT TO WHERE?")
					_sound(LibSM64.SOUND_MENU_CLICK_FILE_SELECT)
			elif phase == Phase.DESTINATION:
				if slot == selected_slot:
					phase = Phase.SELECT
					_zoom(slot, false)
					_set_message(_base_message())
					_sound(LibSM64.SOUND_MENU_CAMERA_BUZZ)
				elif SaveManager.has_save_data(slot):
					_pulse(slot)
					_set_message("SAVED DATA EXISTS", true)
					phase_timer = 0
				elif SaveManager.copy_file(selected_slot, slot):
					phase = Phase.COMPLETE
					_pulse(slot)
					phase_timer = 0
					menu.get_node("ButtonFile" + slot.to_upper()).refresh_save_visual()
					_files[slot] = SaveManager.load_file(slot)
					_set_message("COPYING COMPLETED")
					_sound(LibSM64.SOUND_MENU_STAR_SOUND)
				else:
					_buzz(slot, "COPY FAILED")
		Mode.ERASE:
			if phase == Phase.SELECT:
				if not SaveManager.has_save_data(slot):
					_buzz(slot, "NO SAVED DATA EXISTS")
				else:
					selected_slot = slot
					phase = Phase.PROMPT
					phase_timer = 0
					_zoom(slot, true)
					_set_message("SURE?")
					_sound(LibSM64.SOUND_MENU_CLICK_FILE_SELECT)
			elif phase == Phase.PROMPT and slot == selected_slot:
				confirm_erase(false)
	return true

func confirm_erase(yes: bool) -> void:
	if mode != Mode.ERASE or phase != Phase.PROMPT or phase_timer < 5 or menu._loading:
		return
	if yes:
		if not SaveManager.erase_save(selected_slot):
			_sound(LibSM64.SOUND_MENU_CAMERA_BUZZ)
			return
		phase = Phase.ERASED
		phase_timer = 0
		menu.get_node("ButtonFile" + selected_slot.to_upper()).refresh_save_visual()
		_files[selected_slot] = SaveManager.load_file(selected_slot)
		_set_message("MARIO " + selected_slot.to_upper() + " JUST ERASED")
		_sound(LibSM64.SOUND_MARIO_WAAAOOOW)
	else:
		phase = Phase.SELECT
		phase_timer = 0
		_zoom(selected_slot, false)
		_set_message(_base_message())
		_sound(LibSM64.SOUND_MENU_CLICK_FILE_SELECT)

func close_score() -> void:
	if score_slot.is_empty() or menu._loading: return
	_sound(LibSM64.SOUND_MENU_CAMERA_ZOOM_OUT)
	var slot := score_slot
	score_slot = ""
	_set_tiles_visible(true)
	menu.reverse_selection(func() -> void:
		menu.finish_menu_selection()
		menu.get_node("ButtonFile" + slot.to_upper()).transform = _homes[slot]
		phase_timer = 0
	)

func _zoom(slot: String, enlarge: bool) -> void:
	var node: Node3D = menu.get_node("ButtonFile" + slot.to_upper())
	var home: Transform3D = _homes[slot]
	_zooms[slot] = {"from": node.basis.get_scale().x / home.basis.get_scale().x, "to": 1.198 if enlarge else 1.0, "timer": 0}

func _buzz(slot: String, text: String) -> void:
	_sound(LibSM64.SOUND_MENU_CAMERA_BUZZ)
	_set_message(text, true)
	phase_timer = 0
	_pulse(slot)

func _pulse(slot: String) -> void:
	_zooms[slot] = {"from": 1.0, "to": 1.0, "timer": 0, "pulse": true}

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator >= 1.0 / 30.0:
		_accumulator -= 1.0 / 30.0
		_tick()

func _process(_delta: float) -> void:
	if not menu._loading and score_slot.is_empty() and _layout_size != menu.get_viewport().get_visible_rect().size:
		_layout_tiles()
	_view.queue_redraw()

func _tick() -> void:
	_base_alpha = mini(250, _base_alpha + 10)
	_cursor_click = maxi(0, _cursor_click - 1)
	if menu._loading:
		_base_alpha = 0
		_cursor_click = 4
		return
	phase_timer = mini(1000, phase_timer + 1)
	var stick := Input.get_vector("libsm64_mario_inputs_stick_left", "libsm64_mario_inputs_stick_right", "libsm64_mario_inputs_stick_up", "libsm64_mario_inputs_stick_down")
	for device in Input.get_connected_joypads():
		var raw := Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		if raw.length() > 0.2: stick = raw
	if not stick.is_zero_approx():
		var size := menu.get_viewport().get_visible_rect().size
		menu._pointer_position = (menu._pointer_position + stick * 10.0 * size.y / 240.0).clamp(Vector2.ZERO, size - Vector2.ONE)
	clamp_pointer()
	if not _next_message.is_empty():
		_fade = mini(250, _fade + 50)
		if _fade == 250:
			message = _next_message
			_next_message = ""
	elif _fade > 0:
		_fade = maxi(0, _fade - 50)
	if _temporary_message and phase_timer >= 31:
		_set_message(_base_message())
	if phase in [Phase.COMPLETE, Phase.ERASED] and phase_timer >= 31:
		phase = Phase.SELECT
		_zoom(selected_slot, false)
		_set_message(_base_message())
	for slot: String in _zooms.keys():
		var zoom: Dictionary = _zooms[slot]
		zoom.timer += 1
		var value := lerpf(zoom.from, zoom.to, minf(zoom.timer / 10.0, 1.0))
		if zoom.get("pulse", false):
			value = 1.0 + 0.05 * sin(minf(zoom.timer / 8.0, 1.0) * PI)
		var home: Transform3D = _homes[slot]
		menu.get_node("ButtonFile" + slot.to_upper()).basis = home.basis.scaled_local(Vector3.ONE * value)
		if zoom.timer >= (8 if zoom.get("pulse", false) else 10):
			_zooms.erase(slot)

func clamp_pointer() -> void:
	# Clamp to the full expanded viewport, not the centered 320px 4:3 canvas.
	var window := menu.get_viewport().get_visible_rect().size
	menu._pointer_position = menu._pointer_position.clamp(Vector2.ZERO, window - Vector2.ONE)

func handle_input(event: InputEvent) -> bool:
	clamp_pointer()
	if event.is_echo() or menu._loading or not event.is_pressed(): return false
	var mouse: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	var confirm: bool = mouse or event.is_action(menu.CONFIRM_ACTION)
	var back: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT) or event.is_action("libsm64_mario_inputs_button_b") or event.is_action("libsm64_menu_actions_start") or (event is InputEventKey and event.keycode == KEY_ENTER)
	if confirm or back:
		_cursor_click = 4
	if not score_slot.is_empty():
		if back: close_score()
		elif confirm:
			high_scores = not high_scores
			_score_rows = score_rows(score_slot)
			_sound(LibSM64.SOUND_MENU_CLICK_FILE_SELECT)
		return confirm or back
	if not confirm and not back: return false
	var point: Vector2 = _canvas().affine_inverse() * menu._pointer_position
	if mode == Mode.ERASE and phase == Phase.PROMPT:
		if YES_RECT.has_point(point):
			confirm_erase(true)
			return true
		if NO_RECT.has_point(point):
			confirm_erase(false)
			return true
	for action: String in _hit_rects:
		if _hit_rects[action].has_point(point):
			navigate(action)
			return true
	return false

func score_rows(slot: String) -> Array[Dictionary]:
	var data: Variant = SaveManager.load_file(slot)
	var rows: Array[Dictionary] = []
	if not data is Dictionary: return rows
	for course in range(1, 16):
		var stars: Array = data.get("course_stars", {}).get(course, [])
		var record := SaveManager.get_max_coin_score(course) if high_scores else {"score": clampi(int(data.get("course_coin_scores", {}).get(course, 0)), 0, 255), "slot": ""}
		rows.append({"name": COURSE_DATA.data.courses[course - 1].name, "stars": stars.filter(func(star): return int(star) >= 1 and int(star) <= 6).size(), "coin_star": stars.has(7), "coins": record.score, "owner": record.slot})
	return rows

func _text(text: String, at: Vector2, color := Color.WHITE, center := false, _font_size := 8) -> void:
	if center: at.x -= _font.width(text) * 0.5
	color.a *= _base_alpha / 255.0
	_font.draw(_view, text, at, "menu", color)

func _dialog(text: String, x: float, y: float, color := Color.WHITE) -> void:
	color.a *= _base_alpha / 255.0
	_font.draw(_view, text, Vector2(x, 240 - y - 16), "dialog", color)

func _hud(text: String, x: float, y: float, color := Color.WHITE) -> void:
	color.a *= _base_alpha / 255.0
	_font.draw(_view, text, Vector2(x, y), "hud", color)

func _draw_count(slot: String, x: float, y: float, color: Color) -> void:
	var data: Variant = _files[slot]
	if not data is Dictionary or data.get("empty", false):
		_hud("NEW", x, y, color)
		return
	var count := int(data.get("stars", 0))
	_hud("★", x, y, color)
	if count < 100:
		_hud("×", x + 16, y, color)
	_hud(str(count), x + (32 if count < 100 else 16), y, color)

func _draw() -> void:
	_view.draw_set_transform_matrix(_canvas())
	_hit_rects.clear()
	if menu._loading:
		_draw_cursor()
		return
	var base := Color.WHITE
	var color := Color(1, 1, 1, maxf(0, _base_alpha - _fade) / maxf(_base_alpha, 1))
	if not score_slot.is_empty():
		_draw_score()
		_draw_cursor()
		return
	if mode == Mode.ERASE and phase == Phase.PROMPT and message == "SURE?":
		_dialog("SURE?", 90, 190, color)
		var pointer: Vector2 = _canvas().affine_inverse() * menu._pointer_position
		var glow := (sin(Time.get_ticks_msec() / 1000.0 * 30.0 * PI / 8.0) * 50.0 + 205.0) / 255.0
		_dialog("YES", 146, 190, Color(glow, glow, glow, color.a) if YES_RECT.has_point(pointer) else Color(0.59, 0.59, 0.59, color.a))
		_dialog("NO", 188, 190, Color(glow, glow, glow, color.a) if NO_RECT.has_point(pointer) else Color(0.59, 0.59, 0.59, color.a))
	elif message in ["SELECT FILE", "CHECK FILE", "COPY FILE", "ERASE FILE", "SOUND SELECT"]:
		var x: float = {"SELECT FILE": 93, "CHECK FILE": 95, "COPY FILE": 104, "ERASE FILE": 98, "SOUND SELECT": 88}[message]
		_hud(message, x, 35, color)
	else:
		var x: float = {"COPY IT TO WHERE?": 109, "NO SAVED DATA EXISTS": 101, "COPYING COMPLETED": 110, "NO EMPTY FILE": 119, "SAVED DATA EXISTS": 110}.get(message, 100)
		_dialog(message, x, 190, color)
	if mode != Mode.SOUND:
		for index in 4:
			var slot: String = SLOTS[index]
			var x := (92 if index % 2 == 0 else 207) if mode == Mode.MAIN else (89 if index % 2 == 0 else 211)
			var y := (65 if index < 2 else 105) if mode == Mode.MAIN else (62 if index < 2 else 105)
			_text("MARIO " + slot.to_upper(), Vector2(x, y), base)
			_draw_count(slot, (92 if index % 2 == 0 else 209) if mode == Mode.MAIN else (90 if index % 2 == 0 else 211), (78 if index < 2 else 118) if mode == Mode.MAIN else (76 if index < 2 else 119), base)
	for index in _actions.size():
		var action: String = _actions[index]
		var label: String
		var x: float
		var y := 39.0 if mode == Mode.MAIN else 35.0
		if mode == Mode.MAIN:
			label = ["SCORE", "COPY", "ERASE", ["STEREO", "MONO", "HEADSET"][_sound_mode]][index]
			x = [52, 117, 177, 254 - _font.width(label, "dialog") * 0.5][index]
		elif mode == Mode.SOUND:
			label = ["STEREO", "MONO", "HEADSET"][index]
			x = 87 + 74 * index - _font.width(label, "dialog") * 0.5
			y = 87
		else:
			label = {"return": "RETURN", "score": "CHECK SCORE", "copy": "COPY FILE", "erase": "ERASE FILE"}[action]
			x = 44 if index == 0 else (128 if action == "score" else 135) if index == 1 else (231 if action == "erase" else 237)
		_dialog(label, x, y, Color(1, 1, 1, base.a) if mode != Mode.SOUND or index == _sound_mode else Color(0, 0, 0, base.a))
		var at := _screen(_navigation[index].get_node("FileInteraction").global_position)
		_hit_rects[action] = Rect2(at - Vector2(25, 21), Vector2(50, 42)).merge(Rect2(x, 240 - y - 16, _font.width(label, "dialog"), 16))
	_draw_cursor()

func _draw_cursor() -> void:
	var pointer: Vector2 = _canvas().affine_inverse() * menu._pointer_position
	_view.draw_texture_rect(_grab_hand if _cursor_click > 0 else _idle_hand, Rect2(pointer - Vector2(5, 7), Vector2(32, 32)), false)

func _draw_score() -> void:
	_view.draw_texture_rect(preload("res://assets/file_select/texures/main_menu_seg7.00818.rgba16.png"), Rect2(0, 0, 320, 240), false)
	_hud("MARIO", 25, 15)
	_hud(score_slot.to_upper(), 95, 15)
	_draw_count(score_slot, 124, 15, Color.WHITE)
	_text("HI SCORE" if high_scores else "MY SCORE", Vector2(231 if high_scores else 238, 24))
	for index in _score_rows.size():
		var row: Dictionary = _score_rows[index]
		var y := 35.0 + index * 12.0
		_text(str(index + 1) + " " + row.name, Vector2(26 if index < 9 else 23, y))
		_text("★".repeat(row.stars), Vector2(171, y))
		_text("$×", Vector2(231 if high_scores else 238, y))
		_text(str(row.coins), Vector2(247 if high_scores else 254, y))
		if high_scores:
			_text("----" if row.owner.is_empty() else "☺" + row.owner.to_upper(), Vector2(273, y))
		elif row.coin_star:
			_text("★", Vector2(283, y))
	var secret := 0
	var data: Dictionary = _files[score_slot]
	for course in data.get("course_stars", {}):
		if int(course) >= 16: secret += data.course_stars[course].size()
	_text("CASTLE SECRET STARS", Vector2(29, 215))
	_text("★×" + str(secret), Vector2(171, 215))

func _apply_sound_mode() -> void:
	if LibSM64.has_method("set_sound_mode"):
		LibSM64.call("set_sound_mode", [0, 3, 1][_sound_mode])
	else:
		# The current extension doesn't expose the native mixer mode. Keep
		# mono/stereo/headphone separation on the output bus instead.
		if _sound_effect == null:
			for index in AudioServer.get_bus_effect_count(0):
				var effect := AudioServer.get_bus_effect(0, index)
				if effect.resource_name == "FileSelectSoundMode":
					_sound_effect = effect as AudioEffectStereoEnhance
			if _sound_effect == null:
				_sound_effect = AudioEffectStereoEnhance.new()
				_sound_effect.resource_name = "FileSelectSoundMode"
				AudioServer.add_bus_effect(0, _sound_effect)
		_sound_effect.pan_pullout = [1.0, 0.0, 1.5][_sound_mode]

func _return_from_sound() -> void:
	_leave_mode(Mode.MAIN)

func _layout_tiles() -> void:
	_layout_size = menu.get_viewport().get_visible_rect().size
	_fit_background()
	# check_clicked_button's projection: native units / (52.4213 * depth).
	var projection := 160.0 / (52.4213 * 200.0)
	for index in 4:
		var slot: String = SLOTS[index]
		var tile: Node3D = menu.get_node("ButtonFile" + slot.to_upper())
		if _homes.has(slot): tile.transform = _homes[slot]
		var point := Vector2(160 + (-6400 if index % 2 == 0 else 1500) * projection, 120 - (2800 if index < 2 else 0) * projection)
		_place_tile(tile, point, 326 * 8 * projection)
		_homes[slot] = tile.transform
		if selected_slot == slot and phase in [Phase.DESTINATION, Phase.PROMPT]:
			tile.basis = tile.basis.scaled_local(Vector3.ONE * 1.198)
	for index in _actions.size():
		var point := Vector2(160 + (-6400 + 4266.6667 * index) * projection, 120 + 3500 * projection)
		if mode != Mode.MAIN:
			point = Vector2(160 + (-711 + 711 * index) * 160.0 / (52.4213 * 22.0), 120 + 388 * 160.0 / (52.4213 * 22.0))
		if mode == Mode.SOUND:
			point = Vector2(160 + (-533 + 533 * index) * 160.0 / (52.4213 * 22.0), 120)
		_place_tile(_navigation[index], point, 326 * 8 * projection)

func _place_tile(tile: Node3D, point: Vector2, width: float) -> void:
	var area: Area3D = tile.get_node("FileInteraction")
	var box: BoxShape3D = area.get_child(0).shape
	var current_width := absf((_screen(area.global_position + Vector3(box.size.x, 0, 0)) - _screen(area.global_position)).x)
	tile.scale *= width / current_width
	tile.global_position = menu._camera.project_position(_canvas() * point, 12.1)
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in tile.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.visible:
			var at: AABB = mesh.global_transform * mesh.mesh.get_aabb()
			bounds = bounds.merge(at) if found else at
			found = true
	box.size = bounds.size.max(Vector3(0.1, 0.1, 0.2))
	area.global_position = bounds.get_center()

func _fit_background() -> void:
	var background: Node3D = menu.get_node("ButtonWood")
	var bounds := _mesh_bounds(background)
	var camera: Camera3D = menu._camera
	var window := menu.get_viewport().get_visible_rect().size
	var span := camera.project_position(window, 1.0) - camera.project_position(Vector2.ZERO, 1.0)
	background.scale *= Vector3(absf(span.x) / bounds.size.x, absf(span.y) / bounds.size.y, 1)
	bounds = _mesh_bounds(background)
	background.global_position += camera.project_position(window * 0.5, 13.0) - bounds.get_center()

func _mesh_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.visible:
			var at: AABB = mesh.global_transform * mesh.mesh.get_aabb()
			bounds = bounds.merge(at) if found else at
			found = true
	return bounds
