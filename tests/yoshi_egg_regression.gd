extends Node3D

func _ready() -> void:
	var egg := preload("res://models/yoshi_egg.tscn").instantiate() as YoshiEgg
	add_child(egg)
	var collision := egg.get_node("EggCollision") as MeshInstance3D
	assert(egg.get_node_or_null("AnimationPlayer") == null)
	var visual := egg.get_node("EggVisual") as Node3D
	var whole_shell := egg.get_node("EggVisual/Shell") as MeshInstance3D
	var cracked_shell := egg.get_node("EggVisual/CrackedShell") as MeshInstance3D
	var interior := egg.get_node("EggVisual/ShellInterior") as MeshInstance3D
	assert(whole_shell.visible)
	assert(not cracked_shell.visible and not interior.visible)
	assert(visual.scale.is_equal_approx(YoshiEgg.IDLE_SCALES[0]))
	assert(cracked_shell.mesh.get_faces().size() > 1500)
	egg._idle_time = 2.5 * YoshiEgg.IDLE_FRAME_DURATION
	egg._update_idle_scale()
	assert(visual.scale.is_equal_approx(YoshiEgg.IDLE_SCALES[2].lerp(YoshiEgg.IDLE_SCALES[3], 0.5)))
	egg._idle_time = 7.5 * YoshiEgg.IDLE_FRAME_DURATION
	egg._update_idle_scale()
	assert(visual.scale.is_equal_approx(YoshiEgg.IDLE_SCALES[7].lerp(YoshiEgg.IDLE_SCALES[0], 0.5)))
	await get_tree().create_timer(0.08).timeout
	assert(not egg.hatching and egg._idle_time > 7.5 * YoshiEgg.IDLE_FRAME_DURATION)
	var bounds := collision.mesh.get_aabb()
	assert(collision.is_in_group("libsm64_surface_objects"))
	assert(collision.mesh.get_faces().size() > 3000)
	assert(bounds.size.y > bounds.size.x and bounds.position.y >= -0.001)
	assert(egg.is_stomp(Vector3(0, 1.75, 0), Vector3(0, 1.5, 0), -2.0, -2.0))
	assert(not egg.is_stomp(Vector3(0, 1.5, 0), Vector3(0, 1.5, 0), 0.0, 0.0))
	assert(not egg.is_stomp(Vector3(2, 1.75, 0), Vector3(2, 1.5, 0), -2.0, -2.0))
	assert(not egg.is_stomp(Vector3(0, 0.6, 0), Vector3(0, 0.4, 0), -2.0, -2.0))
	assert(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"))
	assert(LibSM64Global.init())
	var handler := LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	handler.load_surface_object(collision)
	assert(handler.get_surface_object_id(collision) >= 0)
	assert(collision.get_node_or_null("_LibSM64ObjectCollision") is StaticBody3D)
	egg.yoshi_scene = preload("res://assets/yoshi.tscn")
	egg.scale = Vector3.ONE * 0.7
	egg.position = Vector3(3, 2, 1)
	var hatch_position := egg.global_position
	var mist := SM64ParticleSystem.ensure_for_node(self)
	egg._idle_time = 5.5 * YoshiEgg.IDLE_FRAME_DURATION
	egg._update_idle_scale()
	var stomp_scale := visual.scale
	egg._hatch()
	assert(egg.hatching and not egg.hatched)
	assert(get_node_or_null("Yoshi3D") == null)
	for i in 2:
		await get_tree().physics_frame
	assert(visual.scale.x < stomp_scale.x and visual.scale.x > 1.0)
	assert(visual.scale.y > stomp_scale.y and visual.scale.y < 1.0)
	for i in 4:
		await get_tree().physics_frame
	assert(visual.scale.is_equal_approx(Vector3.ONE))
	assert(egg.global_transform.basis.get_scale().is_equal_approx(Vector3.ONE * 0.7))
	assert(not whole_shell.visible and cracked_shell.visible and interior.visible)
	assert(not egg.hatched)
	for i in 3:
		await get_tree().physics_frame
	assert(mist.particles.size() == 20)
	for particle in mist.particles:
		assert(particle.behavior == "object_mist")
	var hatched_yoshi := get_node_or_null("Yoshi3D") as Yoshi3D
	assert(hatched_yoshi != null)
	assert(hatched_yoshi.global_position.distance_to(hatch_position) < 0.5)
	assert(hatched_yoshi.scale.is_equal_approx(Vector3.ONE))
	assert(hatched_yoshi.hatch_mount_delay > 0.0 and not hatched_yoshi.mounted)
	var hatch_sfx := get_node_or_null("YoshiModSfx") as AudioStreamPlayer3D
	assert(hatch_sfx != null and hatch_sfx.stream == preload("res://assets/audio/rideable_yoshi/egg_hatch.mp3"))
	for clip: AudioStream in [
		preload("res://assets/audio/rideable_yoshi/flutter.mp3"),
		preload("res://assets/audio/rideable_yoshi/flutter-short.mp3"),
		preload("res://assets/audio/rideable_yoshi/yoshi_hit.mp3")
	]:
		assert(YoshiModAudio.play_at(hatched_yoshi, clip) is AudioStreamPlayer3D)
	assert(get_node_or_null("ShellBurstWhite") == null)
	assert(get_node_or_null("ShellBurstGreen") == null)
	LibSM64Global.terminate()
	print("YOSHI_EGG_REGRESSION_PASS")
	get_tree().quit()
