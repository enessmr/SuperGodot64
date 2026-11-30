extends Node

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.select_file("a")
	SaveManager.set_no_hat(true)
	SaveManager.active_save["empty"] = false
	check(SaveManager.save_file("a", SaveManager.active_save), "lost-cap state saves")
	SaveManager.select_file("a")
	check(SaveManager.no_hat(), "lost-cap state reloads")
	CustomGlobals.castle_welcome_pending = false
	var castle := preload("res://assets/castle_interior.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	await get_tree().process_frame
	var mario := castle.get_node("LibSM64Mario") as LibSM64Mario
	var toad := castle.get_node("Area1_bake/Objects/0xDD_Toad/toad") as Toad
	check((mario.flags & (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD)) == 0, "saved no-hat state keeps Mario capless in castle")
	check(is_instance_valid(toad._cap_visual) and toad._cap_visual.visible, "entrance Toad wears Mario's cap")
	var cap_height := toad._cap_visual.global_position.y - toad.global_position.y
	check(cap_height > 0.5 and cap_height < 1.1, "Mario's cap sits on Toad's head at Toad's scale (height %.3f)" % cap_height)
	check(toad._cap_visual.global_basis.get_scale().distance_to(Vector3.ONE * 1.4) < 0.1, "Toad's cap keeps its editable scene scale")
	mario.teleport(toad.global_position - Vector3(0, 0, 1.5))
	mario.action = LibSM64.ACT_IDLE
	mario.face_toward_global_position(toad.global_position)
	check(toad.can_talk(mario), "cap-wearing Toad can speak")
	toad.begin_dialog()
	var dialog := toad._dialog
	check(is_instance_valid(dialog) and dialog.lines[0].begins_with("Mario, I found this cap"), "Toad uses the DS cap return dialogue")
	if is_instance_valid(dialog):
		dialog.set_process(false)
		var event := InputEventAction.new()
		event.action = mario.mario_inputs_button_b
		event.pressed = true
		for frame in 1200:
			if dialog.state == dialog.State.CLOSED:
				break
			if dialog.state == dialog.State.OPEN:
				dialog._input(event)
			dialog._tick()
	check(not SaveManager.no_hat() and not bool(SaveManager.load_file("a").get("no_hat", true)), "Toad clears the saved no-hat flag")
	check((mario.flags & (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD)) == (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD), "Mario gets his cap back")
	check(is_instance_valid(toad._cap_visual) and not toad._cap_visual.visible, "Toad takes off Mario's cap")
	SaveManager.set_no_hat(true)
	mario.flags = 0
	mario.interact_cap(LibSM64.MARIO_NORMAL_CAP, 0.0, false)
	check(not SaveManager.no_hat() and not bool(SaveManager.load_file("a").get("no_hat", true)), "a normal cap pickup also clears the saved no-hat flag")
	print("Toad cap return: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
