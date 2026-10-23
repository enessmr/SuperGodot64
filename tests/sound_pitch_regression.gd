extends Node
func _ready() -> void:
	var failures := 0
	var checks := 0
	for method in ClassDB.class_get_method_list("LibSM64", true):
		if method.name in ["play_sound", "play_sound_global"]:
			checks += 1
			var positioned: bool = method.name == "play_sound"
			var defaults := [1.0, 0] if positioned else [1.0]
			var pitch_index := -2 if positioned else -1
			if method.args[pitch_index].name != "pitch" or method.default_args != defaults:
				failures += 1
				push_error("SFX methods must expose pitch with default 1.0")
	LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64")
	LibSM64Global.init()
	# Existing calls still work alongside optional pitch on both methods.
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, Vector3.ZERO)
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, Vector3.ZERO, 0.5)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_BUZZ)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_BUZZ, 2.0)
	var energy := 0.0
	for frame in 20:
		for sample in LibSM64.audio_tick(0, 2200):
			energy += sample.length_squared()
	checks += 1
	if energy <= 0.01:
		failures += 1
		push_error("pitched SFX must reach Godot's audio samples")
	LibSM64Global.terminate()
	print("Godot sound pitch: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
