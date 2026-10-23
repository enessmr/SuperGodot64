extends Node
const CRATE = preload("res://assets/bob_objects/crate.gd")
const PROP = preload("res://assets/bob_objects/prop.gd")
const ACTOR = preload("res://assets/bob_objects/actor.gd")
const SURFACE = preload("res://assets/bob_objects/surface.gd")
var checks := 0
var failures := 0
var level: Node3D
var mario: LibSM64Mario
var population: Node3D
var handler: LibSM64SurfaceObjectsHandler
var frames := 0
var stage := 0
var cork: Node3D
var large: Node3D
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
	level = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	_boot.call_deferred()
func _boot() -> void:
	get_tree().root.add_child(level)
	get_tree().current_scene = level
func surface(at: Vector3, size: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	node.mesh = box
	node.position = at
	level.add_child(node)
	handler.load_surface_object(node)
	return node
func crate(at: Vector3, small: bool) -> Node3D:
	var box := CRATE.new()
	box.position = at
	box.small = small
	box.mario = mario
	level.add_child(box)
	return box
func tick(box: Node3D, count := 1) -> void:
	for i in count:
		box._physics_process(1.0 / 30.0)
func _physics_process(_delta: float) -> void:
	frames += 1
	if stage == 0 and frames > 15 and is_instance_valid(level) and level.battlefield_objects != null:
		get_tree().current_scene = level
		mario = level.get_node("LibSM64Mario")
		population = level.battlefield_objects
		handler = level.find_child("LibSM64SurfaceObjectsHandler", true, false)
		for node in [level] + level.find_children("*", "", true, false):
			node.set_physics_process(false)
			node.set_process(false)
		check(mario.id >= 0, "Native battlefield initializes")
		surface(Vector3(0, 69.5, 0), Vector3(30, 1, 30))
		wall = surface(Vector3(5, 72, 0), Vector3(0.3, 4, 20))
		cork = crate(Vector3(-6, 72, 0), true)
		large = crate(Vector3(10, 70, 0), false)
		large._bind()
		stage = 1
		frames = 0
	elif stage == 1 and frames > 2:
		stage = 2
		_run_checks()
func _run_checks() -> void:
	var signs := 0
	var dropped := 0
	for prop in population.get_children():
		if prop.get_script() != PROP or prop.kind != PROP.Kind.SIGN:
			continue
		signs += 1
		check(prop.floor_initialized, "Sign completes DROP_TO_FLOOR")
		var native: Dictionary = {}
		for entry: Dictionary in population.PLACEMENTS.data.macros:
			if entry.preset == "macro_wooden_signpost" and int(str(entry.parameter).trim_prefix("DIALOG_")) == prop.dialog_id:
				native = entry
		var point: Vector3 = population.to_world(Vector3(native.position[0], native.position[1], native.position[2]))
		check(Vector2(prop.global_position.x, prop.global_position.z).distance_to(Vector2(point.x, point.z)) < 0.001, "Sign keeps decomp X/Z")
		if prop.global_position.y < point.y - 0.05:
			dropped += 1
		var query := PhysicsRayQueryParameters3D.create(prop.global_position + Vector3.UP * 0.02, prop.global_position - Vector3.UP * 0.05, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
		query.exclude = [LibSM64SurfaceHandlerBase.object_collision_rid(prop.collider)]
		var hit := PhysicsSpaceQuery3D.intersect_ray(prop, query)
		check(not hit.is_empty(), "Sign rests on actual battlefield terrain")
		var front := Vector3(-cos(deg_to_rad(float(native.yaw))), 0, sin(deg_to_rad(float(native.yaw))))
		check(prop.global_basis.z.dot(front) > 0.999, "Sign front matches native yaw")
		check(handler.get_surface_object_id(prop.collider) >= 0, "Sign has original native collision")
		mario.teleport(prop.global_position + front)
		mario.face_angle = deg_to_rad(float(native.yaw)) + PI
		mario.action = LibSM64.ACT_IDLE
		check(prop.can_read_sign(), "Sign can be read from the front")
		var event := InputEventAction.new()
		event.action = mario.mario_inputs_button_b
		event.pressed = true
		prop._input(event)
		var dialog := get_tree().get_first_node_in_group("sm64_dialog")
		check(dialog != null and mario.play_mode == LibSM64Mario.PlayMode.PAUSED, "Actual read input starts dialog before Mario can punch")
		if dialog != null:
			dialog.free()

		mario.teleport(prop.global_position - front)
		check(not prop.can_read_sign(), "Sign cannot be read from the back")
	check(signs == 13 and dropped > 0, "All thirteen signs checked, including floating source placements")
	mario.teleport(Vector3(-5.1, 70, 0))
	mario.face_angle = 0
	mario.action = LibSM64.ACT_IDLE
	tick(cork)
	check(absf(cork.position.y - 70) < 0.001, "Cork box drops to floor")
	check(cork.collider == null and is_equal_approx(cork.visual.scale.x, 0.4), "Small cork box has native 0.4 scale and no solid platform")
	check(cork.coin_count == 3, "Small cork box contains three coins")
	var display: String = cork.visual.data.nodes[0].meshes[0]
	check(cork.visual.data.meshes[display][0].texture == "cork_box_surface.rgba16.png", "Cork texture uses anim state 1")
	Input.action_press(mario.mario_inputs_button_b)
	tick(cork)
	Input.action_release(mario.mario_inputs_button_b)
	check(cork.held and not cork.destroyed, "B picks up a cork box rather than breaking it")
	check(mario.has_meta(BobOmb3D.OWNER_META) and mario.get_meta(BobOmb3D.OWNER_META) == cork, "Cork shares Mario's single carry slot")
	var second := crate(Vector3(-8, 70, 0), true)
	check(not second.grab(), "Cannot hold two objects")
	tick(cork)
	mario.action = LibSM64.ACT_HOLD_JUMP
	tick(cork)
	check(cork.held and mario.action == LibSM64.ACT_HOLD_JUMP, "Cork stays held during a native carry jump")
	mario.action = LibSM64.ACT_HOLD_IDLE
	Input.action_press(mario.mario_inputs_button_b)
	tick(cork, 6)
	check(cork.held, "Ground throw retains cork for six frames")
	tick(cork)
	Input.action_release(mario.mario_inputs_button_b)
	check(cork.thrown and not cork.held and cork.velocity.is_equal_approx(Vector3(-0.4, 0.2, 0)), "Frame-seven throw uses native 40/20 velocity")
	check(not mario.has_meta(BobOmb3D.OWNER_META), "Throw clears ownership")
	cork.global_position = Vector3(0, 72, 0)
	cork.velocity = Vector3(0, -0.3, 0)
	mario.teleport(Vector3(-10, 70, 0))
	mario.action = LibSM64.ACT_IDLE
	tick(cork, 15)
	check(not cork.destroyed and cork.global_position.y >= 70, "Floor landing bounces and preserves cork")
	cork.global_position = Vector3(4.6, 71, 0)
	cork.velocity = Vector3(0.4, 0, 0)
	var coins_before := level.find_children("*", "Coin3D", true, false).size()
	tick(cork)
	check(cork.destroyed, "Thrown cork breaks on a wall")
	check(level.find_children("*", "Coin3D", true, false).size() == coins_before + 3, "Wall break spawns three coins once")
	cork.break_box()
	check(level.find_children("*", "Coin3D", true, false).size() == coins_before + 3, "Repeated break cannot duplicate coins")
	mario.teleport(cork.home + Vector3.RIGHT * 31)
	tick(cork)
	check(not cork.destroyed and cork.global_position.is_equal_approx(cork.home), "Leaving 3000-unit home radius respawns cork")
	var bounds: AABB = large.collider.mesh.get_aabb()
	check(bounds.size.is_equal_approx(Vector3(2, 2, 2)) and bounds.position.is_equal_approx(Vector3(-1, 0, -1)), "Large crate collision matches original 200-unit model")
	mario.teleport(large.global_position + Vector3.RIGHT * 1.2)
	mario.action = LibSM64.ACT_PUNCHING
	mario._flags |= LibSM64.MARIO_PUNCHING
	mario._mario_interpolator.mario_state_current.flags |= LibSM64.MARIO_PUNCHING
	mario.face_angle = PI
	check(not large._is_attacked(), "Punching away does not break a large crate")
	mario.face_angle = 0
	check(large._is_attacked(), "Active punch toward a large crate is recognized")
	tick(large)
	check(large.destroyed and handler.get_surface_object_id(large.collider) < 0, "Breaking a large crate removes native collision")
	check(level.get_node("ChainChompStar").star_id == 6 and population.stars_spawned[6] == level.get_node("ChainChompStar"), "Caged star uses mission six and reuses the authored star")
	check(not population.has_node("CourseStar6"), "No duplicate caged star")
	check(level.get_node("Sky Island/EBox1").star_id == 3 and level.get_node("Sky Island/Star").star_id == 3, "Island box and star use mission three")
	var heart := ACTOR.new()
	level.add_child(heart)
	heart.load_bob_actor("heart")
	check(heart.data.meshes[heart.data.nodes[0].meshes[0]][0].texture == "spinning_heart.rgba16.png", "Heart has its original texture rather than a blank quad")
	check(population.king.actor.data.billboards.size() == 7, "King retains all seven original billboard parts")
	for leaf in population.grill.collisions:
		check(leaf.mesh.get_aabb().size.y > 6.3, "Grill uses original 640-unit geometry")
	population.grill.activate()
	for i in 67:
		population.grill._physics_process(1.0 / 30.0)
	check(population.grill.open_ticks == 64, "Grill waits for switch press then opens for 64 ticks")
	var low_loot := Coin3D.new()
	low_loot.position = Vector3(-12, 70.01, -10)
	level.add_child(low_loot)
	low_loot.set_physics_process(false)
	low_loot.moving_coin = true
	low_loot._velocity = Vector3(2, -1, 0)
	low_loot._process_moving_coin(1.0 / 30.0)
	check(low_loot.global_position.y >= 70.013, "Low loot spawn recovers against the native surface collision bridge")
	check(low_loot._velocity.x > 1.9, "Native floor recovery preserves sideways momentum")
	for i in 60:
		low_loot._process_moving_coin(1.0 / 30.0)
	check(low_loot.global_position.y >= 70.013 and low_loot._grounded, "Recovered loot settles above native floor collision")
	print("Battlefield props regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
