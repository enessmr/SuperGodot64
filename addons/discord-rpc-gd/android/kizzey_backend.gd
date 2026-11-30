extends RefCounted
## Android companion transport. Discord credentials stay in Kizzey.
const TRANSPORT = preload("res://addons/discord-rpc-gd/android/broadcast_transport.gd")
const SETTINGS_PATH := "user://discord_presence.cfg"
const UPDATE := "com.my.kizzy.intent.action.SET_GAME_PRESENCE"
const STOP := "com.my.kizzy.intent.action.STOP_GAME_PRESENCE"
var transport: RefCounted = TRANSPORT.new()
var app_id := 0
var details := ""
var state := ""
var large_image := ""
var large_image_text := ""
var small_image := ""
var small_image_text := ""
var start_timestamp := 0
var end_timestamp := 0
var status_display_type := 0
var automation_key := ""
var title := "Super Godot 64"
var _session := ""
var _sequence := 0
var _last_activity := {}
var _last_sent_ms := 0
var _active := false

func configure(config: Resource) -> void:
	title = config.android_activity_title.strip_edges()
	while title.to_utf8_buffer().size() > 127: title = title.left(title.length() - 1)
	if title.is_empty(): title = "Super Godot 64"
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	automation_key = str(settings.get_value("android", "kizzey_key", "")).strip_edges()

func get_is_discord_working() -> bool:
	# This reports transport availability, not an acknowledgement from Discord.
	return not automation_key.is_empty() and transport.available()

func refresh() -> void:
	if not get_is_discord_working(): return
	if _session.is_empty(): _session = Crypto.new().generate_random_bytes(16).hex_encode()
	_sequence += 1
	_last_activity = {
		"version": 1, "session": _session, "sequence": _sequence,
		"application_id": str(app_id), "name": title,
		"details": details, "state": state,
		"large_image": large_image, "large_text": large_image_text,
		"small_image": small_image, "small_text": small_image_text,
		"start_timestamp": start_timestamp, "end_timestamp": end_timestamp,
		"status_display_type": clampi(status_display_type, 0, 2),
	}
	_active = transport.send(UPDATE, automation_key, JSON.stringify(_last_activity))
	_last_sent_ms = Time.get_ticks_msec()

func run_callbacks() -> void:
	# A lease lets Kizzey clear presence after Android force-kills the game.
	# Heartbeats renew only the lease; the companion deduplicates Discord updates.
	if _active and Time.get_ticks_msec() - _last_sent_ms >= 15000:
		transport.send(UPDATE, automation_key, JSON.stringify(_last_activity))
		_last_sent_ms = Time.get_ticks_msec()

func clear(_keep_connection: bool) -> void:
	if _active:
		transport.send(STOP, automation_key, JSON.stringify({"version": 1, "session": _session}))
	_active = false
	_session = ""
	_sequence = 0
	_last_activity.clear()
