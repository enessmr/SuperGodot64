@tool
extends EditorPlugin
const CONFIG = preload("res://addons/discord-rpc-gd/presence_config.tres")
const SESSION = preload("res://addons/discord-rpc-gd/presence_session.gd")
var _session = SESSION.new()
var _elapsed := 60.0
var _game_running := false

func _enter_tree() -> void:
	add_tool_menu_item("Configure Discord Presence", _configure)
	set_process(DisplayServer.get_name() != "headless")

func _configure() -> void:
	get_editor_interface().edit_resource(CONFIG)

func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/DiscordRPCLoader"):
		add_autoload_singleton("DiscordRPCLoader", "res://addons/discord-rpc-gd/nodes/discord_autoload.gd")

func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/DiscordRPCLoader"):
		remove_autoload_singleton("DiscordRPCLoader")

func _process(delta: float) -> void:
	# The game autoload owns presence while a debug game is running. An editor
	# scene switch must not replace it with "Editing" on the same application.
	if get_editor_interface().is_playing_scene():
		if not _game_running:
			_session.stop()
			_game_running = true
		return
	if _game_running:
		_game_running = false
		_elapsed = 60.0
	_elapsed += delta
	if _elapsed >= maxf(CONFIG.update_interval, 2.0):
		_elapsed = 0.0
		_session.update(CONFIG, true, get_editor_interface().get_edited_scene_root())
	_session.tick()

func _exit_tree() -> void:
	set_process(false)
	_session.stop()
	remove_tool_menu_item("Configure Discord Presence")
