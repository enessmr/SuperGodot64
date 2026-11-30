extends Control
## One mouse or finger operated virtual N64 control. The parent owns its placement.

signal value_changed(value: Vector2)
signal placement_changed(control_name: String, center: Vector2, finished: bool)
signal selected(control_name: String)

var control_name := ""
var caption := ""
var is_stick := false
var editing := false
var is_selected := false
var visual_scale := 1.0
var _finger := -2
var _mouse_down := false
var _value := Vector2.ZERO
var _drag_offset := Vector2.ZERO
var _last_touch_ms := -10000
const OCTAGON_APOTHEM := 0.9238795325

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.46
	var tint := Color(0.23, 0.55, 0.95, 0.58) if is_stick else Color(0.12, 0.13, 0.19, 0.68)
	if caption == "A": tint = Color(0.9, 0.17, 0.16, 0.72)
	if caption == "B": tint = Color(0.19, 0.37, 0.94, 0.72)
	if caption == "Z": tint = Color(0.45, 0.45, 0.50, 0.72)
	if caption.begins_with("C"): tint = Color(0.91, 0.72, 0.14, 0.72)
	if editing: tint = tint.lightened(0.23 if is_selected else 0.12)
	var outline_color := Color.YELLOW if editing and is_selected else Color.WHITE * Color(1, 1, 1, 0.65)
	if is_stick:
		var corners := PackedVector2Array()
		for i in 8:
			corners.append(center + Vector2.RIGHT.rotated(float(i) * PI / 4.0) * radius)
		draw_colored_polygon(corners, tint)
		corners.append(corners[0])
		draw_polyline(corners, outline_color, 3.0 * visual_scale if editing and is_selected else 2.0 * visual_scale, true)
	else:
		draw_circle(center, radius, tint)
		draw_arc(center, radius, 0, TAU, 48, outline_color, 3.0 * visual_scale if editing and is_selected else 2.0 * visual_scale)
	if is_stick:
		draw_circle(center + _value * radius * 0.58, radius * 0.40, Color(0.79, 0.89, 1.0, 0.9))
	else:
		var font := ThemeDB.fallback_font
		var font_size := maxi(8, roundi((17 if caption.length() < 3 else 11) * visual_scale))
		var text_size := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, center + Vector2(-text_size.x * 0.5, text_size.y * 0.36), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_last_touch_ms = Time.get_ticks_msec()
		if event.pressed and _finger == -2:
			_finger = event.index
			if editing:
				selected.emit(control_name)
				_drag_offset = event.position - size * 0.5
			_update_at(event.position, false)
			accept_event()
		elif not event.pressed and event.index == _finger:
			_finger = -2
			_finish()
			accept_event()
	elif event is InputEventScreenDrag and event.index == _finger:
		_last_touch_ms = Time.get_ticks_msec()
		_update_at(event.position, false)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _finger != -2 or Time.get_ticks_msec() - _last_touch_ms < 180:
			accept_event()
			return
		_mouse_down = event.pressed
		if _mouse_down:
			if editing:
				selected.emit(control_name)
				_drag_offset = event.position - size * 0.5
			_update_at(event.position, false)
		else: _finish()
		accept_event()
	elif event is InputEventMouseMotion and _mouse_down:
		if _finger != -2 or Time.get_ticks_msec() - _last_touch_ms < 180:
			return
		_update_at(event.position, false)
		accept_event()

func _input(event: InputEvent) -> void:
	# GUI events are delivered to the control under the pointer. Finish a captured
	# press even when its finger or mouse is released outside this control.
	if event is InputEventScreenTouch and not event.pressed and event.index == _finger:
		_last_touch_ms = Time.get_ticks_msec()
		_finger = -2
		_finish()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _finger:
		_last_touch_ms = Time.get_ticks_msec()
		_update_at(get_global_transform_with_canvas().affine_inverse() * event.position, false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _mouse_down:
		_mouse_down = false
		_finish()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _mouse_down and _finger == -2:
		_update_at(get_global_transform_with_canvas().affine_inverse() * event.position, false)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree() or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		reset_input()

func _octagon_limit(value: Vector2) -> Vector2:
	if value.is_zero_approx():
		return Vector2.ZERO
	var direction := value.normalized()
	var radius := 1.0
	for i in 8:
		var normal := Vector2.RIGHT.rotated((float(i) + 0.5) * PI / 4.0)
		var projection := direction.dot(normal)
		if projection > 0.0:
			radius = minf(radius, OCTAGON_APOTHEM / projection)
	# Remap the octagonal gate to a full-strength circular output. Otherwise
	# the middle of each edge only reaches 0.924, reducing intended speed
	# enough to miss SM64's running dive threshold.
	return direction * minf(value.length() / radius, 1.0)

func _update_at(local: Vector2, finished: bool) -> void:
	if editing:
		placement_changed.emit(control_name, global_position + local - _drag_offset, finished)
		return
	var next_value := (local - size * 0.5) / (minf(size.x, size.y) * 0.36) if is_stick else Vector2.ONE
	_value = _octagon_limit(next_value) if is_stick else Vector2.ONE
	value_changed.emit(_value)
	queue_redraw()

func _finish() -> void:
	if editing:
		placement_changed.emit(control_name, global_position + size * 0.5, true)
	else:
		_value = Vector2.ZERO
		value_changed.emit(_value)
		queue_redraw()

func reset_input() -> void:
	_finger = -2
	_mouse_down = false
	_value = Vector2.ZERO
	value_changed.emit(Vector2.ZERO)
	queue_redraw()
