extends CanvasLayer
## Persistent virtual controller and saved libsm64 bindings.

const TOUCHSCREEN = preload("res://assets/touchscreen_detection.gd")
const CONTROL = preload("res://assets/touch_control.gd")
const SETTINGS_VIEW = preload("res://assets/controls_settings_view.gd")
const DIALOG = preload("res://assets/sm64_dialog.gd")
const SAVE_PATH := "user://controls.cfg"
const ACTIONS := [
	["STICK LEFT", "libsm64_mario_inputs_stick_left"],
	["STICK RIGHT", "libsm64_mario_inputs_stick_right"],
	["STICK UP", "libsm64_mario_inputs_stick_up"],
	["STICK DOWN", "libsm64_mario_inputs_stick_down"],
	["A BUTTON", "libsm64_mario_inputs_button_a"],
	["B BUTTON", "libsm64_mario_inputs_button_b"],
	["Z TRIGGER", "libsm64_mario_inputs_button_z"],
	["L SPIN", "libsm64_mario_inputs_button_l"],
	["START", "libsm64_menu_actions_start"],
	["R TRIGGER", "libsm64_camera_actions_r"],
	["C LEFT", "libsm64_camera_actions_left"],
	["C RIGHT", "libsm64_camera_actions_right"],
	["C UP", "libsm64_camera_actions_up"],
	["C DOWN", "libsm64_camera_actions_down"],
]
const EXTRA_ROWS := ["TOUCH LAYOUT", "TOUCH BUTTONS", "TOUCH SCALE", "RESET TOUCH", "RPC LINE CYCLING", "RPC TITLE", "RPC STATUS", "RPC DETAILS", "RPC INTERVAL", "KIZZEY SETUP"]
const DEFAULT_POSITIONS := {
	"Stick": Vector2(0.14, 0.76), "A": Vector2(0.89, 0.75),
	"B": Vector2(0.77, 0.82), "Z": Vector2(0.71, 0.68),
	"L": Vector2(0.09, 0.39),
	"Start": Vector2(0.50, 0.91), "R": Vector2(0.91, 0.38),
	"C←": Vector2(0.78, 0.53), "C→": Vector2(0.90, 0.53),
	"C↑": Vector2(0.84, 0.45), "C↓": Vector2(0.84, 0.61),
}
const BUTTON_ACTIONS := {
	"A": "libsm64_mario_inputs_button_a", "B": "libsm64_mario_inputs_button_b",
	"Z": "libsm64_mario_inputs_button_z", "Start": "libsm64_menu_actions_start",
	"L": "libsm64_mario_inputs_button_l",
	"R": "libsm64_camera_actions_r", "C←": "libsm64_camera_actions_left",
	"C→": "libsm64_camera_actions_right", "C↑": "libsm64_camera_actions_up",
	"C↓": "libsm64_camera_actions_down",
}
const STICK_ACTIONS := ["libsm64_mario_inputs_stick_left", "libsm64_mario_inputs_stick_right", "libsm64_mario_inputs_stick_up", "libsm64_mario_inputs_stick_down"]

var _config := ConfigFile.new()
var _root: Control
var _pads: Dictionary = {}
var _positions: Dictionary = DEFAULT_POSITIONS.duplicate()
var _buttons_visible := true
var _touchscreen_available := false
var _touch_scale := 1.0
var _control_scales: Dictionary = {}
var _selected_pad := "Stick"
var _settings: Control
var _layout_bar: HBoxContainer
var _capture_action := ""
var _rpc_key_dialog: ConfirmationDialog
var _rpc_key_input: LineEdit
var _editing := false
var _menu
var _stick_value := Vector2.ZERO
var _button_states: Dictionary = {}
var _slot_bindings: Dictionary = {}
var _selected := 0
var _slot := 0
var _scroll := 0
var _nav_direction := Vector2i.ZERO
var _nav_delay := 0.0
var _spin_visible := false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and not _pads.is_empty():
		release_inputs()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 70
	_ensure_spin_action()
	_touchscreen_available = TOUCHSCREEN.is_available()
	_config.load(SAVE_PATH)
	for name in DEFAULT_POSITIONS:
		var stored: Variant = _config.get_value("touch", name, DEFAULT_POSITIONS[name])
		if stored is Vector2: _positions[name] = stored
	_buttons_visible = bool(_config.get_value("touch", "buttons_visible", true))
	_touch_scale = clampf(float(_config.get_value("touch", "scale", 1.0)), 0.5, 1.5)
	for name in DEFAULT_POSITIONS:
		_control_scales[name] = clampf(float(_config.get_value("touch_sizes", name, 1.0)), 0.5, 2.0)
	_load_bindings()
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	for name in DEFAULT_POSITIONS:
		var pad = CONTROL.new()
		pad.control_name = name
		pad.caption = name
		pad.is_stick = name == "Stick"
		pad.size = _base_pad_size(name) * _touch_scale * _control_scales[name]
		pad.visual_scale = _touch_scale * _control_scales[name]
		_root.add_child(pad)
		pad.value_changed.connect(_on_pad_value.bind(name))
		pad.placement_changed.connect(_on_placement_changed)
		pad.selected.connect(_select_pad)
		_pads[name] = pad
	_root.resized.connect(_place_pads)
	_place_pads()
	_build_settings()
	_update_pad_visibility()

