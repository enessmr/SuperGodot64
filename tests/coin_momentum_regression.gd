extends Node3D
var checks := 0
var failures := 0
var frame := 0
var ran := false
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func body(at: Vector3, size: Vector3) -> StaticBody3D:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = at
	add_child(floor_body)
	return floor_body
func _ready() -> void:
	body(Vector3(0, -0.5, 0), Vector3(100, 1, 100))
	body(Vector3(5, 2, 0), Vector3(0.2, 4, 20))
	var platform := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8, 8)
	collision.shape = plane.create_trimesh_shape()
	platform.add_child(collision)
	platform.position = Vector3(30, 5, 0)
	add_child(platform)
	var slope := body(Vector3(-20, 6, -20), Vector3(20, 0.2, 10))
	slope.rotation.z = PI / 6.0
func coin(at: Vector3, speed: Vector3) -> Coin3D:
	var sample := Coin3D.new()
	sample.position = at
	add_child(sample)
	sample.set_physics_process(false)
	sample.moving_coin = true
	sample._velocity = speed
	return sample
func _physics_process(_delta: float) -> void:
	frame += 1
	if ran or frame < 3:
		return
	ran = true
	_run()
	print("Coin momentum regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
func _run() -> void:
	var air := coin(Vector3(-10, 8, 0), Vector3(3, 6, 0))
	air._process_moving_coin(1.0 / 30.0)
	check(is_equal_approx(air._velocity.x, 2.97), "Air drag matches the decomp's quadratic component drag")
	check(is_equal_approx(air.position.x, -9.901), "Coin carries sideways momentum while rising")
	check(is_equal_approx(air._velocity.y, 4.8), "Gravity uses native four units per tick")
	var descending := coin(Vector3(-5, 1.4, 0), Vector3(1, -0.1, 0))
	descending._process_moving_coin(1.0 / 30.0)
	check(descending.position.y > 1.3 and descending._velocity.y < 0, "Descending coin does not snap to the floor half a metre early")
	var bounce := coin(Vector3(0, 0.074, 0), Vector3(3, -6, 0))
	bounce._process_moving_coin(1.0 / 30.0)
	check(bounce._velocity.y > 4.9 and bounce._bounce_count == 1, "Landing rebounds with native 0.7 bounciness")
	check(is_equal_approx(bounce._velocity.x, 2.97), "Floor impact preserves horizontal momentum")
	check(bounce._spawn_collectible, "First descent enables collection even if it bounces in the same tick")
	var wall := coin(Vector3(4.85, 2, 0), Vector3(3, 0, 0))
	wall._process_moving_coin(1.0 / 30.0)
	check(wall._velocity.x < -2.9 and wall.position.x < 4.9, "Wall impact reflects the coin without killing sideways speed")
	var ground := coin(Vector3(-10, 0.023, 5), Vector3(3, 0, 0))
	for tick in 30:
		ground._process_moving_coin(1.0 / 30.0)
	check(ground.position.x > -7.5, "Grounded coin travels more than 2.5 metres in the first second")
	check(ground._velocity.x > 2.2 and ground._grounded, "Ground drag slows coins gently rather than stopping them abruptly")
	check(absf(ground.position.y - 0.023) < 0.001, "Sliding coin remains on the floor without accumulating height")
	var settled := coin(Vector3(-10, 4, -5), Vector3(2, -4, 0))
	for tick in 180:
		settled._process_moving_coin(1.0 / 30.0)
	check(settled._grounded and settled._bounce_count > 1 and settled._velocity.x > 0.8, "Coin completes successive bounces while retaining sideways momentum")
	var reference_position := Vector3.ZERO
	var reference_velocity := Vector3.ZERO
	for hz in [30, 60, 120]:
		var sample := coin(Vector3(-20, 4, 10), Vector3(3, 5, 0))
		for tick in hz * 2:
			sample._process_moving_coin(1.0 / hz)
		if hz == 30:
			reference_position = sample.global_position
			reference_velocity = sample._velocity
		check(sample.global_position.is_equal_approx(reference_position) and sample._velocity.is_equal_approx(reference_velocity), "Momentum and bounces are unchanged at %d Hz" % hz)
	var lifetime := coin(Vector3(-20, 0.023, -10), Vector3.ZERO)
	for tick in 399:
		lifetime._process_moving_coin(1.0 / 30.0)
	check(lifetime.visible and not lifetime.is_queued_for_deletion(), "Spawned coin remains visible for the original 400 native ticks")
	for tick in 2:
		lifetime._process_moving_coin(1.0 / 30.0)
	check(not lifetime.visible, "Coin flickers on alternate native ticks after 400")
	for tick in 42:
		lifetime._process_moving_coin(1.0 / 30.0)
	check(lifetime.is_queued_for_deletion(), "Coin despawns after the source blink sequence")

	for hz in [30, 60, 120]:
		var embedded := coin(Vector3(0, 0.01, -15), Vector3(2, -1, 0))
		var cleared := true
		for tick in hz * 2:
			embedded._process_moving_coin(1.0 / hz)
			if tick >= hz / 30 - 1:
				cleared = cleared and embedded.global_position.y >= 0.013
		check(cleared, "Low-spawned loot recovers its embedded bottom at %d Hz" % hz)
	var launching := coin(Vector3(0, 0.01, -20), Vector3(2, 15, 0))
	launching._process_moving_coin(1.0 / 30.0)
	check(launching.position.y > 0.4 and launching._velocity.y > 13, "Resolving a low loot spawn preserves its upward launch")
	for speed_y in [-1.0, -23.4]:
		var thin := coin(Vector3(30, 5.01, 0), Vector3(1, speed_y, 0))
		thin._process_moving_coin(1.0 / 30.0)
		check(thin.global_position.y >= 5.013, "Embedded coin stays above a single-sided thin floor at speed %s" % speed_y)
	var fast := coin(Vector3(30, 7, 0), Vector3(2, -23.4, 0))
	for tick in 10:
		fast._process_moving_coin(1.0 / 30.0)
	check(fast.global_position.y >= 5.013, "Terminal-speed coin cannot tunnel through a single-sided platform")
	var beneath := coin(Vector3(30, 3, 0), Vector3.ZERO)
	beneath._process_moving_coin(1.0 / 30.0)
	check(beneath.position.y < 3, "Floor recovery does not pull a coin onto a platform overhead")
	var ramp := coin(Vector3(-20, 6.11547 + 0.023, -20), Vector3(3, 0, 0))
	var stayed_above := true
	for tick in 30:
		ramp._process_moving_coin(1.0 / 30.0)
		var floor_y := 6.11547 + (ramp.position.x + 20.0) * tan(PI / 6.0)
		stayed_above = stayed_above and ramp.position.y - 0.013 >= floor_y - 0.001
	check(stayed_above, "Coin cannot slide below an uphill floor between contacts")
