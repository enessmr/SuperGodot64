extends Node3D
const GOOMBA = preload("res://assets/goomba_3d.tscn")
const SPAWNER = preload("res://assets/goomba_spawner_3d.tscn")
var checks := 0
var failures := 0
var mario: LibSM64Mario

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _ready() -> void:
	_run.call_deferred()

func goomba(at: Vector3, size_value := Goomba3D.Size.REGULAR) -> Goomba3D:
	var actor: Goomba3D = GOOMBA.instantiate()
	actor.position = at
	actor.goomba_size = size_value
	actor.mario = mario
	actor.coin_scene = null
	add_child(actor)
	actor.set_physics_process(false)
	actor.set_process(false)
	return actor

func tick(actor: Goomba3D, count := 1) -> void:
	for frame in count:
		actor._physics_process(1.0 / 30.0)

func native_tick() -> LibSM64MarioState:
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
	mario._mario_interpolator.mario_state_current = pose
	mario._update_non_lerped_members_from_mario_state()
	return pose

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	await get_tree().physics_frame
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position = Vector3(0, 0, 10)
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "native Mario creates")
	var spawner: GoombaSpawner3D = SPAWNER.instantiate()
	add_child(spawner)
	spawner.set_physics_process(false)
	spawner.mario = mario
	await get_tree().physics_frame
	mario.teleport(Vector3(0, 0, 31))
	spawner._step()
	check(not spawner.loaded and spawner.spawned.is_empty(), "spawner stays unloaded beyond its 3000-unit load radius")
	mario.teleport(Vector3(0, 0, 30))
	spawner._step()
	check(not spawner.loaded, "decomp load boundary is strictly less than 3000 units")
	mario.teleport(Vector3(0, 0, 10))
	spawner._step()
	check(spawner.loaded and spawner.spawned.size() == 3, "triple spawner loads three Goombas within 3000 units")
	for actor in spawner.spawned:
		actor.set_physics_process(false)
		actor.set_process(false)
		actor.coin_scene = null
	check(spawner.spawned[0].position.is_equal_approx(Vector3(5, 0, 0)), "first triangle vertex is 500 units along X")
	var triangle_ok := true
	for index in 3:
		var a := spawner.spawned[index].position
		var b := spawner.spawned[(index + 1) % 3].position
		triangle_ok = triangle_ok and absf(a.length() - 5.0) < 0.02 and absf(a.distance_to(b) - sqrt(3) * 5.0) < 0.02
	check(triangle_ok, "triple formation matches the decomp triangle and 500-unit radius")
	var actor := spawner.spawned[0]
	check(actor.animation_player != null and actor.animation_player.has_animation(Goomba3D.WALK_ANIMATION), "imported Goomba walking animation is used")
	check(actor._face_materials.size() > 0, "imported face material is bound for blinking")
	actor._blink_timer = 6
	actor._blink()
	check(actor._face_materials.all(func(material): return material.albedo_texture == Goomba3D.CLOSED_FACE), "decomp blink closes for the last five timer frames")
	actor._blink_timer = 0
	actor._blink()
	check(actor._blink_timer >= 30 and actor._blink_timer < 80 and actor._face_materials[0].albedo_texture == actor._open_faces[0], "blink resets randomly between 30 and 79 frames")
	mario.teleport(Vector3(0, 0, 35))
	spawner._step()
	check(spawner.loaded and spawner.spawned.size() == 3, "spawner hysteresis keeps Goombas between 3000 and 4000 units")
	actor.receive_attack(Goomba3D.Attack.STOMP)
	check(actor.state == Goomba3D.State.SQUISHED and spawner.defeated_mask == 1, "defeat marks only its own spawner slot")
	mario.teleport(Vector3(0, 0, 41))
	spawner._step()
	check(not spawner.loaded and spawner.spawned.is_empty(), "Goombas unload beyond 4000 units")
	await get_tree().physics_frame
	mario.teleport(Vector3(0, 0, 10))
	spawner._step()
	check(spawner.spawned.size() == 2 and spawner.spawned.all(func(value): return value.spawn_slot != 0), "reloading never resurrects defeated Goombas")
	spawner.unload()
	await get_tree().physics_frame
	spawner.formation = GoombaSpawner3D.Formation.SINGLE
	spawner.defeated_mask = 0
	spawner._step()
	check(spawner.spawned.size() == 1 and spawner.spawned[0].position == Vector3.ZERO, "single mode spawns one Goomba at the marker")
	spawner.unload()
	spawner.queue_free()
	await get_tree().physics_frame
	mario.teleport(Vector3(0, 0, 3))
	actor = goomba(Vector3.ZERO)
	await get_tree().physics_frame
	tick(actor)
	check(actor.state == Goomba3D.State.JUMP and actor.relative_speed == 20.0 and actor.vertical_speed > 0.0, "nearby Mario triggers alert jump before chasing")
	check(is_equal_approx(actor.size_scale, 1.5) and is_equal_approx(actor.vertical_speed, 21.0), "regular Goomba jump and gravity match 25 and 4 N64 units")
	mario.teleport(Vector3(0, 0, 7))
	for frame in 60:
		await get_tree().physics_frame
		tick(actor)
	check(actor.state == Goomba3D.State.WALK and actor.grounded and actor.relative_speed == 4.0 / 3.0, "Goomba lands and resumes its normal walking pace")
	actor.home_position = actor.global_position - Vector3(0, 0, 11)
	actor._turning = false
	actor._wall_normal = Vector3.ZERO
	actor._hit_edge = false
	actor._walk(0.0)
	check(absf(wrapf(actor.target_yaw - actor._yaw_to(actor.home_position), -PI, PI)) < 0.0001 and actor._walk_timer >= 19, "Goomba turns home beyond 1000 units instead of chasing")
	actor.queue_free()
	await get_tree().physics_frame
	actor = goomba(Vector3(20, 0, 0))
	await get_tree().physics_frame
	mario.teleport(Vector3(20, 0.5, 0))
	mario.action = LibSM64.ACT_FREEFALL
	mario.velocity = Vector3(0, -3, 0)
	actor._check_mario_interaction()
	check(actor.state == Goomba3D.State.SQUISHED and is_equal_approx(mario.velocity.y, 9.0), "descending Mario stomps and bounces at the native 30-unit speed")
	actor.coin_scene = load("res://assets/coin.tscn")
	for frame in 18:
		tick(actor)
	var rewards := get_children().filter(func(value): return value is Coin3D)
	check(actor._finished and rewards.size() == 1 and rewards[0].coin_amount == 1, "squished Goomba drops exactly one yellow coin after flattening")
	for reward in rewards:
		reward.queue_free()
	await get_tree().physics_frame
	actor = goomba(Vector3(25, 0, 0), Goomba3D.Size.HUGE)
	await get_tree().physics_frame
	check(actor.size_scale == 3.5, "huge Goomba uses the decomp scale")
	actor.receive_attack(Goomba3D.Attack.PUNCH)
	check(actor.state == Goomba3D.State.ATTACKED_MARIO and not actor._finished, "huge Goomba survives weak attacks")
	actor.state = Goomba3D.State.WALK
	actor.receive_attack(Goomba3D.Attack.GROUND_POUND)
	check(actor.state == Goomba3D.State.SQUISHED and actor._blue_reward, "ground-pounding a huge Goomba selects the blue-coin reward")
	actor.coin_scene = load("res://assets/coin.tscn")
	tick(actor, 18)
	rewards = get_children().filter(func(value): return value is Coin3D and not value.is_queued_for_deletion())
	check(rewards.size() == 1 and rewards[0].blue_coin and rewards[0].coin_amount == 5, "defeated huge Goomba actually drops a five-value blue coin")
	for reward in rewards:
		reward.queue_free()
	await get_tree().physics_frame
	actor = goomba(Vector3(30, 0, 0), Goomba3D.Size.TINY)
	await get_tree().physics_frame
	mario.teleport(actor.global_position)
	mario.action = LibSM64.ACT_IDLE
	mario.invincibility_time = 0
	mario.health = 0x880
	mario.flags = (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD) as LibSM64.MarioFlags
	actor._check_mario_interaction()
	tick(actor)
	check(actor._finished and native_tick().health == 0x880, "tiny Goomba dies on contact without damaging Mario")
	await get_tree().physics_frame
	actor = goomba(Vector3(35, 0, 0))
	await get_tree().physics_frame
	mario.teleport(actor.global_position)
	mario.action = LibSM64.ACT_IDLE
	mario.invincibility_time = 0
	mario.health = 0x880
	mario.flags = (LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD) as LibSM64.MarioFlags
	actor._check_mario_interaction()
	var health := native_tick().health
	for frame in 4:
		health = native_tick().health
	check(health == 0x780 and actor.state == Goomba3D.State.ATTACKED_MARIO, "regular Goomba deals one wedge through native Mario damage")
	actor.receive_attack(Goomba3D.Attack.KICK)
	check(actor.state == Goomba3D.State.KNOCKBACK and actor.forward_speed == 20.0 and actor.vertical_speed == 50.0, "kick uses original knockback velocities")
	actor.queue_free()
	await get_tree().physics_frame
	actor = goomba(Vector3(40, 0, 0))
	await get_tree().physics_frame
	actor._previous_pose = Transform3D(Basis.IDENTITY, Vector3(40, 0, 0))
	actor._current_pose = Transform3D(Basis(Vector3.UP, 0.2), Vector3(40, 0, 0.2))
	var simulation_pose := actor.global_transform
	actor._render_visual(0.25)
	var early := actor.model.global_position
	actor._render_visual(0.75)
	check(is_equal_approx(actor.model.global_position.z - early.z, 0.1) and actor.global_transform.is_equal_approx(simulation_pose), "Goomba visuals interpolate smoothly without moving collision")
	actor.queue_free()
	await get_tree().physics_frame
	actor = goomba(Vector3(99.7, 0, 0))
	await get_tree().physics_frame
	actor.grounded = true
	actor.move_yaw = PI / 2
	actor.forward_speed = 60.0
	var edge_start := actor.global_position
	actor._move()
	check(actor._hit_edge and is_equal_approx(actor.global_position.x, edge_start.x), "grounded Goomba refuses a step beyond the terrain edge")
	actor.queue_free()
	await get_tree().physics_frame
	var wall := MeshInstance3D.new()
	var wall_box := BoxMesh.new()
	wall_box.size = Vector3(5, 5, 0.5)
	wall.mesh = wall_box
	wall.position = Vector3(55, 2.5, 1.0)
	add_child(wall)
	LibSM64SurfaceHandlerBase.register_object_collision(wall, wall_box.get_faces(), wall.global_transform)
	await get_tree().physics_frame
	actor = goomba(Vector3(55, 0, 0))
	await get_tree().physics_frame
	actor.forward_speed = 100.0
	actor._move()
	actor._walk(20000.0)
	check(not actor._wall_normal.is_zero_approx() and actor._turning and cos(actor.target_yaw) < -0.9, "Goomba turns away from libsm64-only wall collision")
	actor.queue_free()
	wall.queue_free()
	await get_tree().physics_frame
	var level: Node3D = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	var markers := level.find_children("GoombaSpawner3D", "Node3D", true, false)
	check(markers.size() == 5 and markers.filter(func(value): return value.formation == 0).size() == 2, "battlefield wires two single and three triple spawners")
	var terrain_spawner: GoombaSpawner3D = level.get_node("Objects/0x0_Three_Goombas/GoombaSpawner3D")
	var spawn_pose := terrain_spawner.transform
	var ancestor := terrain_spawner.get_parent() as Node3D
	while ancestor:
		spawn_pose = ancestor.transform * spawn_pose
		ancestor = ancestor.get_parent() as Node3D
	terrain_spawner.get_parent().remove_child(terrain_spawner)
	level.free()
	# The same duration yields the same simulation at 30 and 60 physics Hz.
	var actor_30 := goomba(Vector3(-30, 0, 0))
	var actor_60 := goomba(Vector3(-40, 0, 0))
	await get_tree().physics_frame
	actor_30._walk_timer = 1000
	actor_60._walk_timer = 1000
	actor_30.relative_speed = 4.0 / 3.0
	actor_60.relative_speed = 4.0 / 3.0
	for frame in 30:
		actor_30._physics_process(1.0 / 30.0)
	for frame in 60:
		actor_60._physics_process(1.0 / 60.0)
	check((actor_30.global_position - actor_30.home_position).is_equal_approx(actor_60.global_position - actor_60.home_position) and actor_30._state_timer == actor_60._state_timer, "Goomba simulation stays consistent across 30 and 60 Hz physics")
	actor_30.queue_free()
	actor_60.queue_free()
	floor_mesh.queue_free()
	await get_tree().physics_frame
	var terrain_script = load("res://libsm64_godot_demo/levels/bob_omb_battlefield/bob_omb_battlefield_surfaces.gd")
	var terrain := MeshInstance3D.new()
	terrain.mesh = terrain_script.generate_godot_mesh()
	add_child(terrain)
	LibSM64SurfaceHandlerBase.register_object_collision(terrain, terrain.mesh.get_faces(), Transform3D.IDENTITY)
	terrain_script.load_static_surfaces()
	await get_tree().physics_frame
	terrain_spawner.transform = spawn_pose
	add_child(terrain_spawner)
	terrain_spawner.set_physics_process(false)
	terrain_spawner.mario = mario
	await get_tree().physics_frame
	mario.teleport(terrain_spawner.global_position + Vector3(0, 0, 12))
	terrain_spawner._step()
	check(terrain_spawner.spawned.size() == 3, "actual battlefield triangle spawns on decomp terrain")
	for value in terrain_spawner.spawned:
		value.set_physics_process(false)
		value.set_process(false)
		value.coin_scene = null
	await get_tree().physics_frame
	for frame in 120:
		await get_tree().physics_frame
		for value in terrain_spawner.spawned:
			tick(value)
	check(terrain_spawner.spawned.all(func(value): return value.global_position.is_finite() and value.global_position.distance_to(value.home_position) < 10.0 and not value._finished), "battlefield Goombas patrol valid terrain without escaping their home range")
	terrain_spawner.unload()
	mario.delete()
	LibSM64Global.terminate()
	print("GOOMBA REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
