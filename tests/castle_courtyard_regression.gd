extends Node3D

const COURTYARD = preload("res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Courtyard/Peach's Castle Courtyard/castle_courtyard.tscn")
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
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	for stars in [0, 12]:
		SaveManager.active_save["stars"] = stars
		var courtyard := COURTYARD.instantiate()
		add_child(courtyard)
		courtyard.lib_sm_64_mario.set_process(false)
		check(courtyard._libsm64_was_init, "courtyard initializes at %d stars" % stars)
		var water := courtyard.find_child("Mesh15", true, false) as MeshInstance3D
		check(water != null and not water.is_in_group("libsm64_static_surfaces"), "fountain water is visual, not a solid floor")
		check(is_equal_approx(courtyard.water_level_at(Vector3(0, 0, -17.4)), 0.51), "fountain supplies its visible water height")
		check(courtyard.water_level_at(Vector3(0, 0, 0)) < -10000.0, "dry courtyard has no water level")
		courtyard.lib_sm_64_mario.teleport(Vector3(4, 3, -17.4))
		for tick in 90:
			await get_tree().physics_frame
		check(courtyard.lib_sm_64_mario.global_position.y < 0.5, "Mario falls below the fountain surface")
		for index in 4:
			var sign := courtyard.get_node_or_null("CourtyardSign%d" % index)
			check(sign != null and sign.visual != null, "sign %d has a model" % index)
		for tick in 5:
			await get_tree().physics_frame
		for index in 4:
			var sign := courtyard.get_node_or_null("CourtyardSign%d" % index)
			check(sign.floor_initialized, "sign %d has collision and can be read" % index)
		check(courtyard.get_node_or_null("CageBoo") != null if stars >= 12 else courtyard.get_node_or_null("CageBoo") == null, "cage Boo uses 12 star gate")
		var boo_count := 0
		for child in courtyard.get_children():
			if child.name.begins_with("CourtyardBoo"):
				boo_count += 1
		check(boo_count == (9 if stars >= 12 else 0), "three Boo triplets use 12 star gate")
		courtyard.queue_free()
		await get_tree().process_frame
	print("Castle courtyard regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
