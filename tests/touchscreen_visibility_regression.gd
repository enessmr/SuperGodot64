extends Node
const DETECTION = preload("res://assets/touchscreen_detection.gd")
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func all_hidden() -> bool:
	for pad in TouchControls._pads.values():
		if pad.visible: return false
	return true
func _run() -> void:
	check(not DETECTION.windows_digitizer_has_touch(0), "ordinary Windows desktop has no touch hardware")
	check(DETECTION.windows_digitizer_has_touch(0xC1), "Surface integrated multitouch is recognized")
	check(DETECTION.windows_digitizer_has_touch(0x82), "external touchscreen is recognized")
	check(not DETECTION.windows_digitizer_has_touch(0x84), "pen-only digitizer is not a touchscreen")
	check(not DETECTION.windows_digitizer_has_touch(0x01), "unready digitizer is not active touch hardware")
	TouchControls._touchscreen_available = false
	TouchControls._update_pad_visibility()
	check(all_hidden(), "desktop hides every touch control, including stick, Start and R")
	var fake_touch := InputEventScreenTouch.new()
	fake_touch.pressed = true
	fake_touch.device = -1
	TouchControls._input(fake_touch)
	check(all_hidden() and not TouchControls._touchscreen_available, "mouse-emulated touch cannot reveal desktop controls")
	var mouse := InputEventMouseButton.new()
	mouse.pressed = true
	TouchControls._input(mouse)
	check(all_hidden(), "ordinary mouse input keeps overlay hidden")
	fake_touch.device = 0
	TouchControls._input(fake_touch)
	check(TouchControls._touchscreen_available and TouchControls._pads.Stick.visible and TouchControls._pads.Start.visible and TouchControls._pads.R.visible, "real touch reveals controls on a tablet PC")
	var key := InputEventKey.new()
	key.keycode = KEY_W
	key.pressed = true
	TouchControls._input(key)
	check(TouchControls._pads.Stick.visible, "a keyboard attached to a tablet PC does not hide touch controls")
	TouchControls._buttons_visible = false
	TouchControls._update_pad_visibility()
	check(not TouchControls._pads.A.visible and TouchControls._pads.Start.visible, "existing hide-buttons preference still works on touchscreens")
	TouchControls._buttons_visible = true
	TouchControls._update_pad_visibility()
	TouchControls._on_pad_value(Vector2.ONE, "A")
	TouchControls._touchscreen_available = false
	TouchControls._update_pad_visibility()
	check(all_hidden() and not Input.is_action_pressed(&"libsm64_mario_inputs_button_a"), "hiding overlay releases held touch buttons")
	TouchControls._editing = true
	TouchControls._update_pad_visibility()
	check(TouchControls._pads.A.visible, "explicit layout editor still previews controls on desktop")
	TouchControls._editing = false
	TouchControls._update_pad_visibility()
	check(all_hidden(), "leaving layout preview hides controls again")
	print("Touchscreen visibility: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
