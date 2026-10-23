extends Node3D
const PICKUP = preload("res://assets/box_pickup.gd")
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
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	await get_tree().physics_frame
	for flag in [LibSM64.MARIO_WING_CAP, LibSM64.MARIO_VANISH_CAP, LibSM64.MARIO_METAL_CAP]:
		var pickup = PICKUP.new()
		pickup.cap = flag
		add_child(pickup)
		pickup.set_physics_process(false)
		pickup.set_process(false)
		pickup.global_position = Vector3(0, 4, 0)
		pickup.launch(Vector3.RIGHT)
		check(pickup._visual.scale.is_equal_approx(Vector3.ONE * 0.25), "every cap uses original quarter scale, including wings")
		if flag != LibSM64.MARIO_VANISH_CAP:
			check(pickup._visual.basis.y.normalized().is_equal_approx(Vector3.DOWN), "inverted cap export receives 180-degree X correction")
		var gravity := 2.4 if flag == LibSM64.MARIO_METAL_CAP else 1.2
		pickup._tick()
		check(is_equal_approx(pickup._position_sim.x, 0.03) and is_equal_approx(pickup._position_sim.y, 4.0 + (20.0 - gravity) / 100.0), "native launch speed and gravity match first movement tick")
		check(pickup._yaw_units == 384, "cap spin uses original forward-speed multiplier before movement")
		var simulation: Vector3 = pickup._position_sim
		pickup._render_pose(0.5)
		check(pickup.global_position.is_equal_approx(Vector3(0, 4, 0).lerp(simulation, 0.5)), "cap position interpolates between native snapshots")
		check(pickup._position_sim.is_equal_approx(simulation), "rendering cannot modify cap simulation")
		pickup._tick()
		check(is_equal_approx(pickup._position_sim.x, 0.06), "next movement starts from simulation rather than halfway rendered pose")
		var landed := false
		for tick in 150:
			pickup._tick()
			if is_zero_approx(pickup._position_sim.y):
				landed = true
				break
		check(landed, "cap lands at floor origin without arbitrary lift")
		if flag == LibSM64.MARIO_METAL_CAP:
			check(pickup._velocity.y > 0.0 and not pickup._squash_active, "metal cap retains native bounce")
		else:
			check(pickup._velocity.y == 0.0 and pickup._squash_active, "wing/vanish cap cancel bounce and start landing squash")
			check(is_equal_approx(pickup._squash_y, cos(PI / 4.0) * 0.3 + 0.7), "landing squash starts at native phase 0x2000")
			for tick in 7:
				pickup._tick()
			check(not pickup._squash_active and is_equal_approx(pickup._squash_y, 1.0), "squash finishes after eight native ticks")
		pickup._timer = 300
		pickup._tick()
		check(pickup.visible, "cap is visible at timer 300")
		pickup._tick()
		check(not pickup.visible, "cap flickers on native odd timer 301")
		pickup._tick()
		check(pickup.visible, "cap flickers back on even timer 302")
		pickup._timer = 340
		pickup._tick()
		check(pickup.is_queued_for_deletion(), "cap despawns at original timer 340")
	await get_tree().process_frame
	print("Cap motion: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