func _ensure_spin_action() -> void:
	if InputMap.has_action(&"libsm64_mario_inputs_button_l"):
		return
	InputMap.add_action(&"libsm64_mario_inputs_button_l")
	var keyboard := InputEventKey.new()
	keyboard.keycode = KEY_L
	InputMap.action_add_event(&"libsm64_mario_inputs_button_l", keyboard)
	var gamepad := InputEventJoypadButton.new()
	gamepad.button_index = JOY_BUTTON_LEFT_SHOULDER
	InputMap.action_add_event(&"libsm64_mario_inputs_button_l", gamepad)

func _input(event: InputEvent) -> void:
	# Some desktop drivers only reveal touch capability after the first touch.
	# Device -1 is Godot's synthetic mouse-to-touch event, not physical hardware.
	if not _touchscreen_available and event is InputEventScreenTouch and event.pressed and event.device != -1:
		_touchscreen_available = true
		_update_pad_visibility()
	if _editing and event.is_pressed() and (event is InputEventKey and event.keycode == KEY_ESCAPE or event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B or event.is_action_pressed(&"libsm64_mario_inputs_button_b")):
		_finish_layout()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_rpc_key_dialog) and _rpc_key_dialog.visible: return
	if not _settings.visible or event.is_echo(): return
	if not _capture_action.is_empty():
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_capture_action = ""
		elif event is InputEventKey and event.pressed or event is InputEventJoypadButton and event.pressed or event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
			_set_selected_binding(event)
			_capture_action = ""
		else:
			return
		_settings.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	if not event.is_pressed(): return
	if event is InputEventKey and (event.keycode == KEY_R or event.keycode == KEY_ESCAPE) or event is InputEventJoypadButton and (event.button_index == JOY_BUTTON_RIGHT_SHOULDER or event.button_index == JOY_BUTTON_B) or event.is_action_pressed(&"libsm64_camera_actions_r") or event.is_action_pressed(&"libsm64_menu_actions_start") or event.is_action_pressed(&"libsm64_mario_inputs_button_b"):
		close_settings()
	elif event is InputEventKey and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE) or event.is_action_pressed(&"libsm64_mario_inputs_button_z"):
		_clear_selected_binding()
	elif event is InputEventKey and event.keycode == KEY_ENTER or event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"libsm64_mario_inputs_button_a"):
		_activate_selection()
	else:
		return
	get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	var save_manager := get_node_or_null("/root/SaveManager")
	var spin_available: bool = save_manager != null and save_manager.purple_switch_enabled()
	if spin_available != _spin_visible:
		_spin_visible = spin_available
		_update_pad_visibility()
	if is_instance_valid(_rpc_key_dialog) and _rpc_key_dialog.visible: return
	if not _settings.visible or not _capture_action.is_empty(): return
	var vertical := Input.get_action_raw_strength(&"libsm64_mario_inputs_stick_down") - Input.get_action_raw_strength(&"libsm64_mario_inputs_stick_up")
	vertical += Input.get_action_raw_strength(&"ui_down") - Input.get_action_raw_strength(&"ui_up")
	var horizontal := Input.get_action_raw_strength(&"libsm64_mario_inputs_stick_right") - Input.get_action_raw_strength(&"libsm64_mario_inputs_stick_left")
	horizontal += Input.get_action_raw_strength(&"ui_right") - Input.get_action_raw_strength(&"ui_left")
	for device in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_DOWN): vertical += 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_UP): vertical -= 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT): horizontal += 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_LEFT): horizontal -= 1.0
	var direction := Vector2i(0, 1 if vertical > 0.6 else (-1 if vertical < -0.6 else 0))
	if direction.y == 0: direction.x = 1 if horizontal > 0.6 else (-1 if horizontal < -0.6 else 0)
	if direction == Vector2i.ZERO:
		_nav_direction = direction
		_nav_delay = 0
	elif direction != _nav_direction:
		_nav_direction = direction
		_nav_delay = 0.30
		_navigate(direction)
	else:
		_nav_delay -= delta
		if _nav_delay <= 0:
			_nav_delay = 0.10
			_navigate(direction)

