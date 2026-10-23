extends Node3D
const DOOR = preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Doors/Doors/door.tscn")
var checks := 0
var failures := 0
func _ready() -> void:
	_run.call_deferred()
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func close_dialog(dialog: CanvasLayer) -> void:
	dialog.set_process(false)
	for i in 600:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			return
	check(false, "door message closes")
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var objects := LibSM64SurfaceObjectsHandler.new()
	objects.name = "LibSM64SurfaceObjectsHandler"
	add_child(objects)
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	var camera := Node3D.new()
	mario.add_child(camera)
	mario.camera = camera
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	mario.action = LibSM64.ACT_IDLE
	var door = DOOR.instantiate()
	add_child(door)
	door.set_physics_process(false)
	await get_tree().process_frame
	# Every model is gated by default, even with enough stars and both keys.
	mario.stars_collected = 120
	SaveManager.active_save["castle_key"] = true
	var types := ["cabinet_door", "castle_door", "metal_door", "spooky_door", "H_M_C_door", "wood_door", "castle_star_door", "double_locked_door", "double_star_door"]
	for kind in types:
		for property in types:
			door.set(property, property == kind)
		await get_tree().process_frame
		door._door_text_shown = false
		check(door.full_game_required and not door.try_open(mario), "full-game gate blocks " + kind)
		var notice = door._locked_dialog
		check(" ".join(notice.lines.map(func(line): return line.strip_edges())) == "You will need to wait for the full game to unlock this door.", "every door shows the exact full-game notice")
		check(door._frame == -1 and mario.external_motion_controller == null and objects.get_surface_object_id(door._collision) >= 0, "notice keeps door closed and collision intact")
		close_dialog(notice)
		await get_tree().process_frame
		check(not door.try_open(mario) and get_tree().get_first_node_in_group("sm64_dialog") == null, "same door does not immediately repeat the notice")
	for property in types:
		door.set(property, property == "castle_door")
	await get_tree().process_frame
	door.full_game_required = false
	SaveManager.active_save.erase("castle_key")
	for requirement in [1, 3, 8, 30, 50, 70]:
		door.required_stars = requirement
		door._door_text_shown = false
		door._cooldown = 0.0
		mario.stars_collected = 0 if requirement == 1 else requirement - 2
		mario.teleport(Vector3(0, 0, 0.8))
		camera.position = Vector3(1, 2, 3)
		var before := camera.transform
		check(not door.try_open(mario), "locked star door does not open: %d" % requirement)
		var dialog = door._locked_dialog
		check(is_instance_valid(dialog) and dialog.dialog_id == {1:24, 3:25, 8:26, 30:27, 50:28, 70:29}[requirement], "star requirement selects exact decomp dialog")
		var text := "\n".join(dialog.lines)
		check(not text.contains("[%]"), "numeric substitution replaces native dialog variable")
		if requirement in [3, 8, 30, 50]:
			check(text.contains("2 more"), "message reports remaining stars rather than total")
		check(mario.play_mode == LibSM64Mario.PlayMode.PAUSED and objects.get_surface_object_id(door._collision) >= 0, "locked message pauses Mario and keeps collision")
		close_dialog(dialog)
		await get_tree().process_frame
		check(camera.transform == before and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "closing door message preserves camera and control")
		if requirement == 70:
			check(door.try_open(mario), "70-star endless-stairs door permits passage after its warning")
			door._finish()
		else:
			check(not door.try_open(mario) and get_tree().get_first_node_in_group("sm64_dialog") == null, "holding against same door does not repeat warning")
		mario.teleport(Vector3(30, 0, 30))
		door._cooldown = 0
		door._physics_process(0)
		check(not door._door_text_shown, "stepping away rearms door dialog as in interaction.c")
	door.required_stars = 0
	door.requires_key = true
	for key in [1, 2]:
		door.key_id = key
		SaveManager.active_save.erase("castle_key_1")
		SaveManager.active_save.erase("castle_key_2")
		for wrong_key in [false, true]:
			door._door_text_shown = false
			SaveManager.active_save["castle_key_%d" % (3-key)] = wrong_key
			check(not door.try_open(mario), "key door rejects missing matching key")
			check(door._locked_dialog.dialog_id == (23 if wrong_key else 22), "key door distinguishes no key from wrong key")
			close_dialog(door._locked_dialog)
			await get_tree().process_frame
		SaveManager.active_save["castle_key_%d" % key] = true
		check(door.try_open(mario), "matching key permits door entry")
		door._finish()
		door._cooldown = 0
	check(not SaveManager.file_exists("d"), "locked messages do not write a save file")
	door.free()
	mario.delete()
	LibSM64Global.terminate()
	print("Locked door dialogs: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
