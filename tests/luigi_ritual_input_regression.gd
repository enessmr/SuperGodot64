extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, message: String) -> bool:
	if value:
		print("PASS: " + message)
	else:
		push_error(message)
	return value

func _run() -> void:
	var ritual := root.get_node("LuigiUnlock")
	var okay := true
	var old_mouse_mode := Input.mouse_mode
	Input.action_press(ritual.L_ACTION)
	ritual._sync_chord()
	okay = _check(not ritual.take_spin_tap() and not ritual.input_blocked(), "holding L neither spins nor opens the ritual") and okay
	Input.action_press(ritual.R_ACTION)
	ritual._sync_chord()
	okay = _check(ritual.input_blocked() and paused and ritual._entry.has_focus(), "L+R opens the ritual and pauses gameplay with text focus") and okay
	ritual._fill_ritual_entry()
	var expected_ritual := FileAccess.get_file_as_string(ritual.RITUAL_PATH).strip_edges() + "\n"
	okay = _check(ritual._entry.text == expected_ritual and ritual._entry.get_caret_line() == ritual._entry.get_line_count() - 1,
		"ritual fills the text field and places the caret on sentence 500") and okay
	okay = _check(not ritual.take_spin_tap() and not ritual.take_camera_tap(), "the chord cannot reach spin or camera") and okay
	ritual._set_panel_visible(false)
	ritual._sync_chord()
	okay = _check(not ritual.input_blocked() and not paused and Input.mouse_mode == old_mouse_mode, "closing restores game and mouse state") and okay
	Input.action_release(ritual.L_ACTION)
	Input.action_release(ritual.R_ACTION)
	ritual._sync_chord()
	okay = _check(not ritual.take_spin_tap() and not ritual.take_camera_tap(), "releasing a used chord does not trigger gameplay") and okay
	Input.action_press(ritual.L_ACTION)
	ritual._sync_chord()
	okay = _check(not ritual.take_spin_tap(), "L stays quiet until released") and okay
	Input.action_release(ritual.L_ACTION)
	ritual._sync_chord()
	okay = _check(ritual.take_spin_tap() and not ritual.take_spin_tap(), "one L tap produces one spin request") and okay
	Input.action_press(ritual.R_ACTION)
	ritual._sync_chord()
	okay = _check(not ritual.take_camera_tap(), "R stays quiet until released") and okay
	Input.action_release(ritual.R_ACTION)
	ritual._sync_chord()
	okay = _check(ritual.take_camera_tap() and not ritual.take_camera_tap(), "one R tap produces one camera request") and okay
	var f8 := InputEventKey.new()
	f8.keycode = KEY_F8
	f8.pressed = true
	ritual._input(f8)
	okay = _check(not ritual.input_blocked(), "F8 does not open the ritual") and okay
	quit(0 if okay else 1)