func _extra_row_count() -> int:
	return EXTRA_ROWS.size() if OS.get_name() == "Android" else EXTRA_ROWS.size() - 1

func _navigate(direction: Vector2i) -> void:
	if direction.y != 0:
		_selected = posmod(_selected + direction.y, ACTIONS.size() + _extra_row_count())
		if _selected < _scroll: _scroll = _selected
		if _selected > _scroll + 3: _scroll = _selected - 3
	elif _selected < ACTIONS.size():
		_slot = posmod(_slot + direction.x, 3)
	elif _selected == ACTIONS.size() + 1:
		_toggle_buttons()
	elif _selected == ACTIONS.size() + 2:
		_set_touch_scale(_touch_scale + direction.x * 0.1)
	elif _selected == ACTIONS.size() + 4:
		_toggle_rpc_cycling()
	elif _selected >= ACTIONS.size() + 5 and _selected <= ACTIONS.size() + 7:
		_toggle_rpc_line(_selected - ACTIONS.size() - 5)
	elif _selected == ACTIONS.size() + 8:
		_adjust_rpc_interval(direction.x)
	_settings.queue_redraw()

func _activate_selection() -> void:
	if _selected < ACTIONS.size():
		_capture_action = ACTIONS[_selected][1]
	elif _selected == ACTIONS.size():
		_begin_layout()
	elif _selected == ACTIONS.size() + 1:
		_toggle_buttons()
	elif _selected == ACTIONS.size() + 2:
		_set_touch_scale(_touch_scale + 0.1 if _touch_scale < 1.5 else 0.5)
	elif _selected == ACTIONS.size() + 3:
		_reset_positions()
	elif _selected == ACTIONS.size() + 4:
		_toggle_rpc_cycling()
	elif _selected >= ACTIONS.size() + 5 and _selected <= ACTIONS.size() + 7:
		_toggle_rpc_line(_selected - ACTIONS.size() - 5)
	elif _selected == ACTIONS.size() + 9:
		_open_kizzey_setup()
	_settings.queue_redraw()

func _toggle_rpc_cycling() -> void:
	var rpc := get_node_or_null("/root/DiscordRPCLoader")
	if rpc != null:
		rpc.set_line_cycling(not rpc.line_cycling)

func _toggle_rpc_line(index: int) -> void:
	var rpc := get_node_or_null("/root/DiscordRPCLoader")
	if rpc != null: rpc.set_cycle_line(index, not rpc.cycle_lines[index])

static func rpc_interval_step(holding_l: bool, dpad: bool, stick: bool) -> float:
	return (1.0 if dpad and stick else 0.5) if holding_l else 0.05

func _adjust_rpc_interval(direction: int) -> void:
	var rpc := get_node_or_null("/root/DiscordRPCLoader")
	if rpc == null: return
	var dpad := false
	var stick := _stick_value.x * direction > 0.6
	var holding_l := Input.is_action_pressed(&"libsm64_mario_inputs_button_l")
	for device in Input.get_connected_joypads():
		dpad = dpad or Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT if direction > 0 else JOY_BUTTON_DPAD_LEFT)
		stick = stick or Input.get_joy_axis(device, JOY_AXIS_LEFT_X) * direction > 0.6
		holding_l = holding_l or Input.is_joy_button_pressed(device, JOY_BUTTON_LEFT_SHOULDER)
	rpc.set_cycle_interval(rpc.cycle_interval + direction * rpc_interval_step(holding_l, dpad, stick))

