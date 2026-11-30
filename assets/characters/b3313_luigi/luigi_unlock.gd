extends Node

signal unlocked

const COIN_GOAL := 4802
const FINAL_SENTENCE := "I command Luigi to be summoned."
const RITUAL_PATH := "res://assets/characters/b3313_luigi/ritual_499.txt"
const COIN_FILE := "user://saves/luigi_coins_%s.dat"
const SUMMON_SOUND := preload("res://assets/characters/b3313_luigi/sfx/LUIGI_00.wav")
const L_ACTION := &"libsm64_mario_inputs_button_l"
const R_ACTION := &"libsm64_camera_actions_r"

var _ritual_lines: PackedStringArray
var _layer: CanvasLayer
var _panel: PanelContainer
var _entry: TextEdit
var _status: Label
var _sound: AudioStreamPlayer
var _l_was_down := false
var _r_was_down := false
var _l_consumed := false
var _r_consumed := false
var _spin_tap := false
var _camera_tap := false
var _pause_before_panel := false
var _mouse_mode_before_panel := Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100
	_ritual_lines = FileAccess.get_file_as_string(RITUAL_PATH).strip_edges().split("\n")
	SaveManager.save_selected.connect(_check_coins)
	SaveManager.save_committed.connect(_check_coins)
	_sound = AudioStreamPlayer.new()
	_sound.name = "LuigiSummonSound"
	_sound.stream = SUMMON_SOUND
	_sound.bus = &"Master"
	add_child(_sound)
	_build_ui()
	_check_coins()

func _input(event: InputEvent) -> void:
	if event.is_echo() or not (event.is_action(L_ACTION) or event.is_action(R_ACTION)):
		return
	var was_open := _panel.visible
	_sync_chord()
	# Let TextEdit receive letters that also happen to be mapped to L or R.
	if not was_open:
		get_viewport().set_input_as_handled()

func _physics_process(_delta: float) -> void:
	_sync_chord()

func _sync_chord() -> void:
	var l_down := Input.is_action_pressed(L_ACTION)
	var r_down := Input.is_action_pressed(R_ACTION)
	if _panel.visible:
		_l_consumed = true
		_r_consumed = true
		_spin_tap = false
		_camera_tap = false
	elif l_down and r_down and not (_l_consumed and _r_consumed):
		_l_consumed = true
		_r_consumed = true
		_spin_tap = false
		_camera_tap = false
		_set_panel_visible(true)
	else:
		if l_down and not _l_was_down:
			_l_consumed = false
		if r_down and not _r_was_down:
			_r_consumed = false
		if _l_was_down and not l_down and not _l_consumed:
			_spin_tap = true
		if _r_was_down and not r_down and not _r_consumed:
			_camera_tap = true
	_l_was_down = l_down
	_r_was_down = r_down

func take_spin_tap() -> bool:
	var tapped := _spin_tap and not _panel.visible
	_spin_tap = false
	return tapped

func take_camera_tap() -> bool:
	var tapped := _camera_tap and not _panel.visible
	_camera_tap = false
	return tapped

func input_blocked() -> bool:
	return _panel.visible

func _set_panel_visible(visible: bool) -> void:
	if _panel.visible == visible:
		return
	_panel.visible = visible
	_spin_tap = false
	_camera_tap = false
	_l_consumed = true
	_r_consumed = true
	if visible:
		_pause_before_panel = get_tree().paused
		_mouse_mode_before_panel = Input.mouse_mode
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_entry.grab_focus()
	else:
		_entry.release_focus()
		Input.mouse_mode = _mouse_mode_before_panel
		get_tree().paused = _pause_before_panel

func _exit_tree() -> void:
	if is_instance_valid(_panel) and _panel.visible:
		get_tree().paused = _pause_before_panel
		Input.mouse_mode = _mouse_mode_before_panel

func _check_coins() -> void:
	if SaveManager.active_save.is_empty() or unlocked_already():
		return
	if _lifetime_coins() >= COIN_GOAL:
		_unlock()

func _lifetime_coins() -> int:
	var baseline := int(SaveManager.active_save.get("coins", 0))
	var path := COIN_FILE % SaveManager.active_slot
	if not FileAccess.file_exists(path):
		return baseline
	var file := FileAccess.open(path, FileAccess.READ)
	return maxi(baseline, int(file.get_var())) if file else baseline

