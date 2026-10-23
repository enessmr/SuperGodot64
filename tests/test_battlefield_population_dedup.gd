extends Node

const BATTLEFIELD_SCENE: PackedScene = preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn")
const POPULATION_SCRIPT: Script = preload("res://assets/bob_objects/battlefield_objects.gd")

func test_active_scene_objects_are_detected_but_empty_placements_are_not() -> void:
	var level: Node3D = BATTLEFIELD_SCENE.instantiate() as Node3D
	var population: Node = POPULATION_SCRIPT.new() as Node
	population.set("level", level)
	assert(bool(population.call("_has_active_authored_macro", "macro_water_bomb_spawner", Vector3(3620, 4000, 4800))))
	assert(bool(population.call("_has_active_authored_macro", "macro_water_bomb_cannon_2", Vector3(1388, 2918, -2383))))
	assert(bool(population.call("_has_active_authored_macro", "macro_bobomb", Vector3(-3080, 0, -5200))))
	assert(bool(population.call("_has_active_authored_macro", "macro_bobomb_stationary", Vector3(1127, 2897, -2495))))
	assert(bool(population.call("_has_active_authored_macro", "macro_coin_ring_horizontal", Vector3(-6060, 1060, -5340))))
	assert(bool(population.call("_has_active_authored_macro", "macro_red_coin", Vector3(250, 1000, 1920))))
	assert(bool(population.call("_has_active_authored_macro", "macro_box_wing_cap", Vector3(400, 350, 6500))))
	assert(bool(population.call("_has_active_authored_macro", "macro_box_star_act_3", Vector3(5540, 3350, 1200))))
	assert(not bool(population.call("_has_active_authored_macro", "macro_red_coin", Vector3(-5500, 768, 2400))))
	assert(not bool(population.call("_has_active_authored_macro", "macro_box_wing_cap", Vector3(-6710, 1300, -2170))))
	population.free()
	level.free()
