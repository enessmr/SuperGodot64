extends Node3D
var checks := 0
var failures := 0
var mario: LibSM64Mario
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(100,1,100)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position.x = 40
	add_child(mario)
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.action = LibSM64.ACT_IDLE
	await get_tree().physics_frame
	await get_tree().physics_frame
	var physics_rate := Engine.physics_ticks_per_second
	for hz in [30,60,120]:
		Engine.physics_ticks_per_second = hz
		await get_tree().physics_frame
		var koopa := Koopa3D.new()
		koopa.flee_trigger_distance = 0
		koopa.coin_scene = null
		add_child(koopa)
		koopa.set_process(false)
		koopa.set_physics_process(false)
		koopa._mario = mario
		koopa._floor_initialized = true
		koopa._enter(Koopa3D.State.WALK)
		koopa._countdown = 1000
		koopa._forward_speed = 3
		koopa._move_yaw = 0
		koopa._target_yaw = 0
		for frame in hz:
			await get_tree().physics_frame
			koopa._physics_process(1.0 / hz)
		check(is_equal_approx(koopa._state_frames,30), "Koopa has thirty behavior ticks per second at %d Hz" % hz)
		check(is_equal_approx(koopa._countdown,970), "Koopa countdown has native cadence at %d Hz" % hz)
		check(absf(koopa.position.z - 0.9) < 0.005, "Koopa travels ninety native units per second at %d Hz (actual %s)" % [hz,koopa.position.z])
		koopa.queue_free()
		var coin := Coin3D.new()
		coin.position = Vector3(10,5,0)
		add_child(coin)
		coin.set_physics_process(false)
		coin._mario = mario
		for frame in hz:
			coin._physics_process(1.0 / hz)
		check(coin._animation_state == 6 and coin.sprite.frame == 3 and not coin.sprite.is_playing(), "coin animation has thirty native states, two ticks per image at %d Hz" % hz)
		mario.play_mode = LibSM64Mario.PlayMode.PAUSED
		coin._physics_process(1.0)
		check(coin._animation_state == 6, "coin animation freezes with the native game at %d Hz" % hz)
		mario.play_mode = LibSM64Mario.PlayMode.NORMAL
		coin.free()
	Engine.physics_ticks_per_second = physics_rate
	for color in ["yellow","red","blue"]:
		var coin := Coin3D.new()
		coin.yellow_coin = color == "yellow"
		coin.red_coin = color == "red"
		coin.blue_coin = color == "blue"
		coin.position = Vector3(10,5,0)
		add_child(coin)
		coin.set_physics_process(false)
		coin._mario = mario
		var height: float = {"yellow":0.64,"red":0.7,"blue":1.0}[color]
		check(is_equal_approx(coin.sprite.pixel_size * coin.sprite.sprite_frames.get_frame_texture(coin.animationname,0).get_height(),height) and is_equal_approx(coin.sprite.position.y,height/2), "%s coin has native dimensions above its origin" % color)
		mario.teleport(coin.position + Vector3(1.36,0,0))
		check(coin._mario_in_hitbox(), "%s coin includes Mario's radius" % color)
		mario.teleport(coin.position + Vector3(1.0,0,1.0))
		check(not coin._mario_in_hitbox(), "%s coin cylinder rejects the square hitbox corner" % color)
		mario.teleport(coin.position)
		mario.action = LibSM64.ACT_DISAPPEARED
		check(not coin._mario_in_hitbox(), "%s coin rejects intangible Mario" % color)
		mario.action = LibSM64.ACT_IDLE
		coin.free()
	var star := preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
	star.spawn_with_animation = false
	star.position = Vector3(0,5,0)
	add_child(star)
	star.set_physics_process(false)
	star.set_process(false)
	mario.teleport(Vector3(40,0,0))
	for frame in 60: star._physics_process(1.0 / 60.0)
	check(is_equal_approx(star._spin_current,TAU * 30 * 0x800 / 65536.0), "idle star rotates by native 0x800 per tick")
	mario.teleport(star.position + Vector3(0,0,-1.16))
	check(star._mario_in_hitbox(mario), "star includes Mario's radius")
	mario.teleport(star.position + Vector3(1,0,1))
	check(not star._mario_in_hitbox(mario), "star rejects spherical range beyond native cylinder")
	mario.teleport(star.position - Vector3.UP * 1.5)
	check(star._mario_in_hitbox(mario), "standing Mario can reach a star with his full height")
	mario.action = LibSM64.ACT_CROUCHING
	check(not star._mario_in_hitbox(mario), "crouching uses Mario's short hitbox")
	mario.action = LibSM64.ACT_IDLE
	star.free()
	var spawn_star := preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
	spawn_star.position = Vector3(0,5,0)
	add_child(spawn_star)
	spawn_star.set_physics_process(false)
	spawn_star.set_process(false)
	spawn_star._mario = mario
	spawn_star.play_star_spawn_animation()
	var motion: Node
	for child in spawn_star.get_children():
		if child.get_script() == preload("res://assets/coordinate_star_spawn.gd"): motion = child
	motion.set_physics_process(false)
	motion.set_process(false)
	for tick in 21: motion._tick()
	check(motion.phase == 0 and motion.timer == 21 and not spawn_star._spawned, "coordinate star waits through native timer 20")
	motion._tick()
	check(motion.phase == 1 and motion.timer == 0, "coordinate star starts its arc at timer 21")
	check(mario.play_mode == LibSM64Mario.PlayMode.PAUSED and mario.action == LibSM64.ACT_IDLE, "coordinate star time stop preserves Mario's existing pose")
	for tick in 16: motion._tick()
	check(is_equal_approx(motion.position_sim.y,9.0), "coordinate star rises 400 native units at the midpoint of its arc")
	for tick in 15: motion._tick()
	check(motion.phase == 2 and motion.timer == 0, "thirty-one arc updates begin the native settling phase")
	for tick in 60:
		motion._tick()
		if motion.phase == 3: break
	check(spawn_star._spawned and is_equal_approx(motion.position_sim.y,5), "coordinate star settles at home and becomes tangible")
	for tick in 20: motion._tick()
	check(not motion._returning and mario.play_mode == LibSM64Mario.PlayMode.PAUSED, "coordinate star keeps the original twenty-tick final hold")
	for tick in 16: motion._tick()
	check(not spawn_star._star_spawn_active and mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "coordinate star returns camera and control after the final shot")
	spawn_star.free()
	mario.delete()
	LibSM64Global.terminate()
	print("Native object accuracy: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