func _open_kizzey_setup() -> void:
	if not is_instance_valid(_rpc_key_dialog):
		_rpc_key_dialog = ConfirmationDialog.new()
		_rpc_key_dialog.title = "Kizzey Android presence"
		_rpc_key_dialog.min_size = Vector2i(360, 180)
		_rpc_key_dialog.dialog_autowrap = true
		_rpc_key_dialog.dialog_text = "Requires the approved Kizzey game bridge build. Enable Automation in Kizzey and paste its key here. Leave blank to disconnect."
		_root.add_child(_rpc_key_dialog)
		_rpc_key_input = LineEdit.new()
		_rpc_key_input.secret = true
		_rpc_key_input.placeholder_text = "Kizzey automation key"
		_rpc_key_input.virtual_keyboard_enabled = true
		_rpc_key_dialog.add_child(_rpc_key_input)
		_rpc_key_dialog.register_text_enter(_rpc_key_input)
		_rpc_key_dialog.confirmed.connect(func():
			var rpc := get_node_or_null("/root/DiscordRPCLoader")
			if rpc != null: rpc.set_kizzey_key(_rpc_key_input.text)
			_rpc_key_input.clear()
			_settings.queue_redraw())
		_rpc_key_dialog.canceled.connect(func(): _rpc_key_input.clear())
	_rpc_key_input.clear()
	_rpc_key_dialog.popup_centered()
	_rpc_key_input.grab_focus()

func _clear_selected_binding() -> void:
	if _selected >= ACTIONS.size(): return
	var action: String = ACTIONS[_selected][1]
	_ensure_slots()
	_slot_bindings[action][_slot] = null
	_apply_slots(action)
	_save_slots(action)
	_settings.queue_redraw()

func _base_pad_size(name: String) -> Vector2:
	if name == "Stick": return Vector2(116, 116)
	if name == "Start": return Vector2(68, 46)
	return Vector2(54, 54)

func _update_pad_visibility() -> void:
	for name in _pads:
		_pads[name].visible = (_touchscreen_available or _editing) and (name != "L" or _spin_visible or _settings.visible or _editing) and \
			(_buttons_visible or _settings.visible or _editing or name in ["Stick", "Start", "R"])

func _toggle_buttons() -> void:
	_buttons_visible = not _buttons_visible
	_config.set_value("touch", "buttons_visible", _buttons_visible)
	_config.save(SAVE_PATH)
	_update_pad_visibility()
	_settings.queue_redraw()

func _set_touch_scale(value: float) -> void:
	_touch_scale = clampf(roundf(value * 10.0) / 10.0, 0.5, 1.5)
	for name in _pads:
		var pad = _pads[name]
		pad.size = _base_pad_size(name) * _touch_scale * _control_scales[name]
		pad.visual_scale = _touch_scale * _control_scales[name]
		pad.queue_redraw()
	_place_pads()
	_config.set_value("touch", "scale", _touch_scale)
	_config.save(SAVE_PATH)
	_settings.queue_redraw()

func _place_pads() -> void:
	if _root == null: return
	for name in _pads:
		var pad: Control = _pads[name]
		var margin: Vector2 = pad.size * 0.5
		var center: Vector2 = (_positions[name] * _root.size).clamp(margin, _root.size - margin)
		pad.position = center - pad.size * 0.5

func _on_placement_changed(name: String, center: Vector2, finished: bool) -> void:
	if not _editing or _root.size.x <= 0 or _root.size.y <= 0: return
	var margin: Vector2 = _pads[name].size * 0.5
	center = center.clamp(margin, _root.size - margin)
	_positions[name] = center / _root.size
	_place_pads()
	if finished:
		_config.set_value("touch", name, _positions[name])
		_config.save(SAVE_PATH)

func _on_pad_value(value: Vector2, name: String) -> void:
	if _editing or get_tree().paused and (not is_instance_valid(_menu) or not _menu.pause_menu_open) and get_tree().get_nodes_in_group("sm64_dialog").is_empty():
		return
	if name == "Stick":
		_stick_value = value
		var strengths := [maxf(-value.x, 0), maxf(value.x, 0), maxf(-value.y, 0), maxf(value.y, 0)]
		for i in 4: _set_action(STICK_ACTIONS[i], strengths[i])
		return
	if name == "R" and value.x > 0 and is_instance_valid(_menu) and _menu.pause_menu_open:
		if _settings.visible: close_settings()
		else: open_settings(_menu)
		return
	_set_button_action(BUTTON_ACTIONS[name], value.x > 0)

