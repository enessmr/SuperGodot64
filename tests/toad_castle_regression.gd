extends Node
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	var castle := preload("res://assets/castle_interior.tscn").instantiate()
	get_tree().root.add_child(castle)
	get_tree().current_scene = castle
	await get_tree().process_frame
	var mario := castle.get_node("LibSM64Mario") as LibSM64Mario
	check(mario.id >= 0, "castle creates Mario")
	var toads := get_tree().get_nodes_in_group("toads")
	check(toads.size() == 3, "all three authored castle Toads expose interactions")
	var expected := [133, 134, 135]
	for i in toads.size():
		var toad := toads[i] as Toad
		check(toad.dialog_id == expected[i], "castle Toad uses its original message ID")
		mario.teleport(toad.global_position - Vector3(0, 0, 1.5))
		mario.action = LibSM64.ACT_IDLE
		mario.face_toward_global_position(toad.global_position)
		check(toad.can_talk(mario), "authored Toad can be approached and spoken to")
		var event := InputEventAction.new()
		event.action = mario.mario_inputs_button_b
		event.pressed = true
		toad._unhandled_input(event)
		var dialog: CanvasLayer = toad._dialog
		check(is_instance_valid(dialog), "B opens real castle Toad conversation")
		if not is_instance_valid(dialog):
			continue
		var frozen := mario.global_position
		await get_tree().create_timer(0.1).timeout
		check(mario.global_position.is_equal_approx(frozen) and mario.play_mode == LibSM64Mario.PlayMode.PAUSED, "Mario remains frozen while scene and audio run")
		check(dialog.lines[0] == dialog.encode_buttons(dialog.DATA.data.dialogs[str(expected[i])].text.split("\n")[0]), "native authored lines retain their exact breaks")
		dialog.set_process(false)
		for frame in 1200:
			if dialog.state == dialog.State.CLOSED:
				break
			if dialog.state == dialog.State.OPEN:
				dialog._input(event)
			dialog._tick()
		check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL and not is_instance_valid(toad._dialog), "every real castle conversation restores gameplay")
		await get_tree().process_frame
	print("Castle Toad dialogs: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
