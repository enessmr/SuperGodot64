extends SceneTree
const BACKEND = preload("res://addons/discord-rpc-gd/android/kizzey_backend.gd")
const CYCLE = preload("res://addons/discord-rpc-gd/presence_cycle.gd")
const SESSION = preload("res://addons/discord-rpc-gd/presence_session.gd")
const CONFIG = preload("res://addons/discord-rpc-gd/presence_config.gd")
var failures := 0
var checks := 0
class FakeTransport extends RefCounted:
	var sent: Array[Dictionary] = []
	func available() -> bool: return true
	func send(action: String, key: String, json: String) -> bool:
		sent.append({"action": action, "key": key, "body": JSON.parse_string(json)})
		return true
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _initialize() -> void:
	check(CYCLE.first([true,true,true], [true,false,true]) == 0, "first available field is title")
	check(CYCLE.next(0, [true,true,true], [true,false,true]) == 2, "empty status is skipped")
	check(CYCLE.next(2, [true,true,true], [true,false,true]) == 0, "details wraps to title")
	check(CYCLE.next(2, [false,false,true], [true,false,true]) == 2, "one selected field stays fixed")
	check(CYCLE.first([false,true,true], [true,false,false]) == 0, "all selected fields empty falls back to title")
	var rpc = BACKEND.new()
	var transport = FakeTransport.new()
	rpc.transport = transport
	rpc.app_id = 1544689931560026183
	rpc.refresh()
	check(transport.sent.is_empty(), "no key means no broadcast")
	rpc.automation_key = "test-automation-key"
	var session = SESSION.new()
	session.backend = rpc
	var config = CONFIG.new()
	config.application_id = "1544689931560026183"
	var scene := Node.new()
	scene.scene_file_path = "res://assets/castle_interior.tscn"
	for field in 3:
		session.update(config, false, scene, "Riding Yoshi", "Castle Interior", field)
	var first: Dictionary = transport.sent[0].body
	var last: Dictionary = transport.sent[2].body
	check(first.application_id == config.application_id, "Android application ID retains exact digits")
	check(first.version == 1 and first.session.length() == 32 and first.sequence == 1, "versioned session payload")
	check(last.sequence == 3 and last.session == first.session, "updates reuse one ordered game session")
	check(last.details == first.details and last.state == first.state, "cycling changes no card text")
	check([int(transport.sent[0].body.status_display_type), int(transport.sent[1].body.status_display_type), int(last.status_display_type)] == [0,1,2], "Android sends all three member-list fields")
	check(last.large_image == "peach_interior_1f_dc", "Android preserves current scene's image key")
	session.update(config, false, scene, "Riding Yoshi", "Castle Interior", 2)
	check(transport.sent.size() == 3, "identical updates are deduplicated")
	rpc._last_sent_ms = Time.get_ticks_msec() - 15001
	rpc.run_callbacks()
	check(transport.sent.size() == 4 and transport.sent[3].body == last, "heartbeat renews lease without new presence data")
	if OS.has_environment("SG64_TEST_PAYLOAD_PATH"):
		var output := FileAccess.open(OS.get_environment("SG64_TEST_PAYLOAD_PATH"), FileAccess.WRITE)
		output.store_string(JSON.stringify(rpc._last_activity))
		output.close()
	session.stop()
	check(transport.sent[-1].action == BACKEND.STOP and transport.sent[-1].body.session == first.session, "stop only targets this game's session")
	var count: int = transport.sent.size()
	session.stop()
	check(transport.sent.size() == count, "repeated stop sends nothing")
	scene.free()
	print("Discord Android bridge: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
