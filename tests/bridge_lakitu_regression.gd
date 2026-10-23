extends Node3D
const BRIDGE = preload("res://assets/new_game_intro/bridge_lakitu.gd")
const RIG = preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.tscn")
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
	check(CustomGlobals.never_entered_castle, "new slot permits the first-visit bridge tutorial")
	check(BRIDGE.inside_bridge(Vector3(0, 810, -1000)), "bridge center is inside original bounds")
	for position in [Vector3(-544, 810, -1000), Vector3(545, 810, -1000), Vector3(0, 800, -1000), Vector3(0, 810, -2000), Vector3(0, 810, -177)]:
		check(not BRIDGE.inside_bridge(position), "strict trigger edge preserves Lakitu skip: " + str(position))
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = 7.6
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.position = Vector3(0, 8.2, -10)
	add_child(mario)
	var rig := RIG.instantiate()
	mario.add_child(rig)
	mario.camera = rig
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	rig.set_process(false)
	rig.set_physics_process(false)
	for i in 3:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	rig._initialize_native()
	rig._process(0)
	var bridge := BRIDGE.new()
	add_child(bridge)
	bridge.configure(mario, Transform3D.IDENTITY)
	bridge.set_process(false)
	bridge.set_physics_process(false)
	CustomGlobals.new_game_intro = true
	check(not bridge.can_trigger(), "bridge cannot interrupt Peach's intro")
	CustomGlobals.new_game_intro = false
	CustomGlobals.never_entered_castle = false
	check(not bridge.can_trigger(), "tutorial is disabled after entering the castle")
	CustomGlobals.never_entered_castle = true
	mario.action = LibSM64.ACT_JUMP
	check(not bridge.can_trigger(), "airborne actions do not trigger the tutorial")
	mario.action = LibSM64.ACT_IDLE
	check(bridge.can_trigger(), "grounded Mario on the bridge can trigger automatically")
	bridge.tick()
	check(bridge.state == BRIDGE.State.LOOK_UP and mario.play_mode == LibSM64Mario.PlayMode.PAUSED and rig._locked, "bridge interrupts Mario and owns the camera")
	var arrival_ticks := 0
	for i in 1500:
		bridge.tick()
		arrival_ticks += 1
		if is_instance_valid(bridge.dialog):
			break
	check(is_instance_valid(bridge.dialog), "descending Lakitu reaches Mario and opens his tutorial in bounded time")
	if not is_instance_valid(bridge.dialog):
		print("Bridge state ", bridge.state, " position ", bridge.actor.global_position, " speed ", bridge._speed)
		get_tree().quit(1)
		return
	check(bridge._music_started and bridge._speed == 0, "Lakitu's music starts on approach and he stops for the dialog")
	check(bridge.dialog.lines[0] == "Good afternoon. The", "bridge uses original dialog 34")
	check("\n".join(bridge.dialog.lines).contains(String.chr(0xe005)), "tutorial renders the original C-up button glyph")
	check(bridge.dialog._view.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "pixel dialog font uses nearest filtering")
	var previous: Dictionary = bridge._previous_pose
	var current: Dictionary = bridge._current_pose
	bridge.render_pose(0.5)
	check(bridge.actor.global_position.distance_to((previous.actor as Transform3D).origin.lerp(current.actor.origin, 0.5)) < 0.0001, "Lakitu interpolates between native-rate samples")
	var dialog = bridge.dialog
	dialog.set_process(false)
	for i in 600:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			break
	check(bridge.state == BRIDGE.State.LEAVE, "closing dialog sends Lakitu away")
	await get_tree().process_frame
	for i in 15:
		bridge.tick()
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL and not rig._locked, "camera returns smoothly and Mario regains control")
	check((rig._current_view.position as Vector3).distance_to(bridge._saved_eye) < 0.0001, "camera history preserves the returned view")
	check(not SaveManager.file_exists("d"), "bridge encounter does not create a save file")
	for i in 300:
		bridge.tick()
		if bridge.state == BRIDGE.State.DONE:
			break
	check(bridge.state == BRIDGE.State.DONE, "Lakitu departs and despawns")
	bridge.free()
	check(SaveManager.unlock_cap(0) and SaveManager.commit_pending_save(), "zero-star cap save is committed for existing-file check")
	CustomGlobals.start_game()
	check(not CustomGlobals.never_entered_castle, "saved zero-star file does not replay first-visit tutorial")
	SaveManager.delete_file("d")
	mario.delete()
	LibSM64Global.terminate()
	print("Bridge Lakitu: %d checks, %d failures, %d arrival ticks" % [checks, failures, arrival_ticks])
	get_tree().quit(1 if failures else 0)