func record_coin_pickup(amount: int) -> void:
	if amount <= 0 or SaveManager.active_save.is_empty():
		return
	var total := _lifetime_coins() + amount
	var file := FileAccess.open(COIN_FILE % SaveManager.active_slot, FileAccess.WRITE)
	if file == null:
		return
	file.store_var(total)
	file.close()
	_check_coins()

func unlocked_already() -> bool:
	return bool(SaveManager.active_save.get("luigi_unlocked", false))

func intro_pending() -> bool:
	return bool(SaveManager.active_save.get("luigi_intro_pending", false))

func finish_intro() -> void:
	if not unlocked_already():
		return
	if _write_unlock_flags(false):
		SaveManager.active_save["luigi_intro_pending"] = false

func _write_unlock_flags(pending: bool) -> bool:
	# Merge with the committed record so an open star confirmation is not saved.
	var disk: Variant = SaveManager.load_file(SaveManager.active_slot)
	var record: Dictionary = disk.duplicate(true) if disk is Dictionary else SaveManager.empty_record()
	record["luigi_unlocked"] = true
	record["luigi_intro_pending"] = pending
	record["empty"] = false
	return SaveManager.save_file(SaveManager.active_slot, record)

func _unlock() -> void:
	if unlocked_already() or SaveManager.active_save.is_empty():
		return
	SaveManager.active_save["luigi_unlocked"] = true
	SaveManager.active_save["luigi_intro_pending"] = true
	if not _write_unlock_flags(true):
		SaveManager.active_save.erase("luigi_unlocked")
		SaveManager.active_save.erase("luigi_intro_pending")
		return
	_sound.play()
	_status.text = "Luigi answered. Find the courtyard fountain."
	unlocked.emit()

func _submit() -> void:
	if unlocked_already():
		_status.text = "Luigi has already answered."
		return
	var lines := _entry.text.strip_edges().replace("\r\n", "\n").split("\n")
	if lines.size() != 500:
		_status.text = "The ritual needs 500 sentences. You entered %d." % lines.size()
		return
	for index in 499:
		if lines[index].strip_edges() != _ritual_lines[index]:
			_status.text = "Sentence %d does not match." % (index + 1)
			return
	if lines[499].strip_edges() != FINAL_SENTENCE:
		_status.text = "The final sentence has not been found."
		return
	_unlock()
	if unlocked_already():
		_set_panel_visible(false)

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	var open_button := Button.new()
	open_button.text = "Luigi ritual (L+R)"
	open_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	open_button.offset_left = -175
	open_button.offset_right = -8
	open_button.offset_top = 8
	open_button.offset_bottom = 42
	open_button.pressed.connect(func() -> void: _set_panel_visible(not _panel.visible))
	_layer.add_child(open_button)
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -390
	_panel.offset_right = 390
	_panel.offset_top = -310
	_panel.offset_bottom = 310
	_panel.visible = false
	_layer.add_child(_panel)
	var stack := VBoxContainer.new()
	_panel.add_child(stack)
	var heading := Label.new()
	_heading_text(heading)
	stack.add_child(heading)
	var copy_button := Button.new()
	copy_button.text = "Fill the first 499 sentences"
	copy_button.pressed.connect(_fill_ritual_entry)
	stack.add_child(copy_button)
	_entry = TextEdit.new()
	_entry.placeholder_text = "Fill the first 499 sentences above. Add the 500th sentence on its own line."
	_entry.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_entry)
	var submit := Button.new()
	submit.text = "Speak the ritual"
	submit.pressed.connect(_submit)
	stack.add_child(submit)
	_status = Label.new()
	_status.text = "The last sentence is yours to discover."
	stack.add_child(_status)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func() -> void: _set_panel_visible(false))
	stack.add_child(close)

func _heading_text(label: Label) -> void:
	label.text = "Luigi's ritual: fill the first 499 sentences. Discover the 500th."


func _fill_ritual_entry() -> void:
	var first_sentences := "\n".join(_ritual_lines) + "\n"
	_entry.text = first_sentences
	_entry.set_caret_line(_entry.get_line_count() - 1)
	_entry.set_caret_column(0)
	_entry.grab_focus()
	DisplayServer.clipboard_set(first_sentences)
	_status.text = "First 499 sentences filled in. Add the missing sentence."
