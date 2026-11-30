extends Node3D

const CHEST = preload("res://assets/jrb_treasure_chest.gd")
const BATTLEFIELD_OBJECTS = preload("res://assets/bob_objects/battlefield_objects.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var chest := CHEST.new()
	add_child(chest)
	chest.set_physics_process(false)
	check(chest._can_open_from(Vector3(0, 0, 1), PI), "JRB chest opens when Mario approaches and faces it")
	check(not chest._can_open_from(Vector3(0, 0, 1), 0.0), "JRB chest ignores Mario facing away")
	check(not chest._can_open_from(Vector3(0, 0, -1), 0.0), "JRB chest ignores approaches from behind")
	chest.active = true
	for tick in 32:
		chest._tick()
	check(is_equal_approx(chest._lid.rotation.x, -PI / 2.0), "JRB lid reaches the original 90-degree opening")
	chest.active = false
	for tick in 8:
		chest._tick()
	check(is_zero_approx(chest._lid.rotation.x), "JRB lid closes at the original faster rate")
	var population := BATTLEFIELD_OBJECTS.new()
	population.act = 2
	add_child(population)
	population._setup_race()
	check(is_instance_valid(population.race) and is_equal_approx(population.race.scale.x, 3.0), "Koopa the Quick is three times a normal Koopa")
	print("Bob/JRB actor accuracy: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
