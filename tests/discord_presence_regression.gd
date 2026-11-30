extends SceneTree
const SESSION = preload("res://addons/discord-rpc-gd/presence_session.gd")
const CONFIG = preload("res://addons/discord-rpc-gd/presence_config.gd")
var checks := 0
var failures := 0
class FakeRPC extends RefCounted:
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
	var refreshes := 0
	var callbacks := 0
	var disconnects := 0
	var working := true
	func get_is_discord_working() -> bool: return working
	func refresh() -> void: refreshes += 1
	func run_callbacks() -> void: callbacks += 1
	func clear(_keep_connection: bool) -> void: disconnects += 1
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		push_error(message)
		failures += 1
func _initialize() -> void:
	var config = CONFIG.new()
	var session = SESSION.new()
	var rpc = FakeRPC.new()
	session.backend = rpc
	session.update(config, false, null)
	session.tick()
	check(rpc.app_id == 0 and rpc.callbacks == 0, "unconfigured presence never initializes SDK")
	config.application_id = "123"
	config.editor_enabled = true
	session.update(config, true, null)
	check(rpc.state == "Editing" and rpc.refreshes == 1, "editor with no scene uses fallback text")
	session.update(config, true, null)
	check(rpc.refreshes == 1, "identical activity does not spam refresh")
	var scene := Node.new()
	scene.scene_file_path = "res://models/yoshi.blend"
	session.update(config, true, scene)
	check(rpc.state == "Editing: yoshi", "imported model resource path is safe")
	scene.scene_file_path = "res://scripts/controller.gd"
	session.update(config, true, scene)
	check(rpc.state == "Editing: controller", "script path is treated as text")
	scene.scene_file_path = "res://images/preview.png"
	session.update(config, true, scene)
	check(rpc.state == "Editing: preview", "texture path is treated as text")
	scene.free()
	check(SESSION.scene_name(scene).is_empty(), "freed scene is guarded")
	session.update(config, true, scene)
	check(rpc.state == "Editing", "closing scene restores safe fallback")
	config.editor_state = "界🍄".repeat(160)
	session.update(config, true, null)
	check(rpc.state.to_utf8_buffer().size() <= 127 and not rpc.state.contains("�"), "Unicode stays valid within SDK byte limit")
	session.update(config, false, null, "Riding Yoshi", "Castle Grounds")
	check(rpc.details == "Riding Yoshi" and rpc.state == "Castle Grounds", "game activity overrides are configurable")
	session.tick()
	check(rpc.callbacks == 1, "connected SDK callbacks are serviced")
	config.game_enabled = false
	session.update(config, false, null)
	session.tick()
	check(rpc.disconnects == 1 and rpc.callbacks == 1, "disabling disconnects and stops callbacks")
	session.stop()
	check(rpc.disconnects == 1, "repeated shutdown is harmless")
	config.game_enabled = true
	session.update(config, false, null)
	check(rpc.refreshes > 1, "re-enabling reconnects")
	session.stop()
	rpc.working = false
	var offline = SESSION.new()
	offline.backend = rpc
	var prior: int = rpc.refreshes
	offline.update(config, false, null)
	offline.tick()
	check(rpc.refreshes == prior, "Discord unavailable skips activity and callbacks")
	# All scene changes use a fake backend; never publish test activity.
	rpc.working = true
	var scenes = SESSION.new()
	scenes.backend = rpc
	var scene_config = CONFIG.new()
	scene_config.application_id = "1544689931560026183"
	scene_config.large_image = "game"
	var current := Node.new()
	for entry in [
		["bob_omb_battlefield", "bob_omb_battlefield", "Bob-omb Battlefield"],
		["castle_courtyard", "eternal_luigi_place", "Castle Courtyard"],
		["file_select", "file_select_dc", "File Select"],
		["peach_castle", "peach_castle_dc", "Peach's Castle Grounds"],
		["castle_interior", "peach_interior_1f_dc", "Peach's Castle — First Floor"],
		["title_screen", "mario_head", "Mario Head"],
		["intro_logo", "title_screen", "Title Screen"],
	]:
		current.scene_file_path = "res://test/%s.tscn" % entry[0]
		scenes.update(scene_config, false, current)
		check(rpc.large_image == entry[1] and rpc.large_image_text == entry[2] and rpc.state == "Exploring: " + entry[2], "scene text and image: " + entry[0])
	check(rpc.app_id == 1544689931560026183, "application ID reaches SDK exactly, without float rounding")
	current.scene_file_path = "res://test/custom_level.tscn"
	scenes.update(scene_config, false, current)
	check(rpc.large_image == "game" and rpc.state == "Exploring: Custom Level", "unknown scene restores fallback image and readable text")
	current.scene_file_path = "res://test/castle_courtyard.tscn"
	scene_config.automatic_scene_images = false
	scenes.update(scene_config, false, current)
	check(rpc.large_image == "game", "automatic scene images are configurable")
	scene_config.editor_enabled = true
	scenes.update(scene_config, true, current)
	check(rpc.large_image == "game" and rpc.state == "Editing: castle_courtyard", "editor presence preserves separate editor settings")
	scenes.stop()
	var reconnects: int = rpc.refreshes
	scenes.update(scene_config, true, current)
	check(rpc.refreshes == reconnects + 1, "editor can reconnect after yielding presence to the game")
	for display_type in [0, 1, 2]:
		scenes.update(scene_config, false, current, "Riding Yoshi", "Castle Courtyard", display_type)
		check(rpc.details == "Riding Yoshi" and rpc.state == "Castle Courtyard" and rpc.status_display_type == display_type, "member-list type %d leaves card lines fixed" % display_type)
	var loader = load("res://addons/discord-rpc-gd/nodes/discord_autoload.gd").new()
	loader.load_settings()
	check(loader.line_cycling, "cycling defaults on in a fresh profile")
	loader.set_line_cycling(false)
	loader.set_cycle_line(1, false)
	loader.set_cycle_interval(3.05)
	var restored = load("res://addons/discord-rpc-gd/nodes/discord_autoload.gd").new()
	restored.load_settings()
	check(not restored.line_cycling and not restored.cycle_lines[1] and is_equal_approx(restored.cycle_interval, 3.05), "cycling, selected fields, and interval survive reload")
	loader.set_line_cycling(true)
	loader._advance_cycle(3.04)
	check(loader._cycle_phase == 0, "holds the selected display until interval elapses")
	loader._advance_cycle(0.02)
	check(loader._cycle_phase == 2, "cycles past unselected status to details")
	loader._advance_cycle(3.05)
	check(loader._cycle_phase == 0, "cycles back to title")
	loader.set_line_cycling(false)
	loader._advance_cycle(100.0)
	check(loader._cycle_phase == 0, "disabled cycling holds selected member-list field")
	loader.set_cycle_line(0, false)
	loader.set_cycle_line(2, false)
	check(loader.cycle_lines == [false, false, true], "cannot deselect the last member-list field")
	loader.set_cycle_interval(-5)
	check(loader.cycle_interval == 3.0, "interval minimum is 3 seconds")
	loader.set_cycle_interval(500)
	check(loader.cycle_interval == 240.0, "interval maximum is 240 seconds")
	var controls = load("res://assets/touch_controls.gd")
	check(is_equal_approx(controls.rpc_interval_step(false, true, false), 0.05), "normal interval step is 0.05")
	check(is_equal_approx(controls.rpc_interval_step(true, true, false), 0.5) and is_equal_approx(controls.rpc_interval_step(true, false, true), 0.5), "L plus either input steps by 0.5")
	check(is_equal_approx(controls.rpc_interval_step(true, true, true), 1.0), "L plus both inputs steps by 1.0")
	var stick = load("res://assets/touch_control.gd").new()
	for degree in range(0, 360, 5):
		var direction := Vector2.RIGHT.rotated(deg_to_rad(degree))
		check(is_equal_approx(stick._octagon_limit(direction * 2).length(), 1.0), "extended stick full strength at %d degrees" % degree)
	check(is_zero_approx(stick._octagon_limit(Vector2.ZERO).length()) and stick._octagon_limit(Vector2(0.1, 0)).length() < 0.2, "stick retains neutral and walking input")
	stick.free()
	loader.set_cycle_line(0, true)
	loader.set_cycle_line(1, true)
	loader.set_line_cycling(true)
	loader.set_cycle_interval(15)
	loader.free()
	restored.free()
	scenes.stop()
	current.free()
	# Probe the installed extension without creating a Discord connection.
	check(Engine.has_singleton("DiscordRPC"), "provided native extension is loaded")
	var native := Engine.get_singleton("DiscordRPC")
	check(native.has_method("refresh") and native.has_method("clear") and native.has_method("run_callbacks"), "native backend API matches wrapper")
	print("Discord presence: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
