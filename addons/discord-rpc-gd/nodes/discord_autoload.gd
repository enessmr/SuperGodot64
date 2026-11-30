extends Node
## Optional game override: DiscordRPCLoader.set_activity("Playing", "Bob-omb Battlefield").
const CONFIG = preload("res://addons/discord-rpc-gd/presence_config.tres")
const CYCLE = preload("res://addons/discord-rpc-gd/presence_cycle.gd")
const SESSION = preload("res://addons/discord-rpc-gd/presence_session.gd")
var _session = SESSION.new()
var _elapsed := 60.0
var _details := ""
var _state := ""
var _last_scene_id := 0
const SETTINGS_PATH := "user://discord_presence.cfg"
var line_cycling := true
var cycle_interval := 15.0
# The enabled member-list fields, in Discord enum order: title, status, details.
var cycle_lines: Array[bool] = [true, true, true]
var _cycle_elapsed := 0.0
var _cycle_phase := 0

func load_settings() -> void:
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	line_cycling = bool(settings.get_value("presence", "line_cycling", true))
	cycle_interval = clampf(float(settings.get_value("presence", "interval", 15.0)), 3.0, 240.0)
	for i in 3:
		cycle_lines[i] = bool(settings.get_value("presence", "line_%d" % i, true))
	if not true in cycle_lines: cycle_lines[0] = true
	_reset_cycle()

func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	settings.set_value("presence", "line_cycling", line_cycling)
	settings.set_value("presence", "interval", cycle_interval)
	for i in 3: settings.set_value("presence", "line_%d" % i, cycle_lines[i])
	settings.save(SETTINGS_PATH)

func set_kizzey_key(key: String) -> void:
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	settings.set_value("android", "kizzey_key", key.strip_edges())
	settings.save(SETTINGS_PATH)
	_session.stop()
	_session.backend = null
	_elapsed = 60.0

func has_kizzey_key() -> bool:
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	return not str(settings.get_value("android", "kizzey_key", "")).strip_edges().is_empty()

func _reset_cycle() -> void:
	_cycle_elapsed = 0.0
	_cycle_phase = cycle_lines.find(true)
	_elapsed = 60.0

func set_line_cycling(enabled: bool) -> void:
	line_cycling = enabled
	_reset_cycle()
	_save_settings()

func set_cycle_line(index: int, enabled: bool) -> void:
	if index < 0 or index >= 3: return
	# At least one field must remain selected, including when cycling is OFF.
	if not enabled and cycle_lines.count(true) == 1: return
	cycle_lines[index] = enabled
	_reset_cycle()
	_save_settings()

func set_cycle_interval(seconds: float) -> void:
	cycle_interval = clampf(snappedf(seconds, 0.05), 3.0, 240.0)
	_cycle_elapsed = 0.0
	_save_settings()

func _advance_cycle(delta: float, present: Array = [true, true, true]) -> void:
	var fields := CYCLE.candidates(cycle_lines, present)
	if not _cycle_phase in fields or not line_cycling:
		var first := CYCLE.first(cycle_lines, present)
		if _cycle_phase != first:
			_cycle_phase = first
			_elapsed = 60.0
	if not line_cycling or fields.size() < 2:
		_cycle_elapsed = 0.0
		return
	_cycle_elapsed += delta
	if _cycle_elapsed < cycle_interval: return
	var advances := int(_cycle_elapsed / cycle_interval)
	_cycle_elapsed = fmod(_cycle_elapsed, cycle_interval)
	var next := CYCLE.next(_cycle_phase, cycle_lines, present, advances)
	if next != _cycle_phase:
		_cycle_phase = next
		_elapsed = 60.0

func _ready() -> void:
	load_settings()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(not Engine.is_editor_hint() and DisplayServer.get_name() != "headless")

func set_activity(details: String, state: String) -> void:
	_details = details
	_state = state
	_elapsed = 60.0

func reset_activity() -> void:
	set_activity("", "")

func _process(delta: float) -> void:
	var scene := get_tree().current_scene
	# Keep the last valid activity during SceneTree's deferred scene replacement.
	if not is_instance_valid(scene):
		_session.tick()
		return
	var text := SESSION.text_lines(CONFIG, false, scene, _details, _state)
	_advance_cycle(delta, [true, not text[1].strip_edges().is_empty(), not text[0].strip_edges().is_empty()])
	var scene_id := scene.get_instance_id() if is_instance_valid(scene) else 0
	if scene_id != _last_scene_id:
		_last_scene_id = scene_id
		_elapsed = 60.0
	_elapsed += delta
	if _elapsed >= maxf(CONFIG.update_interval, 2.0):
		_elapsed = 0.0
		_session.update(CONFIG, false, scene, _details, _state, _cycle_phase)
	_session.tick()

func _exit_tree() -> void:
	_session.stop()
