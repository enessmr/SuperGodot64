extends Node3D

func _ready() -> void:
	var variant := OS.get_environment("SM64_POSITIONED_SOUND_CASE")
	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	if variant.begins_with("far") or variant == "legacy_far":
		camera.position = Vector3(1200, 500, -800)
	if variant == "far_rotated":
		camera.rotation.y = PI / 2.0
	await get_tree().process_frame
	LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64")
	LibSM64Global.init()
	var relative := Vector3(2, 0, -4)
	if variant == "left":
		relative.x = -2
	if variant == "distant":
		relative *= 100
	if variant == "legacy_far":
		camera.clear_current()
	LibSM64.play_sound(LibSM64.SOUND_GENERAL_COIN, camera.global_transform * relative, 1.0)
	var pcm := PackedByteArray()
	var energy := Vector2.ZERO
	for tick in 20:
		var frames := LibSM64.audio_tick(0, 2200)
		pcm.append_array(frames.to_byte_array())
		for sample in frames:
			energy.x += sample.x * sample.x
			energy.y += sample.y * sample.y
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(pcm)
	print("POSITIONED_SOUND_RESULT " + JSON.stringify({"case": variant, "hash": hash.finish().hex_encode(), "left": energy.x, "right": energy.y}))
	LibSM64Global.terminate()
	get_tree().quit()
