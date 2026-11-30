extends Node

class_name YoshiWaterAllergyTest

## Quick test suite for Yoshi's water allergy.
## Drop this in the project root, add it as an autoload or instance it in a test scene, then run.

var passed := 0
var failed := 0

func _ready() -> void:
	_print("=== Yoshi Water Allergy Tests ===")
	_run_tests()
	_print_summary()

func _run_tests() -> void:
	var yoshi := Yoshi3D.new()
	var root := get_tree().get_current_scene()
	if root == null:
		root = Node.new()
		get_tree().get_root().add_child(root)
	root.add_child(yoshi)

	# --- Test 1: exports exist with sane defaults ---
	assert_export(yoshi, "water_allergy_enabled", true)
	assert_export(yoshi, "water_damage", 10)
	assert_export(yoshi, "water_reaction_duration", 1.5)
	assert_export(yoshi, "water_group", "water")
	assert_export(yoshi, "water_collision_mask", -1)

	# --- Test 2: signal exists ---
	assert_signal(yoshi, "water_allergy_triggered")

	# --- Test 3: internal state starts clean ---
	assert_state(yoshi, "_water_allergy_timer", 0.0)
	assert_state(yoshi, "_in_water", false)

	# --- Test 4: dry land -> no water detected ---
	yoshi._ready()
	var touching := yoshi._is_touching_water()
	_pass_if(touching == false, "no water nearby -> _is_touching_water() == false")
	yoshi.queue_free()

	# --- Test 5: mounted yoshi does not trigger allergy ---
	yoshi = Yoshi3D.new()
	root.add_child(yoshi)
	yoshi._ready()
	yoshi.mounted = true
	var was_triggered := false
	yoshi.water_allergy_triggered.connect(func(dmg): was_triggered = true)
	yoshi._physics_process(0.016)
	_pass_if(not was_triggered, "mounted yoshi does not trigger water allergy")
	yoshi.queue_free()

	_print("=== tests complete ===")

func _print_summary() -> void:
	var total := passed + failed
	_print("results: %d passed, %d failed out of %d" % [passed, failed, total])

func _pass_if(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		_print("PASS: " + message)
	else:
		failed += 1
		_print("FAIL: " + message)

func assert_export(obj: Object, prop: String, expected: Variant) -> void:
	var actual := obj.get(prop)
	_pass_if(actual == expected, "export %s == %s (got %s)" % [prop, str(expected), str(actual)])

func assert_signal(obj: Object, signal: String) -> void:
	_pass_if(obj.has_signal(signal), "signal %s exists" % signal)

func assert_state(obj: Object, prop: String, expected: Variant) -> void:
	var actual := obj.get(prop)
	_pass_if(actual == expected, "state %s == %s (got %s)" % [prop, str(expected), str(actual)])

func _print(msg: String) -> void:
	print("[YoshiWaterAllergyTest] " + msg)