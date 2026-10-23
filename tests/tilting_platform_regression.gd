extends Node3D

const LEVEL = preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn")
var failures := 0
var checks := 0
var platform: AnimatableBody3D
var surface: MeshInstance3D
var mario: LibSM64Mario
var handler: LibSM64SurfaceObjectsHandler
var tilt_sounds: Array[int] = []

func _ready() -> void:
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: " + message)

func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func _hit_at(z: float) -> Dictionary:
	var at := surface.to_global(Vector3(0, 0, z))
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 10, at + Vector3.DOWN * 10,
			LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	return PhysicsSpaceQuery3D.intersect_ray(surface, query)

func _stand_at(z: float) -> void:
	mario.set_physics_process(true)
	var hit := _hit_at(z)
	check(not hit.is_empty(), "platform collision exists at z=" + str(z))
	if not hit.is_empty():
		mario.teleport(hit.position + Vector3.UP * 0.02)
		mario.velocity = Vector3.ZERO
		mario.action = LibSM64.ACT_IDLE
	await _ticks(4)

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "test ROM loads")
	check(LibSM64Global.init(), "libsm64 initializes")
	# Extract the real level platform, including its mesh, collision and transforms.
	var level := LEVEL.instantiate()
	var assembly := level.get_node("Tilting Platform") as Node3D
	level.remove_child(assembly)
	level.free()
	assembly.position = Vector3.ZERO
	add_child(assembly)
	platform = assembly as AnimatableBody3D
	platform.sound_played.connect(func(sound_id: int) -> void: tilt_sounds.append(sound_id))
	platform._tilt_velocity = 10.0 * platform.ANGLE_UNIT / platform.SOUND_TICK
	platform._play_movement_sound()
	check(tilt_sounds.is_empty(), "seesaw is silent at the decomp's ten-angle-unit velocity threshold")
	platform._tilt_velocity *= 1.1
	platform._play_movement_sound()
	check(tilt_sounds == [LibSM64.SOUND_ENV_BOAT_ROCKING1], "moving seesaw plays the decomp's boat rocking sound above the velocity threshold")
	platform._tilt_velocity = 0.0
	check(platform != null and platform.get_child_count() == 2,
		"platform is one animatable body with only mesh and collision children")
	check(platform.get_script().get_instance_base_type() == platform.get_class(),
		"platform script matches its scene node type")
	surface = platform.get_node("meshMesh0_1")
	handler = LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	handler.load_surface_object(surface)
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.camera = Node3D.new()
	add_child(mario.camera)
	add_child(mario)
	mario.set_process(false)
	await _ticks(2)
	var initial_hit := _hit_at(0)
	mario.global_position = initial_hit.position + Vector3.UP * 0.02
	mario.create()
	check(mario.id >= 0, "Mario spawns on platform")
	var pivot := platform.global_position
	await _stand_at(4)
	await _ticks(maxi(80, ceili(0.4 / platform.max_tilt_speed * Engine.physics_ticks_per_second)))
	check(platform._tilt > 0.15, "positive end lowers under Mario")
	check(tilt_sounds.size() > 1, "actual tilting motion refreshes its continuous sound")
	check(absf(platform._tilt) <= platform.max_tilt, "tilt remains within maximum")
	check(platform.global_position.distance_to(pivot) < 0.0001, "pivot stays fixed")
	var feet: Vector3 = mario._mario_interpolator.mario_state_current.position
	var hit := PhysicsSpaceQuery3D.intersect_ray(mario, PhysicsRayQueryParameters3D.create(feet + Vector3.UP, feet + Vector3.DOWN,
			LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER))
	check(not hit.is_empty() and absf(feet.y - hit.position.y) < 0.3,
		"Mario rides the moving libsm64 surface")
	mario.teleport(Vector3(30, 10, 30))
	mario.set_physics_process(false)
	await _ticks(maxi(180, ceili(0.8 / platform.max_tilt_speed * Engine.physics_ticks_per_second)))
	check(absf(platform._tilt) < 0.005, "platform returns to level without Mario")
	await _stand_at(-4)
	await _ticks(maxi(80, ceili(0.4 / platform.max_tilt_speed * Engine.physics_ticks_per_second)))
	check(platform._tilt < -0.15, "opposite end lowers under Mario")
	mario.action = LibSM64.ACT_JUMP
	check(is_zero_approx(platform._target_angle()), "airborne Mario does not load the platform")
	mario.teleport(Vector3(30, 10, 30))
	mario.set_physics_process(false)
	await _ticks(maxi(180, ceili(0.8 / platform.max_tilt_speed * Engine.physics_ticks_per_second)))
	await _stand_at(0)
	await _ticks(60)
	check(absf(platform._tilt) < 0.02, "standing at pivot keeps platform level")
	mario.delete()
	handler.delete_all_surface_objects()
	print("Tilting platform regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
