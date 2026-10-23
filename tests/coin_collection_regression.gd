extends Node3D

var failures := 0
var checks := 0

func _ready() -> void:
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "test ROM loads")
	check(LibSM64Global.init(), "libsm64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "native Mario created")
	# Finish native initialization before granting a pickup/heal on the first frame.
	LibSM64.mario_tick(mario.id, LibSM64MarioInputs.new())
	var red_count_before := CustomGlobals.red_coin_count
	var particles := mario.particle_system
	particles.set_process(false)
	var collected_coins: Array[Coin3D] = []
	for color in ["yellow", "red", "blue"]:
		var coin := Coin3D.new()
		coin.yellow_coin = color == "yellow"
		coin.red_coin = color == "red"
		coin.blue_coin = color == "blue"
		coin.coin_amount = 5 if coin.blue_coin else (2 if coin.red_coin else 1)
		coin.moving_coin = coin.blue_coin
		coin.position = Vector3(-25, 2, 20)
		add_child(coin)
		coin.set_physics_process(false)
		coin._mario = mario
		coin._spawn_collectible = true
		coin._velocity = Vector3.ZERO
		mario.teleport(coin.global_position)
		var particles_before := particles.particles.size()
		var coins_before := mario.coin_count
		mario.health = 0x280
		mario.action = LibSM64.ACT_IDLE
		coin._physics_process(1.0 / 60.0)
		check(coin._used and not coin.visible and not coin.sprite.is_visible_in_tree() and mario.coin_count == coins_before + coin.coin_amount, "%s pickup immediately hides the coin and awards its value" % color)
		check(particles.particles.size() == particles_before + 1 and particles._sparkle_spawners.size() == 1, "%s pickup starts bhvGoldenCoinSparkles" % color)
		var sparkle: SM64ParticleSystem.Particle = particles.particles.back()
		check(sparkle.behavior == "coin_sparkle" and is_equal_approx(sparkle.at.y, coin.global_position.y + 0.25), "coin sparkles use the native behavior and graph offset")
		coin._physics_process(1.0 / 60.0)
		coin._use_coin()
		check(mario.coin_count == coins_before + coin.coin_amount and particles.particles.size() == particles_before + 1, "%s pickup cannot award coins or spawn sparkles twice" % color)
		var inputs := LibSM64MarioInputs.new()
		inputs.cam_look = Vector2(0, 1)
		var native: LibSM64MarioState
		for frame in 32:
			native = LibSM64.mario_tick(mario.id, inputs)[0]
		check(native.health == mini(0x880, 0x280 + coin.coin_amount * 0x100), "%s coin heals exactly its value in wedges once (got 0x%x, expected 0x%x)" % [color, native.health, mini(0x880, 0x280 + coin.coin_amount * 0x100)])
		mario.health = 0x380
		for frame in 8:
			native = LibSM64.mario_tick(mario.id, inputs)[0]
		check(native.health == 0x380, "%s coin leaves no extra healing after its reward" % color)
		collected_coins.append(coin)
	# All eight pickups must work without any scene-owned AudioStreamPlayers.
	CustomGlobals.red_coin_count = 0
	var heard_red_sounds: Array[int] = []
	var old_sound_callback: Callable = LibSM64.play_sound_function
	LibSM64.play_sound_function = func(bits: int, _position: Vector3) -> void:
		if bits == LibSM64.SOUND_MENU_COLLECT_RED_COIN:
			heard_red_sounds.append(bits)
	for index in 8:
		var red := Coin3D.new()
		red.yellow_coin = false
		red.red_coin = true
		red.coin_amount = 2
		red._mario = mario
		add_child(red)
		red.set_physics_process(false)
		var coins_before := mario.coin_count
		red._use_coin()
		check(red._used and CustomGlobals.red_coin_count == index + 1 and mario.coin_count == coins_before + 2, "red pickup %d awards two coins and increments the shared count once" % (index + 1))
		check(heard_red_sounds.size() == index + 1, "red pickup %d plays the native base red-coin sound" % (index + 1))
		var energy := 0.0
		for frame in 35:
			for sample in LibSM64.audio_tick(0, 2200):
				energy += sample.length_squared()
		check(energy > 0.01, "red pickup %d produces audible native audio without a player node" % (index + 1))
		red.queue_free()
	LibSM64.play_sound_function = old_sound_callback
	for scene_path in ["res://assets/vcutm.tscn", "res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn"]:
		var packed := load(scene_path) as PackedScene
		check(packed != null, "scene still loads after removing recorded red-coin audio")
		var state := packed.get_state()
		var player_found := false
		for node_index in state.get_node_count():
			player_found = player_found or String(state.get_node_name(node_index)).begins_with("RedCoin") and String(state.get_node_name(node_index)).ends_with("Player")
		check(not player_found, "scene no longer contains red-coin AudioStreamPlayers")
	# Effects belong to the particle system and advance on simulation ticks.
	var detached := Coin3D.new()
	add_child(detached)
	detached.set_physics_process(false)
	detached._play_collection_sparkle()
	var sparkle: SM64ParticleSystem.Particle = particles.particles.back()
	detached.queue_free()
	await get_tree().process_frame
	check(particles.particles.has(sparkle) and sparkle.visual.is_visible_in_tree(), "sparkle survives removal of its collected coin")
	for frame in 12: particles.tick(0,Vector3.ZERO,0)
	check(particles.particles.is_empty() and particles._sparkle_spawners.is_empty(), "all coin sparkle spawners and children expire on native ticks")
	for coin in collected_coins:
		if is_instance_valid(coin):
			coin.queue_free()
	CustomGlobals.red_coin_count = red_count_before

	mario.delete()
	mario.queue_free()
	await get_tree().process_frame
	LibSM64Global.terminate()
	print("COIN COLLECTION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
