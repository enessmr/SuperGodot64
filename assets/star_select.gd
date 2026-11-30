extends Node3D
## US SM64 act selector, drawn directly at the main viewport resolution.
const StarModel = preload("res://assets/star_select/star_model.gd")
const NATIVE_DATA = preload("res://assets/star_select/native_data.json")
const MENU_FONT = preload("res://assets/star_select/menu.fnt")
const STEP := 1.0 / 30.0
const FADE_FRAMES := 16

@export_file("*.tscn", "*.scn") var level_path := ""
## Save ID for the 100-coin badge; zero disables it. Authored mission IDs take priority.
@export var coin_star_id := 7
@export_group("Menu Actions", "menu_actions_")
@export var menu_actions_left := &"libsm64_mario_inputs_stick_left"
@export var menu_actions_right := &"libsm64_mario_inputs_stick_right"
@export var menu_actions_confirm: Array[StringName] = [&"libsm64_mario_inputs_button_a", &"libsm64_mario_inputs_button_b", &"ui_accept", &"libsm64_menu_actions_start"]

var _libsm64_was_init := false
var course_number := 1
var _save_slot := "a"
var _stars: Array[Node3D] = []
var _coin_star: Node3D
var _star_ids: Array[int] = []
var _star_names: Array[String] = []
var _collected: Array[bool] = []
var _selectable: Array[int] = []
var _visible_count := 0
var _initial_index := 0
var _selected_index := 0
var _loading := false
var _ready_for_input := false
var _accumulator := 0.0
var _frame := 0
var _exit_frame := 0
var _hold_index := 0
var _hold_timer := 0
var _confirm_queued := false
var _target_scene: PackedScene
var _load_path := ""
var _confirm_was_pressed := false

func _ready() -> void:
	_save_slot = SaveManager.active_slot
	get_viewport().size_changed.connect(_update_layout)
	_update_layout()
	if LibSM64Global.rom.is_empty():
		if not SaveManager.has_cached_rom() or not LibSM64Global.load_rom_file(SaveManager.get_rom_path()):
			push_warning("Star select is running without LibSM64 audio/runtime initialization.")
		else:
			_libsm64_was_init = LibSM64Global.init()
	else:
		_libsm64_was_init = LibSM64Global.init()
	_configure_course()
	CustomGlobals.prepare_scene(level_path if not level_path.is_empty() else String(CustomGlobals.scene))
	if _libsm64_was_init:
		%LibSM64AudioStreamPlayer.play()

# These are layout coordinates, never an offscreen rendering resolution.
func _update_layout(viewport_size := Vector2.ZERO) -> void:
	if viewport_size == Vector2.ZERO:
		viewport_size = get_viewport().get_visible_rect().size
	var layout_size := Vector2(320, 240)
	var factor := minf(viewport_size.x / layout_size.x, viewport_size.y / layout_size.y)
	var offset := (viewport_size - layout_size * factor) * 0.5
	%Presentation.transform = Transform2D(0, Vector2.ONE * factor, 0, offset)
	# Match the vertical projection to the UI even in a portrait window.
	$Camera3D.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(45.0) * 0.5) * viewport_size.y / maxf(layout_size.y * factor, 1.0)))

