extends SceneTree

const TITLE := "res://assets/title_screen/title_screen.tscn"
const LOGO := "res://models/Nintendo 64 - Super Mario 64 - Miscellaneous - Logo/Logo/intro_logo.tscn"
const FILE_SELECT := "res://assets/file_select/file_select.tscn"
const CASTLE := "res://assets/peach_castle.tscn"

class DelayedLoader extends Node:
	var underlying: Node
	func request(path: String) -> Error:
		return underlying.request(path)
	func fetch(path: String) -> PackedScene:
		if path == FILE_SELECT:
			for frame in 12:
				await get_tree().process_frame
		return await underlying.fetch(path)

func _initialize() -> void:
	_run.call_deferred()

func _wait_for_scene(path: String, frames := 600) -> bool:
	for frame in frames:
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Use an isolated XDG_DATA_HOME under /tmp.")
		quit(1)
		return
	if not LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"):
		push_error("ROM failed to load")
		quit(1)
		return
	var from_logo := "--from-logo" in OS.get_cmdline_user_args()
	var packed := load(LOGO if from_logo else TITLE) as PackedScene
	if packed == null:
		push_error("Front end scene failed to load")
		quit(1)
		return
	var first_scene := packed.instantiate()
	root.add_child(first_scene)
	current_scene = first_scene
	await process_frame
	if from_logo:
		first_scene.frame = 91
		first_scene.frame_timer = first_scene.FRAME_TIME * 3.0
		first_scene.playing = true
		first_scene._process(0.0)
		if not await _wait_for_scene(TITLE):
			push_error("Logo to Mario Head stalled")
			quit(1)
			return
		var title_id := current_scene.get_instance_id()
		for frame in 12:
			await physics_frame
		if current_scene == null or current_scene.get_instance_id() != title_id:
			push_error("Logo finish scheduled a second scene change")
			quit(1)
			return
		print("PASS: Logo changes to Mario Head once")
	var title := current_scene
	if not title._initialized:
		push_error("Title failed to initialize")
		quit(1)
		return
	if "--immediate-start" in OS.get_cmdline_user_args():
		title._intro_ticks = 0
	else:
		while title._intro_ticks > 0:
			await physics_frame
	title._loading = true
	root.get_node("CustomGlobals").change_scene_with_transition("res://tests/missing_front_end_scene.tscn", "color", 16, Color.WHITE)
	if title._loading:
		push_error("Title stayed locked after a failed scene request")
		quit(1)
		return
	print("PASS: Title recovers from failed scene request")
	var globals := root.get_node("CustomGlobals")
	var original_loader: Node = globals.scene_loader
	var delayed_loader := DelayedLoader.new()
	delayed_loader.underlying = original_loader
	globals.add_child(delayed_loader)
	globals.scene_loader = delayed_loader
	# Exercise the earliest allowed Start, including while the intro reveal runs.
	var start := InputEventKey.new()
	start.keycode = KEY_ENTER
	start.pressed = true
	title._input(start)
	var title_ticks: int = title._menu_ticks
	for frame in 10:
		await process_frame
		if globals.transition.kind == "color" and globals.transition.active and not globals.transition.opening:
			push_error("White cover began before file select finished loading")
			quit(1)
			return
	if title._menu_ticks <= title_ticks:
		push_error("Mario Head animation stopped while file select loaded")
		quit(1)
		return
	print("PASS: Mario Head stays visible during a delayed file-select load")
	if not await _wait_for_scene(FILE_SELECT):
		push_error("Mario Head to File Select stalled")
		quit(1)
		return
	print("PASS: Mario Head to File Select")
	globals.scene_loader = original_loader
	delayed_loader.queue_free()
	for frame in 40:
		await physics_frame
	if root.get_node("CustomGlobals").transition.rect.visible:
		push_error("File Select remained behind the white transition overlay")
		quit(1)
		return
	print("PASS: File Select white reveal clears")
	var menu := current_scene
	if not menu._libsm64_was_init:
		push_error("File Select failed to initialize")
		quit(1)
		return
	menu.castle_scene = "res://tests/missing_front_end_scene.tscn"
	menu._select_file("a")
	for frame in 50:
		if not menu._loading:
			break
		await physics_frame
	if menu._loading:
		push_error("File Select stayed locked after a failed castle request")
		quit(1)
		return
	print("PASS: File Select recovers from failed castle request")
	menu.castle_scene = CASTLE
	menu._select_file("a")
	if not await _wait_for_scene(CASTLE):
		push_error("File Select to Peach's Castle Grounds stalled")
		quit(1)
		return
	print("PASS: File Select to Peach's Castle Grounds")
	for frame in 40:
		await physics_frame
	if root.get_node("CustomGlobals").transition.rect.visible:
		push_error("Castle remained behind the white transition overlay")
		quit(1)
		return
	print("PASS: Castle white reveal clears")
	quit(0)
