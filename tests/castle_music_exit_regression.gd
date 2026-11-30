extends Node3D

var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func pump_audio(ticks: int) -> float:
	var energy := 0.0
	for tick in ticks:
		var samples := LibSM64.audio_tick(0, 2200)
		if tick >= ticks - 4:
			for sample in samples:
				energy += sample.length_squared()
	return energy

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_LEVEL_GRASS)
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (4 << 8) | LibSM64.SEQ_EVENT_POWERUP | LibSM64.SEQ_VARIATION)
	LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV, LibSM64.SEQ_EVENT_CUTSCENE_COLLECT_STAR)
	check(pump_audio(20) > 0.001, "queued level, cap and jingle music produces audio")
	LibSM64.stop_all_music()
	check(LibSM64.get_current_background_music() == 0xFFFF, "all background music is cleared")
	check(pump_audio(90) < 0.000001, "level and environment music become silent")
	LibSM64.stop_background_music(LibSM64.SEQ_EVENT_POWERUP | LibSM64.SEQ_VARIATION)
	check(LibSM64.get_current_background_music() == 0xFFFF, "stopping old cap music cannot resume a queued track")
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_EVENT_POWERUP)
	LibSM64Global.terminate()
	check(LibSM64.get_current_background_music() == 0xFFFF, "global termination clears music even when the scene has no music cleanup")
	for path in ["res://assets/peachcastle.tscn", "res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Courtyard/Peach's Castle Courtyard/castle_courtyard.tscn"]:
		var scene := (load(path) as PackedScene).instantiate()
		add_child(scene)
		scene.lib_sm_64_mario.set_process(false)
		check(scene._libsm64_was_init, path + " initializes")
		LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (4 << 8) | LibSM64.SEQ_EVENT_METAL_CAP)
		LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV, LibSM64.SEQ_EVENT_SOLVE_PUZZLE)
		scene.queue_free()
		await get_tree().process_frame
		check(LibSM64.get_current_background_music() == 0xFFFF, path + " exit clears music")
	print("Castle music exit regression: ", checks, " checks, ", failures, " failures")
	get_tree().quit(1 if failures else 0)