func _configure_course() -> void:
	course_number = maxi(1, int(CustomGlobals.course_number))
	var count := clampi(int(CustomGlobals.star_amount) if CustomGlobals.star_amount != null else 6, 1, 6)
	var native: Dictionary = NATIVE_DATA.data.courses[clampi(course_number - 1, 0, 14)]
	# BOB's demo entry may export only implemented gameplay missions, but the
	# selector must still show all six native act IDs.
	if course_number == 1:
		count = 6
	%CourseLabel.text = String(CustomGlobals.course_name).to_upper() if not String(CustomGlobals.course_name).is_empty() else native.name
	_center_label(%CourseLabel, 160, 191)
	%CourseNumber.text = str(course_number)
	%CourseNumber.position = Vector2(152 if course_number < 10 else 143, 158)
	_star_ids.clear()
	_star_names.clear()
	_collected.clear()
	for index in count:
		var id := index + 1 if course_number == 1 else (int(CustomGlobals.star_ids[index]) if CustomGlobals.star_ids is Array and index < CustomGlobals.star_ids.size() else index + 1)
		_star_ids.append(id)
		var title := String(CustomGlobals.star_names[index]) if CustomGlobals.star_names is Array and index < CustomGlobals.star_names.size() else String(native.acts[index])
		_star_names.append(title.to_upper())
		_collected.append(SaveManager.is_star_collected(_save_slot, course_number, id))
	if course_number == 1 and SaveManager.purple_switch_enabled():
		_star_ids.append(8)
		_star_names.append("PURPLE COINS ON THE BATTLEFIELD")
		_collected.append(SaveManager.is_star_collected(_save_slot, course_number, 8))
	_compute_progress()
	_build_stars()
	_update_hover()
	var score := SaveManager.get_course_coin_score(_save_slot, course_number)
	%MyScore.visible = score > 0
	%CoinScore.visible = score > 0
	%CoinIcon.visible = score > 0
	%CoinMultiply.visible = score > 0
	%CoinScore.text = str(score)

func _compute_progress() -> void:
	_selectable.clear()
	# Keep the course's missions visible. Native progress rules control the
	# standard acts; the unlocked Purple Coin mission is always selectable.
	_visible_count = _collected.size()
	_initial_index = _collected.find(false)
	if _initial_index < 0:
		_initial_index = _collected.size() - 1
	for index in _visible_count:
		var purple_mission_unlocked := SaveManager.purple_switch_enabled() and (
			(course_number == 1 and _star_ids[index] == 8)
			or (course_number == 21 and _star_ids[index] == 2)
		)
		if _collected[index] or index == _initial_index or purple_mission_unlocked:
			_selectable.append(index)
	_selected_index = _initial_index

func _build_stars() -> void:
	for star in _stars:
		star.free()
	_stars.clear()
	for child in %StarNumbers.get_children():
		child.free()
	if is_instance_valid(_coin_star):
		_coin_star.free()
	for index in _visible_count:
		var star := StarModel.new()
		star.collected = _collected[index]
		star.star_id = _star_ids[index]
		star.star_name = _star_names[index]
		# spawn_object_abs_with_rot uses these exact coordinates in star_select.c.
		star.position = Vector3((_visible_count - 1) * -75 + index * 152, 248, -300) * 0.01
		%Stars.add_child(star)
		_stars.append(star)
		var number := Label.new()
		number.add_theme_font_override("font", MENU_FONT)
		number.add_theme_font_size_override("font_size", 8)
		number.add_theme_color_override("font_color", Color.BLACK)
		number.text = str(index + 1)
		number.position = Vector2(122 - (_visible_count - 1) * 17 + (index + 1) * 34, 38)
		%StarNumbers.add_child(number)
	if coin_star_id > 0 and not _star_ids.has(coin_star_id) and SaveManager.is_star_collected(_save_slot, course_number, coin_star_id):
		_coin_star = StarModel.new()
		_coin_star.collected = true
		_coin_star.coin_star = true
		_coin_star.selector_size = 0.8
		_coin_star.scale = Vector3.ONE * 0.8
		_coin_star.position = Vector3(370, 24, -300) * 0.01
		%Stars.add_child(_coin_star)

func _center_label(label: Label, center: int, y: int) -> void:
	# get_str_x_pos_from_center truncates the half-width before subtracting.
	var width := 0
	for character in label.text:
		width += int(NATIVE_DATA.data.character_widths.get(character, 6))
	label.position = Vector2(center - int(width / 2.0), y)

func _update_hover() -> void:
	for index in _stars.size():
		_stars[index].selected = index == _selected_index
	%StarLabel.text = _star_names[_selected_index]
	_center_label(%StarLabel, 163, 81)

