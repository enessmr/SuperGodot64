extends Node3D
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
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	await get_tree().physics_frame
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.position = Vector3(0, 0, -5)
	var chomp := preload("res://assets/chain_chomp_3d.tscn").instantiate() as ChainChomp3D
	add_child(chomp)
	chomp.mario = mario
	chomp.set_process(false)
	chomp.set_physics_process(false)
	await get_tree().process_frame
	chomp.post.set_physics_process(false)
	var bomb := BobOmb3D.new()
	bomb.position = Vector3(0, 0.3, -2)
	bomb.coin_scene = null
	add_child(bomb)
	bomb.mario = mario
	bomb.set_physics_process(false)
	bomb.held_state = BobOmb3D.HeldState.THROWN
	for frame in 10:
		bomb._step()
		if bomb.state == BobOmb3D.BobOmbState.EXPLODE:
			break
	check(bomb.state == BobOmb3D.BobOmbState.EXPLODE, "thrown Bob-omb explodes on contact with Chomp")
	check(chomp._object_attack_pending, "contact queues the decomp attack response")
	chomp._tick()
	check(chomp.lunging and is_zero_approx(chomp.speed), "attack enters lunge and cancels forward motion")
	check(is_equal_approx(chomp.speed_y, 300.0 / LibSM64.scale_factor), "attack sets native 300-unit upward velocity")
	check(is_equal_approx(chomp.chain_length * 5.0, 900.0 / LibSM64.scale_factor), "attack extends the tether to 900 units")
	check(is_equal_approx(chomp.target_pitch, -TAU * 0x3000 / 65536.0), "attack uses native upward target pitch")
	var start := chomp.global_position
	chomp._tick()
	check(is_equal_approx(chomp.global_position.y - start.y, 296.0 / LibSM64.scale_factor), "next native frame moves upward after four units of gravity")
	check(is_equal_approx(chomp.global_position.x, start.x) and is_equal_approx(chomp.global_position.z, start.z), "blast does not add horizontal movement")
	check(chomp.pitch < 0.0 and chomp.get_node("Model").basis.is_equal_approx(Basis(Vector3.RIGHT, chomp.pitch).scaled(chomp.get_node("Model").scale)), "blast initially pitches the rendered Chomp upward")
	var reached_tether := false
	for frame in 8:
		chomp._tick()
		reached_tether = reached_tether or chomp.restricted
		check(chomp.global_position.distance_to(chomp.pivot) <= 900.0 / LibSM64.scale_factor + 0.0001, "blast remains constrained by its chain")
	check(reached_tether and chomp.speed_y > 0.0, "tether preserves vertical launch velocity when forward speed is zero")
	check(is_zero_approx(chomp.pitch), "zero-forward blast returns from its one-frame lunge pitch to native turn behavior")
	for frame in 160:
		chomp._tick()
		if chomp.grounded:
			break
	check(chomp.grounded and chomp.state == ChainChomp3D.State.CHAINED, "Chomp falls back to the ground without releasing the post")
	bomb.queue_free()
	await get_tree().process_frame
	var miss := BobOmb3D.new()
	add_child(miss)
	miss.set_physics_process(false)
	miss.global_position = chomp.global_position + Vector3(2.26, 0, 0)
	miss._check_object_attacks()
	check(not chomp._object_attack_pending, "Bob-omb outside combined horizontal radii does not attack")
	miss.global_position = chomp.global_position + Vector3(0, 3.21, 0)
	miss._check_object_attacks()
	check(not chomp._object_attack_pending, "Bob-omb above Chomp's hitbox does not attack")
	miss.global_position = chomp.global_position - Vector3(0, 1.14, 0)
	miss._check_object_attacks()
	check(not chomp._object_attack_pending, "Bob-omb below Chomp's hitbox does not attack")
	chomp.state = ChainChomp3D.State.DONE
	miss.global_position = chomp.global_position
	miss._check_object_attacks()
	check(not chomp._object_attack_pending, "finished Chomp cannot receive attacks")
	print("Chain Chomp Bob-omb regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
