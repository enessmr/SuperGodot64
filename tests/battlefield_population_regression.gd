extends Node
const LEVEL = preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn")
const POP = preload("res://assets/bob_objects/battlefield_objects.gd")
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
	for act in range(1, 7):
		CustomGlobals.selected_star_id = act
		var level: Node3D = LEVEL.instantiate()
		# Initialize population without booting the game or touching save files.
		level.set_script(null)
		var mario: LibSM64Mario = level.get_node("LibSM64Mario")
		get_tree().current_scene = self
		get_tree().root.add_child(level)
		get_tree().current_scene = level
		level.process_mode = Node.PROCESS_MODE_DISABLED
		var population := POP.new()
		level.add_child(population)
		population.populate(level, mario)
		for entry: Dictionary in population.PLACEMENTS.data.macros:
			var p: Array = entry.position
			check(population._has_active_authored_macro(entry.preset, Vector3(p[0], p[1], p[2])), "Act %d missing %s at %s" % [act, entry.preset, str(p)])
		check(population.population_counts.get("BubblyTree", 0) == 1, "Exactly one missing tree is supplemented")
		for entry: Dictionary in population.PLACEMENTS.data.specials:
			var p: Array = entry.position
			var target := POP.to_world(Vector3(p[0], p[1], p[2]))
			var found := false
			for tree in level.find_children("*", "MeshInstance3D", true, false):
				if tree is SM64Tree and tree.global_position.distance_to(target) < 0.5:
					found = true
			check(found, "All 17 special trees are present")
		for id in ["0B", "0C", "0D", "0E"]:
			var warp: Node3D = population.get_node("WARP_NODE_" + id)
			check(is_instance_valid(warp.destination) and warp.destination.destination == warp, "Warp pairs are reciprocal")
		check(population.get_node("AdviceBuddy").dialog_id == (2 if act == 1 else 3), "Advice buddy uses original dialog")
		check(not population.get_node("AdviceBuddy").opens_cannons, "Advice buddy never unlocks a cannon")
		check((population.race != null) == (act == 2), "Koopa the Quick appears only in act 2")
		check((population.king != null) == (act == 1), "King Bob-omb appears only in act 1")
		check(population.population_counts.get("PitBall", 0) == (2 if act == 1 else 3), "Pit ball count respects act")
		check(population.population_counts.get("WaterBombCannon", 0) == 0, "Existing water cannon is not duplicated")
		check(population.population_counts.get("BobOmb", 0) == 0, "Existing Bob-ombs are not duplicated")
		check(population.population_counts.get("CoinFormation", 0) == 0, "Existing coin formations are not duplicated")
		if act == 1:
			# An empty scene must still receive every supported enemy/formation type.
			var empty := Node3D.new()
			var fallback := POP.new()
			fallback.level = empty
			empty.add_child(fallback)
			for preset in ["macro_chain_chomp", "macro_wooden_post_1", "macro_goomba", "macro_goomba_triplet_spawner", "macro_cannon_closed", "macro_bobomb_stationary", "macro_coin_line_horizontal", "macro_coin_ring_horizontal", "macro_coin_ring_vertical_flying"]:
				for entry: Dictionary in population.PLACEMENTS.data.macros:
					if entry.preset != preset:
						continue
					var p: Array = entry.position
					var point := Vector3(p[0], p[1], p[2])
					check(not fallback._has_active_authored_macro(preset, point), "Empty scene lacks %s" % preset)
					fallback._add_macro(entry)
					check(fallback._has_active_authored_macro(preset, point), "Fallback restores %s" % preset)
					break
			empty.free()
		get_tree().root.remove_child(level)
		level.free()
		await get_tree().process_frame
	print("Battlefield population regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