func _move_selection(direction: int) -> void:
	if _loading or _selectable.is_empty():
		return
	var index := _selectable.find(_selected_index)
	var next := clampi(index + direction, 0, _selectable.size() - 1)
	if next == index:
		return
	_selected_index = _selectable[next]
	_update_hover()
	if _libsm64_was_init:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CHANGE_SELECT)

func _input(event: InputEvent) -> void:
	if not _ready_for_input or _loading or event.is_echo():
		return
	for action in menu_actions_confirm:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			_confirm_queued = true

func _process(delta: float) -> void:
	if not _libsm64_was_init:
		return
	var confirm_pressed := false
	for action in menu_actions_confirm:
		if InputMap.has_action(action) and Input.is_action_pressed(action):
			confirm_pressed = true
			break
	if _ready_for_input and confirm_pressed and not _confirm_was_pressed:
		_confirm_queued = true
	_confirm_was_pressed = confirm_pressed
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		_tick_menu()

func _tick_menu() -> void:
	_frame += 1
	if _loading:
		if _target_scene == null:
			if CustomGlobals.scene_loader.failed(_load_path):
				push_error("Star select: unable to load course " + _load_path)
				_loading = false
				_update_hover()
				return
			_target_scene = CustomGlobals.scene_loader.loaded(_load_path)
			if _target_scene == null: return
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND_LETS_A_GO)
			LibSM64.fadeout_background_music(LibSM64.SEQ_MENU_STAR_SELECT, 190.0 / 60.0)
		_exit_frame += 1
		%Fade.color.a = minf(1.0, float(_exit_frame) / FADE_FRAMES)
		if _exit_frame == FADE_FRAMES:
			CustomGlobals.pending_reveal = {"shape": "color", "ticks": 26, "color": Color.WHITE}
			get_tree().change_scene_to_packed(_target_scene)
		return
	%Fade.color.a = maxf(0.0, 1.0 - float(_frame) / FADE_FRAMES)
	if _frame < FADE_FRAMES:
		_confirm_queued = false
		return
	if _frame == FADE_FRAMES:
		%Stars.show()
		%StarNumbers.show()
		%StarLabel.show()
		LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_MENU_STAR_SELECT)
	_ready_for_input = _frame > FADE_FRAMES + 10
	if _ready_for_input and _confirm_queued:
		_confirm_queued = false
		_enter_level()
		if _loading:
			return
	_confirm_queued = false
	var axis := Input.get_action_raw_strength(menu_actions_right) - Input.get_action_raw_strength(menu_actions_left)
	_tick_scroll(2 if axis > 60.0 / 80.0 else (1 if axis < -60.0 / 80.0 else 0))
	for star in _stars:
		star.tick()
	if is_instance_valid(_coin_star):
		_coin_star.tick()

func _tick_scroll(index: int) -> void:
	# handle_menu_scrolling: first press, 10-frame delay, then every third frame.
	var edges := (index ^ _hold_index) & index
	if edges == 2:
		_move_selection(1)
	elif edges == 1:
		_move_selection(-1)
	if _hold_timer == 10:
		_hold_timer = 8
		_hold_index = 0
	else:
		_hold_timer += 1
		_hold_index = index
	if index == 0:
		_hold_timer = 0

func _enter_level() -> void:
	if _loading or not _ready_for_input:
		return
	var path := level_path if not level_path.is_empty() else String(CustomGlobals.scene)
	if path.is_empty() or CustomGlobals.prepare_scene(path) != OK:
		push_error("Star select: unable to load course " + path)
		return
	_load_path = path
	_target_scene = null
	_loading = true
	%StarLabel.text = "LOADING..."
	_center_label(%StarLabel, 163, 81)
	# Native sLoadedActNum is capped at the first uncompleted mission.
	CustomGlobals.selected_star_id = _star_ids[_selected_index]