func _set_action(action: String, strength: float) -> void:
	if strength > 0.04: Input.action_press(action, strength)
	else: Input.action_release(action)

func _set_button_action(action: String, pressed: bool) -> void:
	if _button_states.get(action, false) == pressed: return
	_button_states[action] = pressed
	if pressed: Input.action_press(action)
	else: Input.action_release(action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)

func release_inputs() -> void:
	for pad in _pads.values():
		pad.reset_input()
	for action in STICK_ACTIONS: Input.action_release(action)
	for action in BUTTON_ACTIONS.values():
		_set_button_action(action, false)
		Input.action_release(action)
	_button_states.clear()
	_stick_value = Vector2.ZERO

func set_pause_menu(menu) -> void:
	_menu = menu

func is_configuring() -> bool:
	return _settings.visible or _editing or not _capture_action.is_empty()

func open_settings(menu) -> void:
	if not is_instance_valid(menu) or not menu.pause_menu_open: return
	_menu = menu
	release_inputs()
	_capture_action = ""
	_editing = false
	_set_pad_editing(false)
	_layout_bar.hide()
	_ensure_slots()
	_selected = 0
	_slot = 0
	_scroll = 0
	_nav_direction = Vector2i.ZERO
	_settings.show()
	_update_pad_visibility()
	if _menu.has_method("set_controls_open"):
		_menu.set_controls_open(true)
	_settings.queue_redraw()

func close_settings() -> void:
	_capture_action = ""
	_editing = false
	_set_pad_editing(false)
	_settings.hide()
	_layout_bar.hide()
	_update_pad_visibility()
	if is_instance_valid(_menu) and _menu.has_method("set_controls_open"):
		_menu.set_controls_open(false)
	release_inputs()

func _build_settings() -> void:
	_settings = SETTINGS_VIEW.new()
	_settings.manager = self
	_settings.process_mode = Node.PROCESS_MODE_ALWAYS
	_root.add_child(_settings)
	_settings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings.hide()
	_layout_bar = HBoxContainer.new()
	_layout_bar.scale = Vector2(1.5, 1.5)
	_layout_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_layout_bar.position = Vector2(8, 8)
	_root.add_child(_layout_bar)
	var hint := Label.new()
	hint.text = "Drag or tap a control"
	_layout_bar.add_child(hint)
	_add_button(_layout_bar, "−", func(): _scale_selected_pad(-0.1))
	_add_button(_layout_bar, "+", func(): _scale_selected_pad(0.1))
	_add_button(_layout_bar, "Reset", _reset_positions)
	_add_button(_layout_bar, "Done", _finish_layout)
	_layout_bar.hide()

func _add_button(parent: Control, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)

func has_saved_bindings(action: String) -> bool:
	return _config.has_section_key("slots", action)

func _ensure_slots() -> void:
	for entry in ACTIONS:
		var action: String = entry[1]
		if _slot_bindings.has(action): continue
		var slots: Array = [null, null, null]
		if InputMap.has_action(action):
			var index := 0
			for event in InputMap.action_get_events(action):
				if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
					slots[index] = event.duplicate()
					index += 1
					if index == 3: break
		_slot_bindings[action] = slots

func _set_selected_binding(event: InputEvent) -> void:
	_ensure_slots()
	var copy: InputEvent = event.duplicate()
	if copy is InputEventKey:
		copy.physical_keycode = 0
		copy.unicode = 0
		copy.pressed = false
	if copy is InputEventJoypadButton: copy.pressed = false
	if copy is InputEventJoypadMotion: copy.axis_value = signf(copy.axis_value)
	_slot_bindings[_capture_action][_slot] = copy
	_apply_slots(_capture_action)
	_save_slots(_capture_action)

func _apply_slots(action: String) -> void:
	if not InputMap.has_action(action): InputMap.add_action(action)
	for old in InputMap.action_get_events(action):
		if old is InputEventKey or old is InputEventJoypadButton or old is InputEventJoypadMotion:
			InputMap.action_erase_event(action, old)
	for event in _slot_bindings[action]:
		if event is InputEvent: InputMap.action_add_event(action, event)

func _save_slots(action: String) -> void:
	var encoded: Array[String] = []
	for event in _slot_bindings[action]:
		encoded.append(var_to_str(event) if event is InputEvent else "")
	_config.set_value("slots", action, encoded)
	for kind in ["key", "pad"]:
		if _config.has_section_key("bindings", action + "/" + kind):
			_config.erase_section_key("bindings", action + "/" + kind)
	_config.save(SAVE_PATH)

