extends Node
## Shared 100 Purple Coin mission for the two available courses.

const STAR = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn")
const GOAL := 100

var stage: Node3D
var mario: LibSM64Mario
var star_id := 8
var star_name := "Purple Coins"
var collected := 0
var _star_spawned := false
var _hud

const TIME_LIMIT := 40.0

var _time_left := TIME_LIMIT
var _timer_expired := false

func _process(delta: float) -> void:
	if _timer_expired or _star_spawned:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_timer_expired = true
		# mission failed — time's up

func configure(stage_root: Node3D, player: LibSM64Mario, id: int, title: String) -> void:
	stage = stage_root
	mario = player
	star_id = id
	star_name = title
	CustomGlobals.purple_coin_count = 0
	call_deferred("_connect_coins")

func _connect_coins() -> void:
	var save_manager := get_node_or_null("/root/SaveManager")
	if not is_instance_valid(stage) or save_manager == null or not save_manager.purple_switch_enabled():
		return
	var total := 0
	for node in get_tree().get_nodes_in_group("purple_coins"):
		var coin := node as Coin3D
		if coin == null or not stage.is_ancestor_of(coin):
			continue
		total += 1
		if not coin.purple_collected.is_connected(_on_coin_collected):
			coin.purple_collected.connect(_on_coin_collected)
	if total != GOAL:
		push_warning("%s has %d Purple Coins; place %d for its star." % [stage.name, total, GOAL])
	var canvas := CanvasLayer.new()
	canvas.layer = 3
	add_child(canvas)
	_hud = preload("res://assets/purple_coin_hud.gd").new()
	canvas.add_child(_hud)
	_update_counter()

func _on_coin_collected(_coin: Coin3D) -> void:
	if _star_spawned:
		return
	collected += 1
	CustomGlobals.purple_coin_count = collected
	_update_counter()
	if collected >= GOAL:
		_spawn_star()

func _update_counter() -> void:
	if is_instance_valid(_hud):
		_hud.set_count(collected, GOAL, collected > 0)

func _spawn_star() -> void:
	if _star_spawned or not is_instance_valid(stage) or not is_instance_valid(mario):
		return
	_star_spawned = true
	var star := STAR.instantiate() as PowerStar3D
	star.name = "PurpleCoinStar"
	star.star_id = star_id
	star.star_name = star_name
	star.position = stage.to_local(mario.global_position + Vector3.UP * 3.0)
	stage.add_child(star)
	star.play_star_spawn_animation(null, mario.global_position)
