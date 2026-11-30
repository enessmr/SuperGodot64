extends Node
## DIALOG_021 follows any first castle arrival, regardless of floor or entrance.
signal completed
const DIALOG_ID := 21
var mario: LibSM64Mario
var dialog: CanvasLayer
var _started := false
var _ready_ticks := 0
var _holding_player := false

func configure(player: LibSM64Mario) -> void:
	mario = player
	mario.simulation_tick_completed.connect(_arrival_tick)

func _arrival_tick() -> void:
	if not can_trigger():
		if not _holding_player:
			_ready_ticks = 0
		return
	if not _holding_player:
		_begin_hold()
		return
	# Eight locked native frames turn Mario's head up before the box opens.
	_ready_ticks = mini(_ready_ticks + 1, 8)
	if _ready_ticks == 8:
		try_show()

func _begin_hold() -> void:
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0.0
	mario.action = LibSM64.ACT_WAITING_FOR_DIALOG
	mario.dialog_look_up = true
	_holding_player = true

func can_trigger() -> bool:
	return (not _started and CustomGlobals.castle_welcome_pending
		and is_instance_valid(mario) and mario.id >= 0
		and mario.play_mode == LibSM64Mario.PlayMode.NORMAL
		and not is_instance_valid(mario.external_motion_controller)
		and not mario.is_collecting_star() and not CustomGlobals.transition.active
		and get_tree().get_first_node_in_group("sm64_dialog") == null)

func _process(_delta: float) -> void:
	try_show()

func try_show() -> bool:
	if not can_trigger():
		return false
	if not _holding_player:
		_begin_hold()
	if _ready_ticks < 8:
		return false
	dialog = preload("res://assets/sm64_dialog.gd").new()
	add_child(dialog)
	if not dialog.show_dialog(mario, DIALOG_ID, {"preserve_action": true}):
		dialog.queue_free()
		mario.action = LibSM64.ACT_IDLE
		mario.dialog_look_up = false
		_holding_player = false
		return false
	_started = true
	# Mark only a successfully displayed greeting. No file is created here;
	# the next confirmed progress save carries this flag with the other data.
	CustomGlobals.never_entered_castle = false
	CustomGlobals.castle_welcome_pending = false
	SaveManager.active_save["castle_welcome_seen"] = true
	dialog.closed.connect(_finish)
	set_process(false)
	return true

func _finish() -> void:
	mario.action = LibSM64.ACT_IDLE
	mario.dialog_look_up = false
	_holding_player = false
	completed.emit()
	queue_free()
