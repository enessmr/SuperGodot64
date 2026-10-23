extends Node3D
const DATA = preload("res://assets/castle_environment/environment.json")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	SaveManager.active_save = {"stars":120,"moat_drained":false}
	CustomGlobals.set_meta("yoshi_departed",false)
	CustomGlobals.never_entered_castle = false
	var level := preload("res://assets/peach_castle.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
	await get_tree().physics_frame
	await get_tree().physics_frame
	var mario: LibSM64Mario = level.get_node("LibSM64Mario")
	for node in [level]+level.find_children("*","",true,false):
		node.set_physics_process(false)
		node.set_process(false)
	var water: Node3D = level.castle_water
	var population: Node3D = level.castle_population
	check(water.water_nodes.size() == 2 and water.materials.size() == 3,"two rotating water regions and one flowing waterfall are installed")
	check(DATA.data.waterfall_vertices.size() == 15 and DATA.data.waterfall_triangles.size() == 17,"original waterfall geometry is retained")
	check(water.materials[0].get_shader_parameter("quad_speed") == 20 and water.materials[1].get_shader_parameter("quad_speed") == 15,"decomp rotation speeds are 20 and 15 angle units per tick")
	check(water.materials[0].get_shader_parameter("quad_direction") == -1.0 and water.materials[1].get_shader_parameter("quad_direction") == 1.0,"moat and lake have opposite UV winding")
	check(is_equal_approx(water.materials[2].get_shader_parameter("opacity"),180.0/255.0),"waterfall retains native opacity")
	check(water.mists.size() == 9,"all nine native waterfall mist patches are present")
	check(population.trees.size() == 26,"all 26 collision-script tree placements are climbable")
	check(population.bird_sources.size() == 3 and population.sounds.size() == 3,"three flocks and three distinct chirp sources are installed")
	check(population.triplets.size() == 2,"both rewarding butterfly triplet spawners are present")
	check(population.find_child("Yoshi",true,false) != null,"Yoshi appears at 120 stars")
	check(not level.get_node("CannonGrate").visible,"120 stars removes the cannon grate")
	var warp: VCUTMWarper = level.get_node("MeshInstance3D")
	check(not warp.is_in_group("libsm64_surface_objects") and warp.scene_warp_origin().is_equal_approx(population.to_world(Vector3(-3379,-815,-2025))),"moat warp is a non-solid trigger at the decomp origin")
	check(not warp.can_enter_scene_warp(population.to_world(Vector3(-3379,-562,-2025)),LibSM64.ACT_IDLE,LibSM64Mario.FULL_HEALTH),"standing on the undrained grate cannot enter the moat warp")
	check(population.grille_colliders.moat.size() == 4 and population.grille_colliders.cannon.size() == 2,"both grilles use their original collision triangles")
	var current := LibSM64SurfaceHandlerBase.find_surface_properties(population.grille_colliders.moat[0])
	check(current.surface_type == LibSM64.SURFACE_FLOWING_WATER and current.force == 0x235,"moat grille retains its decomp water current")
	var prop_count := 0
	for child in population.get_children():
		if child.get_script() == preload("res://assets/bob_objects/prop.gd"): prop_count += 1
	check(prop_count == 11,"four signs, three roof lives, pole life, hidden life and two triggers are installed")
	for hz in [30,60,120]:
		water.tick_count = 0
		water.accumulator = 0
		mario.play_mode = LibSM64Mario.PlayMode.NORMAL
		for frame in hz: water._physics_process(1.0/hz)
		check(water.tick_count == 30,"water and mist run at 30 Hz with %d physics Hz" % hz)
	water.interpolate = false
	water._process(0)
	check(is_equal_approx(water.materials[0].get_shader_parameter("native_tick"),30.0),"disabled interpolation displays the current native water tick")
	var before: int = water.tick_count
	var mist_at: Vector3 = water.mists[0].position
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	water._physics_process(1.0)
	check(water.tick_count == before and water.mists[0].position == mist_at,"pause freezes both moving textures and mist RNG")
	for i in water.mists.size():
		var offset: Vector3 = water.mists[i].position-water.mist_homes[i]
		check(absf(offset.x) <= 0.75 and absf(offset.z) <= 0.75,"mist jitter matches random_f32_around_zero(150)")
		check(water.mists[i].material_override.albedo_color.a >= 200.0/255.0 and water.mists[i].material_override.albedo_color.a < 250.0/255.0,"mist opacity remains in its native range")
	water.set_water_height(-800)
	var lake := water.to_global(Vector3(20,0,20))
	check(is_equal_approx(water.water_level_at(lake),water.to_global(Vector3(0,-8,0)).y),"drained water uses native Y=-800 in both regions")
	check(water.water_level_at(water.to_global(Vector3(-90,0,90))) < -10000,"water provider rejects dry ground outside both regions")
	SaveManager.active_save.stars = 0
	population._configure_grates()
	check(level.get_node("CannonGrate").visible,"cannon grate remains closed below 120 stars")
	SaveManager.active_save.moat_drained = true
	population._configure_grates()
	check(not level.get_node("MoatGrates").visible,"drained moat removes its grilles")
	var yoshi := population.find_child("Yoshi",true,false)
	yoshi.floor_initialized = true
	yoshi.state = 5
	yoshi.timer = 0
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	mario.lives = 99
	yoshi._tick()
	check(mario.lives == 100,"Yoshi grants lives on every fourth native tick")
	yoshi._tick()
	check(CustomGlobals.get_meta("special_triple_jump",false) and yoshi.state == 3,"Yoshi enables the special triple jump and begins his departure")
	mario.action = LibSM64.ACT_TRIPLE_JUMP
	mario._tick()
	check(mario._mario_interpolator.mario_state_current.action == LibSM64.ACT_SPECIAL_TRIPLE_JUMP,"Yoshi's reward executes the native special triple jump")
	yoshi._tick()
	check(yoshi.owns_player and yoshi.shot.active,"Yoshi's departure owns a camera shot and holds player movement")
	yoshi.state = 4
	yoshi.global_position = population.to_world(Vector3(-1400,2000,-5912))
	yoshi._tick()
	check(yoshi.state == 6 and CustomGlobals.get_meta("yoshi_departed",false),"Yoshi marks his session departure below native Y=2100")
	for i in 15: yoshi._tick()
	check(yoshi.is_queued_for_deletion() and mario.play_mode == LibSM64Mario.PlayMode.NORMAL,"Yoshi returns the camera and movement after the native final hold")
	CustomGlobals.set_meta("special_triple_jump",false)
	water.set_water_height(-81)
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	mario.teleport(population.fish_source.global_position)
	population._tick()
	check(population.fish_spawned and population.fish.size() == 20,"approaching the lake spawns the original school of twenty blue fish")
	for fish in population.fish:
		fish.set_physics_process(false)
		fish._tick()
		fish._tick()
		check(fish.state in [1,2] and fish.actor.meshes.size() == 2,"fish initialize and swim using the extracted native model")
	var group: Dictionary = population.triplets[0]
	mario.teleport(population.to_world(group.point))
	population._tick()
	check(group.spawned and group.nodes.size() == 3,"triplet butterflies spawn only when approached within 200 units")
	var rewards := 0
	for butterfly in group.nodes:
		butterfly.set_physics_process(false)
		if butterfly.triplet_reward: rewards += 1
		butterfly._tick()
	check(rewards == 1,"exactly one nonexplosive triplet butterfly can produce a 1-Up")
	var bird: Node3D = population.bird_sources[0]
	mario.teleport(bird.global_position)
	var count_before: int = population.get_child_count()
	bird._tick()
	check(bird.state == 1 and population.get_child_count() == count_before+6,"an approached spawner releases six followers and flies away itself")
	print("Castle environment: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
