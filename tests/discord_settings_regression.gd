extends Node
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		push_error(message)
		failures += 1
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	var controls := get_node("/root/TouchControls")
	var rpc := get_node("/root/DiscordRPCLoader")
	rpc.set_line_cycling(true)
	rpc.set_cycle_interval(15.0)
	controls._selected = controls.ACTIONS.size() + 4
	controls._activate_selection()
	check(not rpc.line_cycling, "A toggles RPC cycling off from settings")
	controls._navigate(Vector2i.RIGHT)
	check(rpc.line_cycling, "Right toggles RPC cycling on from settings")
	controls._selected = controls.ACTIONS.size() + 6
	controls._activate_selection()
	check(not rpc.cycle_lines[1], "A excludes status from the rotation")
	controls._navigate(Vector2i.RIGHT)
	check(rpc.cycle_lines[1], "Right includes status in the rotation")
	controls._selected = controls.ACTIONS.size() + 8
	controls._navigate(Vector2i.RIGHT)
	check(is_equal_approx(rpc.cycle_interval, 15.05), "Right adjusts interval by 0.05")
	controls._navigate(Vector2i.LEFT)
	check(is_equal_approx(rpc.cycle_interval, 15.0), "Left decreases interval by 0.05")
	Input.action_press(&"libsm64_mario_inputs_button_l")
	controls._navigate(Vector2i.RIGHT)
	check(is_equal_approx(rpc.cycle_interval, 15.5), "L + Right adjusts interval by 0.5")
	controls._navigate(Vector2i.LEFT)
	Input.action_release(&"libsm64_mario_inputs_button_l")
	rpc.set_cycle_interval(3.0)
	controls._navigate(Vector2i.LEFT)
	check(rpc.cycle_interval == 3.0, "settings cannot go below 3 seconds")
	rpc.set_cycle_interval(240.0)
	controls._navigate(Vector2i.RIGHT)
	check(rpc.cycle_interval == 240.0, "settings cannot go above 240 seconds")
	# Draw the new rows to catch layout code errors even with touch pads hidden.
	controls._scroll = controls.ACTIONS.size() + 5
	controls._settings.show()
	controls._settings.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	controls._settings.hide()
	rpc.set_cycle_interval(15.0)
	controls._selected = controls.ACTIONS.size() + 9
	controls._activate_selection()
	check(controls._rpc_key_dialog.visible, "Kizzey setup opens from settings")
	controls._rpc_key_input.text = "  test-key  "
	controls._rpc_key_dialog.confirmed.emit()
	check(rpc.has_kizzey_key() and controls._rpc_key_input.text.is_empty(), "setup saves key locally and clears visible input")
	rpc.set_kizzey_key("")
	check(not rpc.has_kizzey_key(), "empty key disconnects Android companion")
	controls._rpc_key_dialog.hide()
	print("Discord settings: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
