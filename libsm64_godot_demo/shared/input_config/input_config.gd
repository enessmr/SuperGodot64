extends Node

const InputEventJoypadMotionMap = {
	&"libsm64_mario_inputs_stick_left": [JOY_AXIS_LEFT_X, -1.0],
	&"libsm64_mario_inputs_stick_right": [JOY_AXIS_LEFT_X, 1.0],
	&"libsm64_mario_inputs_stick_up": [JOY_AXIS_LEFT_Y, -1.0],
	&"libsm64_mario_inputs_stick_down": [JOY_AXIS_LEFT_Y, 1.0],
	&"libsm64_camera_actions_left": [JOY_AXIS_RIGHT_X, -1.0],
	&"libsm64_camera_actions_right": [JOY_AXIS_RIGHT_X, 1.0],
	&"libsm64_camera_actions_up": [JOY_AXIS_RIGHT_Y, -1.0],
	&"libsm64_camera_actions_down": [JOY_AXIS_RIGHT_Y, 1.0],
}

const InputEventJoypadButtonMap = {
	&"libsm64_camera_actions_r": JOY_BUTTON_RIGHT_SHOULDER,
	&"libsm64_mario_inputs_button_a": JOY_BUTTON_A,
	&"libsm64_mario_inputs_button_b": JOY_BUTTON_X,
	&"libsm64_mario_inputs_button_z": JOY_BUTTON_LEFT_SHOULDER,
	&"libsm64_menu_actions_start": JOY_BUTTON_START,
}


const CameraKeyMap = {
	&"libsm64_camera_actions_left": KEY_LEFT,
	&"libsm64_camera_actions_right": KEY_RIGHT,
	&"libsm64_camera_actions_up": KEY_UP,
	&"libsm64_camera_actions_down": KEY_DOWN,
	&"libsm64_camera_actions_r": KEY_E,
}

func _ready() -> void:
	for action in InputEventJoypadMotionMap:
		var axis = InputEventJoypadMotionMap[action][0]
		var axis_value = InputEventJoypadMotionMap[action][1]

		var input := InputEventJoypadMotion.new()
		input.axis = axis
		input.axis_value = axis_value

		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if not TouchControls.has_saved_bindings(action) and not _has_event_type(action, "pad"):
			InputMap.action_add_event(action, input)

	for action in InputEventJoypadButtonMap:
		var button_index = InputEventJoypadButtonMap[action]

		var input := InputEventJoypadButton.new()
		input.button_index = button_index

		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if not TouchControls.has_saved_bindings(action) and not _has_event_type(action, "pad"):
			InputMap.action_add_event(action, input)

	# Keyboard C-buttons and R. Preserve any user-provided bindings.
	for action in CameraKeyMap:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = CameraKeyMap[action]
		if not TouchControls.has_saved_bindings(action) and not _has_event_type(action, "key"):
			InputMap.action_add_event(action, key)

	# My job is done here, my planet needs me
	queue_free()

func _has_event_type(action: StringName, kind: String) -> bool:
	for event in InputMap.action_get_events(action):
		if kind == "pad" and (event is InputEventJoypadMotion or event is InputEventJoypadButton) or kind == "key" and event is InputEventKey:
			return true
	return false
