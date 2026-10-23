extends Node

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "audio fixture loads ROM")
	check(LibSM64Global.init(), "native audio initializes")
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_LEVEL_GRASS)
	var energy := 0.0
	var peak := 0.0
	for tick in 20:
		var frames := LibSM64.audio_tick(0, 2200)
		check(frames.size() == 1088, "native audio produces complete stereo blocks")
		for sample in frames:
			energy += sample.length_squared()
			peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	check(energy > 0.01 and peak <= 1.0, "native music produces normalized PCM")
	var player := LibSM64AudioStreamPlayer.new()
	add_child(player)
	var stream := player.stream as AudioStreamGenerator
	check(stream != null and stream.mix_rate == 32000.0 and is_equal_approx(stream.buffer_length, 0.25), "Godot uses a 32 kHz bounded audio buffer")
	player.play()
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	var capacity := playback.get_frames_available()
	await get_tree().process_frame
	await get_tree().process_frame
	check(capacity - playback.get_frames_available() > 2000, "playback starts with enough PCM to absorb frame jitter")
	var initial_skips := playback.get_skips()
	await get_tree().create_timer(1.0).timeout
	check(playback.get_skips() == initial_skips, "steady playback has no underruns")
	OS.delay_msec(50)
	await get_tree().process_frame
	await get_tree().process_frame
	check(playback.get_skips() == initial_skips, "prebuffer absorbs a 50 ms frame stall")
	OS.delay_msec(250)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	var queued := capacity - playback.get_frames_available()
	check(queued > 0 and queued < 5500, "long stalls recover without excessive queued audio")
	player.stop()
	await get_tree().create_timer(0.1).timeout
	player.play()
	var restarted := player.get_stream_playback() as AudioStreamGeneratorPlayback
	var restart_capacity := restarted.get_frames_available()
	await get_tree().process_frame
	await get_tree().process_frame
	check(restarted != playback and restart_capacity - restarted.get_frames_available() > 2000, "stop/play primes a fresh playback without stale time debt")
	player.stop()
	player.queue_free()
	LibSM64Global.terminate()
	print("Godot audio buffering: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
