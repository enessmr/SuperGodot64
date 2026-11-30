extends SceneTree
const BACKEND = preload("res://addons/discord-rpc-gd/native/ipc_backend.gd")
var backend
var elapsed := 0.0
var phase := 0
func _initialize() -> void:
	backend = BACKEND.new()
	backend.app_id = 123456789
	backend.details = "Stable details"
	backend.state = "Stable status"
	backend.large_image = "game"
	backend.status_display_type = 0
	backend.refresh()
func _process(delta: float) -> bool:
	elapsed += delta
	backend.run_callbacks()
	if backend._ready and phase == 0:
		phase = 1
		backend.status_display_type = 1
		backend.refresh()
	elif phase == 1:
		phase = 2
		backend.status_display_type = 2
		backend.refresh()
	if phase == 2 and backend.last_acknowledged_nonce == "3":
		phase = 3
		backend.details = ""
		backend.state = ""
		backend.large_image = ""
		backend.large_image_text = "orphan hover text"
		backend.refresh()
	if elapsed > 0.5 and phase == 3 and backend.last_acknowledged_nonce == "4":
		backend.clear(false)
		print("Discord IPC handshake, three statuses, blank fields, acknowledgement and disconnect completed")
		quit()
	elif elapsed > 5:
		push_error("Discord IPC handshake timed out: " + backend.last_error)
		quit(1)
	return false
