extends Node

const InputEventJoypadMotionMap = {
	&"libsm64_mario_inputs_stick_left": [JOY_AXIS_LEFT_X, -1.0],
	&"libsm64_mario_inputs_stick_right": [JOY_AXIS_LEFT_X, 1.0],
	&"libsm64_mario_inputs_stick_up": [JOY_AXIS_LEFT_Y, -1.0],
	&"libsm64_mario_inputs_stick_down": [JOY_AXIS_LEFT_Y, 1.0],
	&"camera_left": [JOY_AXIS_RIGHT_X, -1.0],
	&"camera_right": [JOY_AXIS_RIGHT_X, 1.0],
	&"camera_up": [JOY_AXIS_RIGHT_Y, -1.0],
	&"camera_down": [JOY_AXIS_RIGHT_Y, 1.0],
}

const InputEventJoypadButtonMap = {
	&"camera_toggle_mode": JOY_BUTTON_RIGHT_SHOULDER,
	&"libsm64_mario_inputs_button_a": JOY_BUTTON_A,
	&"libsm64_mario_inputs_button_b": JOY_BUTTON_X,
	&"libsm64_mario_inputs_button_z": JOY_BUTTON_LEFT_SHOULDER,
}


const CameraKeyMap = {
	&"camera_left": KEY_LEFT,
	&"camera_right": KEY_RIGHT,
	&"camera_up": KEY_UP,
	&"camera_down": KEY_DOWN,
	&"camera_toggle_mode": KEY_R,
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
		InputMap.action_add_event(action, input)

	for action in InputEventJoypadButtonMap:
		var button_index = InputEventJoypadButtonMap[action]

		var input := InputEventJoypadButton.new()
		input.button_index = button_index

		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_add_event(action, input)

	# Keyboard C-buttons and R. Preserve any user-provided bindings.
	for action in CameraKeyMap:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = CameraKeyMap[action]
		if not InputMap.action_has_event(action, key):
			InputMap.action_add_event(action, key)

	# My job is done here, my planet needs me
	queue_free()
