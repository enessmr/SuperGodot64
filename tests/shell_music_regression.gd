extends Node3D
var checks := 0
var failures := 0
var mario: LibSM64Mario
var music: LevelGlobals

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _ready() -> void:
	_run.call_deferred()

func native_tick() -> LibSM64MarioState:
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
	mario._mario_interpolator.mario_state_current = pose
	mario._update_non_lerped_members_from_mario_state()
	return pose

func shell() -> KoopaShell3D:
	var actor := KoopaShell3D.new()
	var model := MeshInstance3D.new()
	model.mesh = BoxMesh.new()
	actor.add_child(model)
	actor.shell_mesh = model
	actor.stationary_at_spawn = true
	actor.position = mario.global_position - Vector3.UP * 0.43875632
	add_child(actor)
	actor.set_physics_process(false)
	actor.set_process(false)
	actor._mario = mario
	actor._surfaces_registered = true
	mario.velocity = Vector3.ZERO
	mario.action = KoopaShell3D.RIDING_SHELL_GROUND_ACTION as LibSM64.ActionFlags
	actor._update_riding_state()
	return actor

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	await get_tree().physics_frame
	music = LevelGlobals.new()
	add_child(music)
	music.play_level_music()
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position.y = 0.1
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "native Mario creates")
	if mario.id < 0:
		get_tree().quit(1)
		return
	for cap in [LibSM64.MARIO_WING_CAP, LibSM64.MARIO_METAL_CAP, LibSM64.MARIO_VANISH_CAP]:
		mario.teleport(Vector3(0, 0.1, 0))
		mario.action = LibSM64.ACT_FREEFALL
		mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
		mario.interact_cap(cap, 3.0)
		var cap_track := LibSM64.SEQ_EVENT_METAL_CAP if cap == LibSM64.MARIO_METAL_CAP else LibSM64.SEQ_EVENT_POWERUP
		check((LibSM64.get_current_background_music() & 0xFF) == cap_track, "cap music plays before mounting (cap %d)" % cap)
		music._cap_timer.start(20.0)
		var actor := shell()
		check(actor._shell_riding and music.shell_riding_music_active, "mounting gives shell ownership of music (cap %d)" % cap)
		check(LibSM64.get_current_background_music() == LevelGlobals.SHELL_MUSIC_SEQUENCE, "priority-4 shell music replaces cap music immediately (cap %d)" % cap)
		check(music._cap_timer.is_stopped(), "mounting cancels the Godot cap music timer")
		music._on_cap_timer_timeout()
		music.play_musik(cap)
		music.play_level_music()
		check(LibSM64.get_current_background_music() == LevelGlobals.SHELL_MUSIC_SEQUENCE, "stale cap timeout and level music requests cannot interrupt the ride")
		var uninterrupted := true
		var pose: LibSM64MarioState
		for frame in 150:
			pose = native_tick()
			uninterrupted = uninterrupted and LibSM64.get_current_background_music() == LevelGlobals.SHELL_MUSIC_SEQUENCE
		check((int(pose.flags) & cap) == 0, "native cap actually expires while riding (cap %d)" % cap)
		check(uninterrupted, "native cap fade and expiry never restart shell music (cap %d)" % cap)
		mario.interact_cap(cap, 3.0)
		pose = native_tick()
		check((int(pose.flags) & cap) != 0 and LibSM64.get_current_background_music() == LevelGlobals.SHELL_MUSIC_SEQUENCE, "cap pickup during ride grants power without replacing shell music")
		Input.action_press(mario.mario_inputs_button_z)
		actor._update_riding_state()
		Input.action_release(mario.mario_inputs_button_z)
		check(actor._shell_consumed and not music.shell_riding_music_active, "Z dismount consumes shell and relinquishes music")
		check((LibSM64.get_current_background_music() & 0xFF) == cap_track, "Z dismount restores the active cap theme (cap %d)" % cap)
		await get_tree().process_frame
		for frame in 150:
			pose = native_tick()
			music.update_cap_music(0 if (int(pose.flags) & cap) == 0 else 90, pose.flags)
		check(LibSM64.get_current_background_music() == LibSM64.SEQ_LEVEL_GRASS, "later cap expiry does not restart music after dismount")
	var purple_mission := Node.new()
	purple_mission.name = "PurpleCoinMission"
	add_child(purple_mission)
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 3.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "Purple Coin Wing Cap pickup starts its native theme immediately")
	native_tick()
	var wing_shell := shell()
	check((LibSM64.get_current_background_music() & 255) == (LevelGlobals.SHELL_MUSIC_SEQUENCE & 255), "shell ride replaces Wing Cap music")
	wing_shell._consume_ridden_shell()
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "dismount with Wing Cap restores its theme")
	music.update_cap_music(0, LibSM64.MARIO_NORMAL_CAP)
	purple_mission.free()
	await get_tree().process_frame
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario._cap_timer_ticks = 0
	var comet_player := AudioStreamPlayer.new()
	comet_player.name = "purple_comet"
	comet_player.stream = AudioStreamGenerator.new()
	add_child(comet_player)
	comet_player.play()
	check(comet_player.playing, "Purple Coin audio player starts")
	var comet_shell := shell()
	check(not comet_player.playing, "mounting a shell stops Purple Coin audio immediately")
	comet_shell._consume_ridden_shell()
	comet_player.free()
	var bonk_shell := shell()
	mario.action = LibSM64.ACT_SOFT_BONK
	bonk_shell._update_riding_state()
	check(bonk_shell._shell_consumed and LibSM64.get_current_background_music() == LibSM64.SEQ_LEVEL_GRASS, "bonk despawn stops shell music and restores level music")
	await get_tree().process_frame
	music.no_music = true
	music.play_shell_riding_music()
	check(LibSM64.get_current_background_music() == LibSM64.SEQ_LEVEL_GRASS, "no_music setting does not start shell music")
	music.stop_shell_riding_music()
	check(not music.shell_riding_music_active, "muted ride still clears its music ownership")
	mario.delete()
	LibSM64Global.terminate()
	print("SHELL MUSIC REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