func _load_bindings() -> void:
	for entry in ACTIONS:
		var action: String = entry[1]
		if has_saved_bindings(action):
			var stored: Array = _config.get_value("slots", action, [])
			var slots: Array = [null, null, null]
			for i in mini(3, stored.size()):
				if stored[i] is String and not stored[i].is_empty():
					var event: Variant = str_to_var(stored[i])
					if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
						slots[i] = event
			_slot_bindings[action] = slots
			_apply_slots(action)
			continue
		for kind in ["key", "pad"]:
			var encoded: String = _config.get_value("bindings", action + "/" + kind, "")
			if encoded.is_empty(): continue
			var legacy: Variant = str_to_var(encoded)
			if legacy is InputEventKey or legacy is InputEventJoypadButton or legacy is InputEventJoypadMotion:
				if not InputMap.has_action(action): InputMap.add_action(action)
				for old in InputMap.action_get_events(action):
					if kind == "key" and old is InputEventKey or kind == "pad" and (old is InputEventJoypadButton or old is InputEventJoypadMotion):
						InputMap.action_erase_event(action, old)
				InputMap.action_add_event(action, legacy)

func _slot_text(action: String, index: int) -> String:
	var event: Variant = _slot_bindings[action][index]
	if event == null: return "UNBOUND"
	if event is InputEventKey:
		return event.as_text_keycode().to_upper().substr(0, 8)
	if event is InputEventJoypadButton:
		var names := {JOY_BUTTON_A: "PAD A", JOY_BUTTON_B: "PAD B", JOY_BUTTON_X: "PAD X", JOY_BUTTON_Y: "PAD Y", JOY_BUTTON_START: "START", JOY_BUTTON_LEFT_SHOULDER: "PAD L", JOY_BUTTON_RIGHT_SHOULDER: "PAD R"}
		return names.get(event.button_index, "PAD " + str(event.button_index))
	if event is InputEventJoypadMotion:
		return "AX" + str(event.axis) + ("+" if event.axis_value > 0 else "-")
	return "UNBOUND"

func _sm_text(view: Control, center: Vector2, message: String, tint: Color) -> void:
	var glyphs = DIALOG.encode_buttons(message)
	var width := 0.0
	for character in glyphs:
		var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
		width += float(glyph.advance)
	var x := center.x - width * 0.5
	for character in glyphs:
		var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
		if glyph.has("rect"):
			var r: Array = glyph.rect
			var rect := Rect2(x, center.y, r[2], r[3])
			var region := DIALOG.font_region(Rect2(r[0], r[1], r[2], r[3]))
			view.draw_texture_rect_region(DIALOG.FONT, Rect2(rect.position + Vector2.ONE, rect.size), region, Color(0, 0, 0, tint.a))
			view.draw_texture_rect_region(DIALOG.FONT, rect, region, tint)
		x += float(glyph.advance)

