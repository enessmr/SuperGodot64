extends Node3D

var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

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
	var music := LevelGlobals.new()
	add_child(music)
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	check(mario.id >= 0, "Mario creates")
	if mario.id < 0:
		get_tree().quit(1)
		return
	for cap in [LibSM64.MARIO_WING_CAP, LibSM64.MARIO_METAL_CAP, LibSM64.MARIO_VANISH_CAP]:
		for starting_cap in [true, false]:
			music.play_level_music()
			mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
			mario.teleport(Vector3(0, 0.1, 0))
			mario.action = LibSM64.ACT_FREEFALL
			if starting_cap:
				mario.flags = cap | LibSM64.MARIO_CAP_ON_HEAD
				mario.extend_cap(3.0)
				music.play_musik(cap)
			else:
				mario.interact_cap(cap, 3.0)
			for frame in 29:
				mario._tick()
			check(not music._cap_music_fading, "cap music stays full before the last two seconds")
			mario._tick()
			check(mario._cap_timer_ticks == 60 and music._cap_music_fading, "cap music fades at 60 remaining ticks (cap %d, entry %s)" % [cap, starting_cap])
			for frame in 60:
				mario._tick()
			check(mario._cap_timer_ticks == 0 and not music._cap_music_fading, "fade ends with cap expiry")
			check(LibSM64.get_current_background_music() == LibSM64.SEQ_LEVEL_GRASS, "cap expiry restores level music")
	# A dialogue pause must also pause the music countdown.
	mario.flags = LibSM64.MARIO_VANISH_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.extend_cap(3.0)
	music.play_musik(LibSM64.MARIO_VANISH_CAP)
	for frame in 120:
		mario._advance_cap_timer(mario.flags, LibSM64.ACT_READING_NPC_DIALOG)
		music.update_cap_music(mario._cap_timer_ticks, mario.flags)
	check(mario._cap_timer_ticks == 90 and not music._cap_music_fading, "dialogue pauses cap and music countdown together")
	music.play_shell_riding_music()
	music.update_cap_music(60, mario.flags)
	music.update_cap_music(0, LibSM64.MARIO_NORMAL_CAP)
	check(not music._cap_music_fading and LibSM64.get_current_background_music() == LevelGlobals.SHELL_MUSIC_SEQUENCE, "cap fade and expiry preserve shell music")
	# Mix actual audio: a 60-update fade goes silent long before this window.
	music.stop_shell_riding_music()
	music.play_musik(LibSM64.MARIO_METAL_CAP)
	for frame in 20:
		LibSM64.audio_tick(0, 2200)
	music.update_cap_music(60, LibSM64.MARIO_METAL_CAP)
	var middle_energy := 0.0
	for frame in 30:
		var samples := LibSM64.audio_tick(0, 2200)
		if frame >= 15:
			for sample in samples:
				middle_energy += sample.length_squared()
	check(middle_energy > 0.01, "decomp fade remains audible midway through its volume ramp")
	var tail_energy := 0.0
	for frame in 70:
		var samples := LibSM64.audio_tick(0, 2200)
		if frame >= 65:
			for sample in samples:
				tail_energy += sample.length_squared()
	check(tail_energy < 0.00001, "decomp fade eventually reaches silence")
	# Purple Coin music crosses the native mixer and Godot streaming players.
	LibSM64.stop_all_music()
	var mission := Node.new()
	mission.name = "PurpleCoinMission"
	add_child(mission)
	var comet := AudioStreamPlayer.new()
	comet.name = "purple_comet"
	comet.stream = AudioStreamGenerator.new()
	add_child(comet)
	comet.play()
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.action = LibSM64.ACT_IDLE
	LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV, LibSM64.SEQ_EVENT_SOLVE_PUZZLE)
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET and not comet.playing, "Wing Cap immediately replaces the comet stream")
	var jingle_energy := 0.0
	for frame in 10:
		for sample in LibSM64.audio_tick(0, 2200):
			jingle_energy += sample.length_squared()
	check(jingle_energy > 0.01, "switching to Flying Mario preserves environment jingles")
	mario._tick()
	music.update_cap_music(30, mario.flags)
	check(music._cap_music_fading, "Wing Cap fades during the final cap ticks")
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "a replacement Wing Cap restores the native theme")
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "repeat Wing Cap pickups do not layer native music")
	mario._tick()
	mario.interact_cap(LibSM64.MARIO_VANISH_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_EVENT_POWERUP, "last Vanish pickup replaces Wing Cap music")
	mario._tick()
	mario.interact_cap(LibSM64.MARIO_METAL_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_METAL_CAP_PURPLE_COMET, "Metal Cap replaces Wing Cap")
	mario._tick()
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "last Wing pickup replaces Metal Cap music")
	mario._tick()
	mario.interact_cap(LibSM64.MARIO_METAL_CAP, 5.0)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_METAL_CAP_PURPLE_COMET, "last Metal pickup replaces Wing Cap music")
	music.play_shell_riding_music()
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 5.0)
	music.stop_shell_riding_music(mario)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "last pickup during shell ride selects music on dismount")
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.interact_cap(LibSM64.MARIO_WING_CAP, 5.0)
	mario._tick()
	check(mario.collect_star(true, 1, 1), "star collection begins while Flying Mario plays")
	check((LibSM64.get_current_background_music() & 255) != LibSM64.SEQ_WING_CAP_PURPLE_COMET and not comet.playing, "star collection stops both music players")
	music.update_cap_music(100, LibSM64.MARIO_WING_CAP)
	check((LibSM64.get_current_background_music() & 255) != LibSM64.SEQ_WING_CAP_PURPLE_COMET, "cap updates cannot restart music during star collection")
	mario._collecting_star = false
	music.play_musik(LibSM64.MARIO_WING_CAP)
	check((LibSM64.get_current_background_music() & 255) == LibSM64.SEQ_WING_CAP_PURPLE_COMET, "no-exit star completion can restore the cap theme")
	LibSM64.stop_all_music()
	music.no_music = true
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.interact_cap(LibSM64.MARIO_VANISH_CAP, 5.0)
	check(LibSM64.get_current_background_music() == 0xFFFF, "no_music suppresses native cap pickup music too")
	comet.free()
	mission.free()
	music.queue_free()
	await get_tree().process_frame
	mario.delete()
	LibSM64Global.terminate()
	print("CAP MUSIC REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
