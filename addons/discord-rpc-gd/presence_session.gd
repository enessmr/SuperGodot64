@tool
extends RefCounted
## Uses the provided DiscordRPC GDExtension, never its unsafe EditorPresence node.
var backend: Object
var _application_id := 0
var _attempted_id := 0
var _last_payload: Dictionary = {}
var _started := int(Time.get_unix_time_from_system())

static func scene_name(scene) -> String:
	if not is_instance_valid(scene):
		return ""
	return scene.scene_file_path.get_file().get_basename()

static func bounded(text: String) -> String:
	# SDK activity strings have 128-byte buffers including their terminator.
	var result := text
	while result.to_utf8_buffer().size() > 127:
		result = result.left(result.length() - 1)
	return result

static func text_lines(config: Resource, in_editor: bool, scene, override_details := "", override_state := "") -> Array[String]:
	var details: String = config.editor_details if in_editor else config.game_details
	var state: String = config.editor_state if in_editor else config.game_state
	var key := scene_name(scene)
	var location: String = key if in_editor else config.scene_titles.get(key, key.replace("_", " ").capitalize())
	var show_scene: bool = config.show_editor_scene if in_editor else config.show_game_scene
	if show_scene and not location.is_empty(): state += ": " + location
	if not override_details.is_empty(): details = override_details
	if not override_state.is_empty(): state = override_state
	return [bounded(details), bounded(state)]

func update(config: Resource, in_editor: bool, scene, override_details := "", override_state := "", display_type := 0) -> void:
	var id_text := str(config.application_id).strip_edges()
	var application_id := id_text.to_int() if id_text.is_valid_int() else 0
	var enabled: bool = config.editor_enabled if in_editor else config.game_enabled
	if not enabled or application_id <= 0:
		stop()
		_attempted_id = 0
		return
	if backend == null and OS.get_name() == "Android":
		backend = load("res://addons/discord-rpc-gd/android/kizzey_backend.gd").new()
		backend.configure(config)
	if backend == null and ClassDB.class_exists("SG64DiscordIPC"):
		backend = load("res://addons/discord-rpc-gd/native/ipc_backend.gd").new()
	if backend == null and Engine.has_singleton("DiscordRPC"):
		backend = Engine.get_singleton("DiscordRPC")
	if backend == null:
		return
	if _application_id != application_id:
		if _attempted_id == application_id:
			return # Retry by toggling enabled or changing application ID; no repeated SDK creation.
		stop()
		_attempted_id = application_id
		backend.set("app_id", application_id)
		if not backend.call("get_is_discord_working"):
			return
		_application_id = application_id
	var text := text_lines(config, in_editor, scene, override_details, override_state)
	var scene_key := scene_name(scene)
	var large_image: String = config.large_image
	var image_text: String = config.large_image_text
	if not in_editor and config.automatic_scene_images and config.scene_images.has(scene_key):
		large_image = config.scene_images[scene_key]
		image_text = config.scene_titles.get(scene_key, scene_key.replace("_", " ").capitalize())
	var payload := {
		"details": text[0], "state": text[1],
		"large_image": bounded(large_image), "large_image_text": bounded(image_text),
		"small_image": bounded(config.small_image), "small_image_text": bounded(config.small_image_text),
		"start_timestamp": _started if config.show_elapsed_time else 0,
		"end_timestamp": 0,
	}
	if supports_status_display():
		payload["status_display_type"] = clampi(display_type, 0, 2) if not in_editor else 0
	if payload == _last_payload:
		return
	for key in payload:
		backend.set(key, payload[key])
	backend.call("refresh")
	_last_payload = payload

func supports_status_display() -> bool:
	if backend == null: return false
	for property in backend.get_property_list():
		if property.name == "status_display_type": return true
	return false

func tick() -> void:
	if _application_id > 0 and is_instance_valid(backend) and backend.call("get_is_discord_working"):
		backend.call("run_callbacks")

func stop() -> void:
	if _application_id > 0 and is_instance_valid(backend):
		backend.call("clear", false) # false destroys the SDK connection; true only clears activity.
	_application_id = 0
	_attempted_id = 0
	_last_payload.clear()
