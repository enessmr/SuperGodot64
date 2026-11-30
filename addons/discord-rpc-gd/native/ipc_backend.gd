@tool
extends RefCounted
## Discord local IPC supports status_display_type, absent from the old Game SDK.
var app_id := 0:
	set(value):
		app_id = value
		_connect()
var details := ""
var state := ""
var large_image := ""
var large_image_text := ""
var small_image := ""
var small_image_text := ""
var start_timestamp := 0
var end_timestamp := 0
var status_display_type := 0
var _socket: RefCounted
var _incoming := PackedByteArray()
var _ready := false
var _queued: Dictionary = {}
var _nonce := 0
var last_error := ""
var last_acknowledged_nonce := ""

func _connect() -> void:
	clear(false)
	_socket = ClassDB.instantiate("SG64DiscordIPC")
	if _socket.connect_client():
		_send(0, {"v": 1, "client_id": str(app_id)})

func get_is_discord_working() -> bool:
	return _socket != null and _socket.is_open()

func _send(op: int, data: Dictionary) -> void:
	var body := JSON.stringify(data).to_utf8_buffer()
	var packet := PackedByteArray()
	packet.resize(8)
	packet.encode_u32(0, op)
	packet.encode_u32(4, body.size())
	packet.append_array(body)
	_socket.send_bytes(packet)

func refresh() -> void:
	var activity := {"type": 0, "status_display_type": status_display_type}
	# Discord validates present fields strictly. Omit unused text/assets instead
	# of sending empty strings, which rejects the entire activity (RPC 4000).
	if not details.strip_edges().is_empty(): activity["details"] = details
	if not state.strip_edges().is_empty(): activity["state"] = state
	var assets := {}
	if not large_image.strip_edges().is_empty():
		assets["large_image"] = large_image
		if not large_image_text.strip_edges().is_empty(): assets["large_text"] = large_image_text
	if not small_image.strip_edges().is_empty():
		assets["small_image"] = small_image
		if not small_image_text.strip_edges().is_empty(): assets["small_text"] = small_image_text
	if not assets.is_empty(): activity["assets"] = assets
	var timestamps := {}
	if start_timestamp > 0: timestamps["start"] = start_timestamp
	if end_timestamp > 0: timestamps["end"] = end_timestamp
	if not timestamps.is_empty(): activity["timestamps"] = timestamps
	_nonce += 1
	_queued = {"cmd": "SET_ACTIVITY", "args": {"pid": OS.get_process_id(), "activity": activity}, "nonce": str(_nonce)}
	_flush()

func _flush() -> void:
	if _ready and not _queued.is_empty():
		_send(1, _queued)
		_queued = {}

func run_callbacks() -> void:
	if not get_is_discord_working(): return
	_incoming.append_array(_socket.poll_bytes())
	while _incoming.size() >= 8:
		var op := _incoming.decode_u32(0)
		var length := _incoming.decode_u32(4)
		if length > 1048576:
			clear(false)
			return
		if _incoming.size() < length + 8: return
		var body := _incoming.slice(8, 8 + length)
		_incoming = _incoming.slice(8 + length)
		if op == 2:
			clear(false)
			return
		if op == 3:
			# Ping is an arbitrary payload; echo it byte-for-byte as a pong.
			var packet := PackedByteArray()
			packet.resize(8)
			packet.encode_u32(0, 4)
			packet.encode_u32(4, length)
			packet.append_array(body)
			_socket.send_bytes(packet)
		elif op == 1:
			var message = JSON.parse_string(body.get_string_from_utf8())
			if message is Dictionary:
				if message.get("evt") == "READY":
					_ready = true
					_flush()
				elif message.get("evt") == "ERROR":
					last_error = str(message.get("data", {}))
					push_warning("Discord rejected SG64 presence: " + last_error)
				elif message.get("cmd") == "SET_ACTIVITY":
					last_acknowledged_nonce = str(message.get("nonce", ""))
					last_error = ""

func clear(_keep_connection: bool) -> void:
	if _socket != null: _socket.disconnect_client()
	_socket = null
	_ready = false
	last_error = ""
	last_acknowledged_nonce = ""
	_incoming.clear()
	_queued.clear()