func draw_settings(view: Control) -> void:
	if not _settings.visible: return
	_ensure_slots()
	var screen := view.get_viewport_rect().size
	view.draw_rect(Rect2(Vector2.ZERO, screen), Color(0, 0, 0, 0.62))
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	view.draw_set_transform((screen - Vector2(320, 240) * factor) * 0.5, 0, Vector2.ONE * factor)
	_sm_text(view, Vector2(160, 38), "CONTROLS", Color.WHITE)
	var total := ACTIONS.size() + _extra_row_count()
	for visible_index in 4:
		var index := _scroll + visible_index
		if index >= total: break
		var y := 83.0 + visible_index * 32.0
		var selected := index == _selected
		var tint := Color(1, 0.20, 0.20) if selected else Color.WHITE
		var label: String = ACTIONS[index][0] if index < ACTIONS.size() else EXTRA_ROWS[index - ACTIONS.size()]
		_sm_text(view, Vector2(160, y), label, tint)
		if index < ACTIONS.size():
			var action: String = ACTIONS[index][1]
			for slot_index in 3:
				var value := "PRESS KEY" if selected and slot_index == _slot and not _capture_action.is_empty() else _slot_text(action, slot_index)
				_sm_text(view, Vector2(112 + slot_index * 48, y + 13), value, Color(1, 0.20, 0.20) if selected and slot_index == _slot else Color.WHITE)
		elif index == ACTIONS.size() + 1:
			_sm_text(view, Vector2(160, y + 13), "SHOWN" if _buttons_visible else "HIDDEN", tint)
		elif index == ACTIONS.size() + 2:
			_sm_text(view, Vector2(160, y + 13), str(roundi(_touch_scale * 100.0)) + "%", tint)
		elif index == ACTIONS.size() + 4:
			var rpc := get_node_or_null("/root/DiscordRPCLoader")
			_sm_text(view, Vector2(160, y + 13), "ON" if rpc == null or rpc.line_cycling else "OFF", tint)
		elif index >= ACTIONS.size() + 5 and index <= ACTIONS.size() + 7:
			var rpc := get_node_or_null("/root/DiscordRPCLoader")
			_sm_text(view, Vector2(160, y + 13), "ON" if rpc == null or rpc.cycle_lines[index - ACTIONS.size() - 5] else "OFF", tint)
		elif index == ACTIONS.size() + 8:
			var rpc := get_node_or_null("/root/DiscordRPCLoader")
			_sm_text(view, Vector2(160, y + 13), "%.2f SEC" % (rpc.cycle_interval if rpc != null else 15.0), tint)
		elif index == ACTIONS.size() + 9:
			var rpc := get_node_or_null("/root/DiscordRPCLoader")
			_sm_text(view, Vector2(160, y + 13), "KEY SAVED" if rpc != null and rpc.has_kizzey_key() else "SET KEY", tint)
	view.draw_rect(Rect2(272, 82, 8, 126), Color(0.45, 0.45, 0.45))
	var thumb_y := 82.0 + 62.0 * float(_scroll) / float(maxi(1, total - 4))
	view.draw_rect(Rect2(272, thumb_y, 8, 64), Color.WHITE)
	var hint := "A BIND  Z CLEAR  B BACK"
	if _selected == ACTIONS.size() + 8: hint = "LEFT/RIGHT ADJUST  L FASTER"
	elif _selected == ACTIONS.size() + 9: hint = "A SETUP  B BACK"
	elif _selected >= ACTIONS.size() + 4: hint = "A TOGGLE  B BACK"
	_sm_text(view, Vector2(160, 219), hint, Color.WHITE)

func _begin_layout() -> void:
	_settings.hide()
	_layout_bar.show()
	_editing = true
	release_inputs()
	_set_pad_editing(true)
	_select_pad(_selected_pad)
	_update_pad_visibility()

func _finish_layout() -> void:
	_editing = false
	_set_pad_editing(false)
	_layout_bar.hide()
	_settings.show()
	_update_pad_visibility()

func _set_pad_editing(editing: bool) -> void:
	for pad in _pads.values():
		if bool(pad.get("editing")) == editing:
			continue
		pad.set("editing", editing)
		pad.set("is_selected", editing and pad.control_name == _selected_pad)
		pad.call("reset_input")
		pad.queue_redraw()

func _select_pad(name: String) -> void:
	_selected_pad = name
	for pad in _pads.values():
		pad.is_selected = _editing and pad.control_name == name
		pad.queue_redraw()

func _scale_selected_pad(change: float) -> void:
	if not _editing or not _pads.has(_selected_pad):
		return
	_control_scales[_selected_pad] = clampf(roundf((float(_control_scales[_selected_pad]) + change) * 10.0) / 10.0, 0.5, 2.0)
	var pad: Control = _pads[_selected_pad]
	pad.size = _base_pad_size(_selected_pad) * _touch_scale * _control_scales[_selected_pad]
	pad.visual_scale = _touch_scale * _control_scales[_selected_pad]
	pad.queue_redraw()
	_place_pads()
	_config.set_value("touch_sizes", _selected_pad, _control_scales[_selected_pad])
	_config.save(SAVE_PATH)

func _reset_positions() -> void:
	_positions = DEFAULT_POSITIONS.duplicate()
	for name in DEFAULT_POSITIONS:
		_control_scales[name] = 1.0
		_config.set_value("touch_sizes", name, 1.0)
		var pad: Control = _pads[name]
		pad.size = _base_pad_size(name) * _touch_scale
		pad.visual_scale = _touch_scale
		pad.queue_redraw()
	_place_pads()
	for name in _positions: _config.set_value("touch", name, _positions[name])
	_config.save(SAVE_PATH)
