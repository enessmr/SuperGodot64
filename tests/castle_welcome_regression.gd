extends Node3D
const WELCOME = preload("res://assets/castle_welcome.gd")
const DIALOG = preload("res://assets/sm64_dialog.gd")
var checks := 0
var failures := 0
var completions := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func welcome_for(mario: LibSM64Mario) -> Node:
	var welcome := WELCOME.new()
	add_child(welcome)
	welcome.configure(mario)
	welcome.set_process(false)
	welcome.completed.connect(func(): completions += 1)
	return welcome
func close_dialog(dialog: CanvasLayer) -> void:
	dialog.set_process(false)
	for i in 600:
		dialog._confirm = true
		dialog._tick()
		if dialog.state == DIALOG.State.CLOSED:
			return
	check(false, "welcome closes in bounded time")
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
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
	var mario := LibSM64Mario.new()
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
	await get_tree().process_frame
	# Positions must not restrict the greeting to the front door or main floor.
	for position in [Vector3(8, 7, 13), Vector3(-30, -25, 48)]:
		SaveManager.delete_file("d")
		SaveManager.select_file("d")
		CustomGlobals.start_game()
		floor_mesh.position = position - Vector3.UP * 0.5
		handler.load_static_surfaces()
		mario.teleport(position)
		mario.action = LibSM64.ACT_IDLE
		var welcome := welcome_for(mario)
		CustomGlobals.transition.start("circle", 2, Color.BLACK, true)
		check(not welcome.try_show() and CustomGlobals.castle_welcome_pending, "arrival fade delays greeting without consuming it")
		CustomGlobals.transition.step()
		CustomGlobals.transition.step()
		var arrival := Node.new()
		add_child(arrival)
		mario.external_motion_controller = arrival
		check(not welcome.try_show(), "door arrival finishes before Bowser interrupts")
		mario.external_motion_controller = null
		arrival.free()
		var other := DIALOG.new()
		add_child(other)
		other.show_message(mario, "Other dialog")
		check(not welcome.try_show(), "welcome waits for existing dialog")
		close_dialog(other)
		await get_tree().process_frame
		check(not welcome.try_show(), "automatic welcome waits eight native frames after arrival")
		check(mario.action == LibSM64.ACT_WAITING_FOR_DIALOG and mario.dialog_look_up, "first-arrival greeting locks Mario in the look-up pose")
		var held_position := mario.global_position
		Input.action_press(mario.mario_inputs_stick_right)
		for i in 8:
			mario._tick()
			mario._update_non_lerped_members_from_mario_state()
		Input.action_release(mario.mario_inputs_stick_right)
		check(mario.global_position.distance_to(held_position) < 0.001, "Mario cannot move before the first Bowser greeting")
		camera.position = Vector3(1, 2, 3)
		var camera_before := camera.transform
		check(is_instance_valid(welcome.dialog) and welcome.dialog.dialog_id == 21, "first arrival opens Bowser greeting at " + str(position))
		check(welcome.dialog.lines == ["Welcome.", "No one's home!", "Now scram--", "and don't come back!", "Gwa ha ha!"], "original US dialog 21 text is used")
		check(welcome.dialog.dialog_id == 21, "welcome uses shared Bowser dialog speaker handling")
		check(not CustomGlobals.castle_welcome_pending and SaveManager.active_save.castle_welcome_seen, "successful display consumes the first-entry flag")
		check(not welcome.try_show() and not SaveManager.file_exists("d"), "greeting cannot repeat or create an empty save")
		var before := completions
		close_dialog(welcome.dialog)
		check(completions == before + 1 and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "completion resumes Mario and releases castle music once")
		check(not mario.dialog_look_up, "Bowser greeting restores Mario's normal head pose")
		check(camera.transform == camera_before, "closing welcome preserves the camera view")
		await get_tree().process_frame
		var reentry := welcome_for(mario)
		check(not reentry.try_show(), "another entrance or floor cannot replay Bowser's greeting")
		reentry.free()
		check(SaveManager.unlock_cap(0) and SaveManager.commit_pending_save(), "normal cap save commits progress")
		SaveManager.select_file("d")
		CustomGlobals.start_game()
		check(not CustomGlobals.castle_welcome_pending, "saved greeting remains consumed after reloading the slot")
	# A confirmed file save suppresses the welcome even before first entry.
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
	check(CustomGlobals.castle_welcome_pending, "new unsaved file enables Bowser's greeting")
	SaveManager.commit_pending_save()
	check(CustomGlobals.castle_welcome_pending, "commit with no pending progress does not consume the greeting")
	SaveManager.unlock_cap(0)
	check(CustomGlobals.castle_welcome_pending, "staging progress alone does not suppress Bowser")
	SaveManager.commit_pending_save()
	check(not CustomGlobals.castle_welcome_pending, "successful save suppresses Bowser immediately in CustomGlobals")
	var saved_reentry := welcome_for(mario)
	for i in 8: saved_reentry._arrival_tick()
	check(not saved_reentry.try_show(), "saved file cannot trigger Bowser on the next castle entry")
	saved_reentry.free()
	check(SaveManager.load_file("d").castle_welcome_seen, "successful save persists the no-welcome state")
	SaveManager.select_file("d")
	CustomGlobals.start_game()
	check(not CustomGlobals.castle_welcome_pending, "saved file skips Bowser after reloading")
	SaveManager.active_save.erase("castle_welcome_seen")
	SaveManager.save_file("d", SaveManager.active_save)
	CustomGlobals.start_game()
	check(not CustomGlobals.castle_welcome_pending, "legacy existing saves preserve decomp first-visit behavior")
	SaveManager.delete_file("d")
	mario.delete()
	LibSM64Global.terminate()
	print("Castle welcome: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
