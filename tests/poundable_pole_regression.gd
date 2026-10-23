extends Node3D
const POLE = preload("res://assets/poundable_pole_3d.tscn")
const CHOMP = preload("res://assets/chain_chomp_3d.tscn")
const GATE = preload("res://assets/Chain_Chomp_Gate.tscn")
var checks := 0
var failures := 0
var mario: LibSM64Mario
var handler: LibSM64SurfaceObjectsHandler
var reward_count := 0
var release_count := 0
func _ready() -> void:
	_run.call_deferred()
func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
func reward(count: int) -> void:
	reward_count += count
func release_signal() -> void:
	release_count += 1
func make_post(at: Vector3) -> PoundablePole3D:
	var post := POLE.instantiate() as PoundablePole3D
	post.position = at
	add_child(post)
	post.set_physics_process(false)
	post.mario = mario
	post._handler = handler
	handler.load_surface_object(post.collider)
	return post
func orbit(post: PoundablePole3D, count: int, direction := 1.0) -> void:
	for i in range(count):
		var angle := i * TAU / 40.0 * direction
		post.track_orbit(post._home + Vector3(sin(angle), 0, cos(angle)) * 2.0)
func tick_mario() -> void:
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
	mario._mario_interpolator.mario_state_current = pose
	mario._update_non_lerped_members_from_mario_state()
func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "Native SM64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = floor_box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var static_handler := LibSM64StaticSurfacesHandler.new()
	add_child(static_handler)
	static_handler.load_static_surfaces()
	handler = LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	handler.set_physics_process(false)
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position = Vector3(20, 0.1, 20)
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "Mario creates")
	var post := make_post(Vector3.ZERO)
	post.coins_spawned.connect(reward)
	orbit(post, 122)
	check(reward_count == 5 and post.coins_awarded, "Three full laps reward exactly five coins")
	var coins := 0
	for child in get_children():
		if child is Coin3D:
			coins += 1
			check(child.yellow_coin and child.moving_coin and child.coin_amount == 1 and child.spawn_base_velocity == 20.0, "Reward is moving yellow one-coin loot")
	check(coins == 5, "Five real coin instances spawn")
	orbit(post, 122)
	check(reward_count == 5, "Coin reward cannot repeat")
	post.free()
	var reverse := make_post(Vector3(5,0,0))
	orbit(reverse, 122, -1.0)
	check(reverse.coins_awarded, "Clockwise laps also reward coins")
	reverse.free()
	var slow := make_post(Vector3(8,0,0))
	slow.orbit_ticks = 200
	orbit(slow, 122)
	check(not slow.coins_awarded, "Three laps outside 200-tick window do not reward coins")
	slow.track_orbit(Vector3(30,0,0))
	check(slow.orbit_ticks == 0 and is_zero_approx(slow.total_angle), "Leaving four-metre radius resets progress")
	slow.free()
	var disabled := make_post(Vector3(10,0,0))
	disabled.no_coins = true
	orbit(disabled, 122)
	check(not disabled.coins_awarded, "Chain Chomp post can disable circling coins")
	disabled.free()
	post = make_post(Vector3.ZERO)
	post.fully_pounded.connect(release_signal)
	mario.teleport(Vector3(0, 3, 0))
	mario.action = LibSM64.ACT_GROUND_POUND
	for i in range(40):
		tick_mario()
		post._tick()
	check(post.offset_y < 0.0, "Real native ground-pound landing pounds the collision platform")
	check(is_equal_approx(post.offset_y, -0.65), "Holding landing action sinks only one step")
	check(handler.get_surface_object_id(post.collider) >= 0, "Pounded pole retains moving native collision")
	mario.teleport(Vector3(20, 0.1, 20))
	mario.action = LibSM64.ACT_IDLE
	for i in range(2):
		check(post.pound(), "Next distinct pound starts")
		for j in range(3):
			post.advance_sink()
	check(is_equal_approx(post.offset_y, -1.9) and release_count == 1, "Three pounds bury pole and release once")
	check(not post.pound(), "Buried post cannot pound or release again")
	post.free()
	var gate := GATE.instantiate() as ChainChompGate3D
	gate.position = Vector3(5,0,0)
	add_child(gate)
	var gate_collision := gate.find_child("Collider", true, false) as MeshInstance3D
	handler.load_surface_object(gate_collision)
	var chomp := CHOMP.instantiate() as ChainChomp3D
	chomp.mario = mario
	chomp.gate = gate
	add_child(chomp)
	chomp.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	chomp.post.set_physics_process(false)
	check(chomp.balls.size() == 4 and chomp.segments.size() == 5, "Four visible chain balls and one pivot segment")
	chomp.global_position = Vector3(12,0,0)
	chomp._update_chain()
	check(chomp.global_position.distance_to(chomp.pivot) <= 7.5001, "Chain limits Chomp to original tether length")
	var constrained := true
	for i in range(1,5):
		constrained = constrained and chomp.segments[i].distance_to(chomp.segments[i-1]) <= 1.5001
	check(constrained, "Chain balls follow within their segment lengths")
	chomp.global_position = Vector3.ZERO
	for i in range(3):
		chomp.post.pound()
		for j in range(3):
			chomp.post.advance_sink()
	check(chomp.state == ChainChomp3D.State.RELEASE_WAIT and not gate.broken, "Final post pound releases Chomp before gate breaks")
	for i in range(1000):
		chomp._tick()
		if chomp.state == ChainChomp3D.State.DONE:
			break
	check(chomp.bounces == 4, "Released Chomp makes four hops")
	check(gate.broken, "Released Chomp reaches and destroys gate")
	check(handler.get_surface_object_id(gate_collision) == -1, "Broken gate removes native collision")
	check(chomp.state == ChainChomp3D.State.DONE, "Chomp jumps away and unloads its chain")
	chomp.post.free()
	chomp.free()
	gate.free()
	mario.delete()
	LibSM64Global.terminate()
	print("Poundable pole regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
