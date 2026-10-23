extends Node

var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _capture(kind: String) -> void:
	LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64")
	LibSM64Global.init()
	var pcm := PackedByteArray()
	var energy := 0.0
	for tick in 60:
		if kind == "global":
			LibSM64.play_sound_global(LibSM64.SOUND_AIR_BOBOMB_LIT_FUSE)
		else:
			LibSM64.play_sound(LibSM64.SOUND_AIR_BOBOMB_LIT_FUSE, Vector3.ZERO, 1.0, 42 if kind == "stable" else 0)
		var frames := LibSM64.audio_tick(0, 2200)
		pcm.append_array(frames.to_byte_array())
		for sample in frames:
			energy += sample.length_squared()
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(pcm)
	print("FUSE_PCM " + JSON.stringify({"hash": hash.finish().hex_encode(), "energy": energy}))
	LibSM64Global.terminate()
	get_tree().quit()

func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	if not arguments.is_empty():
		_capture(arguments[0])
		return
	var captures := {}
	for kind in ["global", "stable", "transient"]:
		var output := []
		var result := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--audio-driver", "Dummy", "res://tests/fuse_sound_regression.tscn", "--", kind], output, true)
		check(result == 0, "fuse audio capture exits successfully")
		for line in str(output[0]).split("\n"):
			if line.begins_with("FUSE_PCM "):
				captures[kind] = JSON.parse_string(line.trim_prefix("FUSE_PCM "))
	check(captures.size() == 3, "all fuse audio cases produce PCM")
	if captures.size() == 3:
		check(captures.stable.energy > 0.01, "stable fuse source produces audible PCM")
		check(captures.stable.hash == captures.global.hash, "per-object fuse source matches the decomp's stable-source playback exactly")
		check(captures.stable.hash != captures.transient.hash, "regression detects repeated fresh sources restarting and overlapping fuse audio")
	print("Fuse audio: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
