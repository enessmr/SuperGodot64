extends Node3D
const SPAWNER = preload("res://assets/coin_line_spawner_3d.tscn")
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
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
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
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.position = Vector3(30, 1, 0)
	mario.create()
	await get_tree().physics_frame
	var spawner = SPAWNER.instantiate()
	spawner.position.y = 1
	spawner.mario = mario
	add_child(spawner)
	spawner.set_physics_process(false)
	spawner._step(2000)
	check(spawner.spawned.is_empty(), "2000-unit boundary does not spawn")
	spawner._step(1999)
	check(spawner.spawned.size() == 5, "horizontal line has five coins")
	for slot in 5:
		var coin: Coin3D = spawner.spawned[slot]
		coin.set_physics_process(false)
		check(coin.global_position.is_equal_approx(Vector3((2 - slot) * 1.6, 0, 0)), "horizontal positions match native 160-unit spacing and floor placement")
		check(is_equal_approx(coin.sprite.position.y, 0.32) and is_equal_approx(coin.sprite.pixel_size * coin.sprite_frames_file.get_frame_texture(coin.animationname, 0).get_height(), 0.64), "coin sprite sits above floor at native height")
	spawner._step(2100)
	check(spawner.spawned.size() == 5, "2100-unit boundary keeps coins")
	# Exercise real coin collection; the spawner must keep the correct slot bit.
	var picked: Coin3D = spawner.spawned[2]
	picked._use_coin()
	check(spawner.collected_mask == 4 and mario.coin_count == 1, "collection awards one coin and remembers its slot")
	spawner._step(2101)
	check(spawner.spawned.is_empty() and spawner.state == spawner.State.RESPAWN_COINS, "leaving radius unloads coins")
	spawner._step(0)
	check(spawner.spawned.is_empty() and spawner.state == spawner.State.SPAWN_COINS, "respawn action waits for next native tick")
	spawner._step(0)
	check(spawner.spawned.size() == 4, "collected coin stays absent after reactivation")
	for coin in spawner.spawned:
		coin.set_physics_process(false)
		check(coin.get("formation_slot") != 2, "respawn preserves slot indices")
	spawner.unload()
	spawner.collected_mask = 0
	spawner.formation = spawner.Formation.LINE_VERTICAL
	spawner._spawn()
	check(spawner.spawned.size() == 5, "vertical line has five coins")
	for slot in 5:
		var coin: Coin3D = spawner.spawned[slot]
		coin.set_physics_process(false)
		check(coin.global_position.is_equal_approx(Vector3(0, 1 + 1.28 * slot, 0)), "vertical spacing is 128 units and does not snap to floor")
	spawner.unload()
	spawner.formation = spawner.Formation.LINE_HORIZONTAL
	spawner.flying = true
	spawner.rotation.y = PI / 2
	spawner.scale = Vector3(3, 2, 4)
	spawner._spawn()
	check(spawner.spawned[0].global_position.is_equal_approx(Vector3(0, 1, -3.2)), "rotation orients line while node scale does not distort native spacing")
	check(spawner.spawned[0].global_basis.get_scale().is_equal_approx(Vector3.ONE), "spawner scale does not change coin size")
	spawner.unload()
	spawner.formation = spawner.Formation.RING_HORIZONTAL
	check(spawner.coin_count() == 8 and spawner.coin_offset(0).is_equal_approx(Vector3(-3, 0, 0)) and spawner.coin_offset(2).is_equal_approx(Vector3(0, 0, 3)), "horizontal ring follows native 300-unit radius")
	spawner.formation = spawner.Formation.RING_VERTICAL
	check(spawner.coin_count() == 8 and spawner.coin_offset(2).is_equal_approx(Vector3(0, 4, 0)), "vertical ring follows native 200-unit radius and lift")
	spawner.formation = spawner.Formation.ARROW
	check(spawner.coin_count() == 8 and spawner.coin_offset(4).is_equal_approx(Vector3(-1, 0, -0.5)), "arrow uses native position table")
	spawner.formation = spawner.Formation.LINE_HORIZONTAL
	spawner.flying = false
	spawner.position = Vector3(100, 1, 0)
	spawner._spawn()
	check(spawner.spawned.is_empty(), "ground coins with no floor are discarded")
	var ring = preload("res://assets/totwc_coin_ring.tscn").instantiate()
	ring.position = Vector3(100, 10, 0)
	ring.mario = mario
	add_child(ring)
	ring.set_physics_process(false)
	ring._step(0)
	check(ring.flying and ring.formation == ring.Formation.RING_VERTICAL and ring.spawned.size() == 8, "ToTWC preset spawns eight airborne coins even without a floor")
	for slot in 8:
		var coin: Coin3D = ring.spawned[slot]
		coin.set_physics_process(false)
		var offset := coin.global_position - Vector3(100, 12, 0)
		check(is_zero_approx(offset.x) and absf(offset.length() - 2.0) < 0.02, "ToTWC coins form a vertical hoop with a two-meter radius")
		var before := coin.global_position
		coin._physics_process(1.0)
		check(coin.global_position.is_equal_approx(before), "ring coins remain stationary")
	ring.spawned[0]._use_coin()
	ring.unload()
	ring._spawn()
	check(ring.spawned.size() == 7 and ring.collected_mask == 1, "ToTWC ring remembers collected coins after unloading")
	ring.unload()
	ring.queue_free()
	mario.delete()
	LibSM64Global.terminate()
	print("Coin line spawner: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
