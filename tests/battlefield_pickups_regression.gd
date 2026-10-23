extends Node
const PROP = preload("res://assets/bob_objects/prop.gd")
var checks := 0
var failures := 0
var level: Node3D
var mario: LibSM64Mario
var population: Node3D
var frames := 0
var ran := false
var wall: MeshInstance3D
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	CustomGlobals.selected_star_id = 1
	_boot.call_deferred()
func _boot() -> void:
	level = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
func place_mario(at: Vector3, action := LibSM64.ACT_IDLE) -> void:
	mario.teleport(at)
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0
	mario.action = action
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
func prop(kind: int, at: Vector3) -> Node3D:
	var node := PROP.new()
	node.kind = kind
	node.population = population
	node.mario = mario
	node.position = at
	level.add_child(node)
	node.set_physics_process(false)
	node.set_process(false)
	return node
func _physics_process(_delta: float) -> void:
	frames += 1
	if ran or frames < 20 or level == null or level.battlefield_objects == null:
		return
	if wall == null:
		wall = MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.02, 3, 4)
		wall.mesh = mesh
		wall.position = Vector3(0.05, 71, 0)
		level.add_child(wall)
		var handler: LibSM64SurfaceObjectsHandler = level.find_child("LibSM64SurfaceObjectsHandler", true, false)
		handler.load_surface_object(wall)
		return
	if frames < 23:
		return
	ran = true
	population = level.battlefield_objects
	mario = level.get_node("LibSM64Mario")
	for node in [level] + level.find_children("*", "", true, false):
		node.set_physics_process(false)
		node.set_process(false)
	_run()
	print("Battlefield pickups regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
func _run() -> void:
	var secret_count := 0
	for node in population.get_children():
		if node.get_script() != PROP or node.kind != PROP.Kind.SECRET:
			continue
		place_mario(node.global_position + Vector3(1.2, 0.9, 0))
		node._tick()
		check(node.used, "Secret activates at original combined 137-unit radius and below 100 height")
		node._tick()
		secret_count += 1
	check(secret_count == 5 and population.secrets.size() == 5, "All five secrets count exactly once")
	for i in 4:
		population._tick()
	check(population.stars_spawned.has(5), "Five expanded trigger hits produce mission five's star")
	var trigger := prop(PROP.Kind.SECRET, Vector3(0, 70, 0))
	place_mario(trigger.position + Vector3(1.38, 0, 0))
	check(not trigger.contact(1.37, 1.0), "Secret rejects points beyond radius")
	place_mario(trigger.position + Vector3(0, 1.01, 0))
	check(not trigger.contact(1.37, 1.0), "Secret rejects Mario's feet above original height")
	place_mario(trigger.position, LibSM64.ACT_DISAPPEARED)
	trigger._tick()
	check(not trigger.used, "Intangible Mario cannot collect secrets")
	for node in population.get_children():
		if node.get_script() == PROP and node.kind == PROP.Kind.LIFE_TRIGGER:
			place_mario(node.global_position + Vector3(1.2, 0.9, 0))
			node._tick()
			check(node.used, "Hidden-life trigger uses original 100/100 hitbox")
	check(population.hidden_life.launched and population.life_triggers.size() == 4, "All four hidden-life triggers reveal the mushroom")
	var pole: Node3D
	for node in population.get_children():
		if node.get_script() == PROP and node.kind == PROP.Kind.POLE_LIFE:
			pole = node
	check(pole != null, "Tree one-up spawner exists")
	place_mario(pole.home + Vector3.RIGHT * 7.01)
	population.check_pole_life(pole)
	check(not pole.pole_spawned, "Tree spawner waits for original 700-unit activation distance")
	place_mario(pole.home + Vector3(1.2, -3.5, 0))
	population.check_pole_life(pole)
	check(pole.pole_spawned and pole.global_position.is_equal_approx(pole.home + Vector3.UP * 0.5), "Tree mushroom is spawned 50 units above macro origin")
	check(pole.pole_trigger_bits == 1 and not pole.launched, "Lower pole trigger accepts Mario's original vertical overlap")
	place_mario(pole.home + Vector3(1.2, 0.9, 0))
	population.check_pole_life(pole)
	check(pole.launched and pole.pole_trigger_bits == 3, "Climbing through both pole triggers reveals one homing life")
	var life := prop(PROP.Kind.LIFE, Vector3(0, 70, 0))
	place_mario(Vector3(31, 70, 0))
	life._tick()
	check(not life.visual.visible, "Static one-up culls at 3000 units")
	place_mario(Vector3(2, 70, 0))
	life._tick()
	check(life.visual.visible, "Culled one-up becomes visible when Mario returns")
	var lives: int = mario.lives
	var life_updates := [0]
	var life_listener := func(): life_updates[0] += 1
	place_mario(life.global_position)
	mario.lives_changed.connect(life_listener)
	life._tick()
	life.collect_life()
	check(mario.lives == lives + 1, "One-up awards exactly one life")
	check(life_updates[0] == 1, "One-up immediately refreshes the HUD lives counter")
	mario.lives_changed.disconnect(life_listener)
	var fleeing := prop(PROP.Kind.LIFE, Vector3(0, 70, 0))
	fleeing.hidden_life = true
	fleeing.reveal_life()
	place_mario(fleeing.global_position)
	fleeing._tick()
	check(not fleeing.used, "Revealed one-up remains intangible during its launch arc")
	fleeing.age = 39
	fleeing.life_pitch = 0
	fleeing.velocity_y = 0
	place_mario(Vector3(-2, 70, 0))
	fleeing._tick()
	check(fleeing.life_fade > 0 and fleeing.global_position.x < 0.05, "Running one-up hits walls and begins its disappearance")
	for i in 32:
		fleeing._tick()
	check(fleeing.is_queued_for_deletion(), "Wall-hit one-up disappears after its 30-tick flicker")
	var homing := prop(PROP.Kind.POLE_LIFE, Vector3(10, 70, 0))
	homing.reveal_life()
	homing.age = 40
	homing.life_pitch = -4.0 * TAU + 0.1
	place_mario(Vector3(10, 70, 5))
	homing._tick()
	check(absf(angle_difference(homing.life_pitch, atan2(1.2, 5))) < 0.01, "Homing pitch wraps after the launch spins")
	var heart := prop(PROP.Kind.HEART, Vector3(-10, 70, 0))
	place_mario(heart.global_position)
	mario.health = 0x480
	heart.total_spin = 65500
	heart._tick()
	check(mario.health == 0x480, "Heart queues healing rather than instantly rewriting health")
	for i in 4:
		var output := LibSM64.mario_tick(mario.id, LibSM64MarioInputs.new())
		mario._mario_interpolator.mario_state_current = output[0]
		mario._update_non_lerped_members_from_mario_state()
	check(mario.health == 0x580, "One complete heart spin restores four native healing frames")
	place_mario(Vector3(-15, 70, 0))
	heart.spin_velocity = 450
	heart.total_spin = 100
	heart._tick()
	check(heart.spin_velocity == 400 and heart.total_spin == 500, "Heart retains accumulated spin when deceleration reaches exactly 400")
	heart._tick()
	check(heart.total_spin == 400, "Heart resets spin only after deceleration falls below 400")
	var ball := preload("res://assets/bob_objects/rolling_ball.gd").new()
	ball.position = Vector3(20, 70, 2)
	level.add_child(ball)
	ball.heading = 0
	ball.speed = 20
	ball.set_physics_process(false)
	ball.set_process(false)
	check(ball.is_in_group("bowling_balls") and ball.velocity.is_equal_approx(Vector3(0, 0, 6)), "Bowling balls expose native speed to race hazard detection")
	var quick := Koopa3D.new()
	quick.position = Vector3(20, 70, 0)
	level.add_child(quick)
	quick.set_physics_process(false)
	quick._move_yaw = 0
	quick._forward_speed = 30
	check(quick._detect_bowling_ball(1.0) == 1, "Koopa the Quick detects an actual exported bowling ball ahead")
	var bomb := WaterBomb3D.new()
	bomb.position = Vector3(25, 70, 0)
	bomb.mario = mario
	level.add_child(bomb)
	bomb.set_physics_process(false)
	bomb.set_process(false)
	bomb.state = WaterBomb3D.State.DROP
	place_mario(bomb.global_position, LibSM64.ACT_DISAPPEARED)
	bomb._drop_tick()
	check(bomb.state == WaterBomb3D.State.DROP, "Intangible Mario cannot burst a water bomb")
	var spawner := WaterBombSpawner3D.new()
	spawner.mario = mario
	spawner.position = Vector3(25, 70, 0)
	level.add_child(spawner)
	spawner.set_physics_process(false)
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	spawner._tick()
	check(not spawner.bomb_active, "Dialog pause does not spawn an overhead water bomb")

	var bomb_position := bomb.global_position
	bomb._tick()
	check(bomb.global_position == bomb_position, "Existing water bombs stop falling during dialog")
	var cannon := WaterBombCannon3D.new()
	cannon.mario = mario
	cannon.position = spawner.position
	level.add_child(cannon)
	cannon.set_physics_process(false)
	cannon._tick()
	check(cannon.state == 0 and cannon.shots == 0, "Water cannons stop firing and pushing during dialog")
	# Activate an actual battlefield spawner; the initial Mario position leaves
	# the distant Goomba formations unloaded.
	for candidate in level.find_children("*", "", true, false):
		if candidate is GoombaSpawner3D:
			candidate.mario = mario
			if not candidate.loaded:
				candidate._spawn()
			break
	var checked_goomba := false
	var checked_bobomb := false
	for enemy in level.find_children("*", "", true, false):
		if enemy is Goomba3D and not checked_goomba:
			var before: int = enemy._state_timer
			enemy._step()
			check(enemy._state_timer == before, "Goomba AI and attacks pause with Mario")
			checked_goomba = true
		elif enemy is BobOmb3D and not checked_bobomb:
			var before: int = enemy.fuse_timer
			enemy.fuse_lit = true
			enemy._step()
			check(enemy.fuse_timer == before, "Bob-omb fuse pauses during dialog")
			checked_bobomb = true
	check(checked_goomba and checked_bobomb, "Pause checks use actual battlefield enemies")
	quick._mario = mario
	var race_before: float = quick._state_frames
	quick._step_physics(1.0 / 30.0)
	check(quick._state_frames == race_before, "Koopa race progression pauses with dialog")
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL

	var sleeping := GoombaSpawner3D.new()
	sleeping.mario = mario
	sleeping.position = mario.global_position
	level.add_child(sleeping)
	sleeping.set_physics_process(false)
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	sleeping._step()
	check(not sleeping.loaded, "Goomba formations do not spawn during dialog")
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	sleeping._step()
	check(sleeping.loaded and sleeping.spawned.size() == 3, "Goomba formation activates normally after dialog closes")
	bomb._tick()
	check(bomb.global_position.y < bomb_position.y, "Water bomb movement resumes after dialog closes")
