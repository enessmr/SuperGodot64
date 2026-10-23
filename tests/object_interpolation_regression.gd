extends Node3D
const History = preload("res://assets/sm64_visual_interpolator.gd")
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
	var root := Node3D.new()
	add_child(root)
	var visual := Node3D.new()
	root.add_child(visual)
	var history := History.new()
	history.add_visual(visual)
	history.begin_tick()
	root.position.x = 2
	history.end_tick()
	history.render(0.5)
	check(is_equal_approx(visual.global_position.x, 1), "visual renders the midpoint between native ticks")
	check(is_equal_approx(root.global_position.x, 2), "rendering does not move simulation root")
	history.begin_tick()
	check(is_zero_approx(visual.position.x), "next tick restores visual local pose")
	root.position.x = 4
	history.end_tick()
	history.render(0.5)
	check(is_equal_approx(visual.global_position.x, 3), "render feedback does not accumulate into motion")
	history.render(1)
	check(is_equal_approx(visual.global_position.x, 4), "disabled interpolation displays current pose")
	history.begin_tick()
	visual.hide()
	root.position.x = 8
	history.end_tick()
	history.begin_tick()
	visual.show()
	root.position.x = 12
	history.end_tick()
	history.render(0.5)
	check(is_equal_approx(visual.global_position.x, 12), "reappearing visual discards hidden history like Render96")
	visual.queue_free()
	await get_tree().process_frame
	history.begin_tick()
	history.render(0.5)
	check(history.current.is_empty(), "deleted visuals are safely removed from history")
	var pole := preload("res://assets/poundable_pole_3d.tscn").instantiate()
	add_child(pole)
	pole.set_physics_process(false)
	pole.set_process(false)
	pole.pound()
	pole._tick()
	var sim_y: float = pole.global_position.y
	pole._visual_interpolator.render(0.5)
	check(is_equal_approx(pole.get_node("Model").global_position.y, sim_y * 0.5), "pole model interpolates its sink")
	check(is_equal_approx(pole.collider.global_position.y, sim_y), "pole collision stays at the native sink position")
	var chomp := preload("res://assets/chain_chomp_3d.tscn").instantiate()
	add_child(chomp)
	chomp.set_physics_process(false)
	chomp.set_process(false)
	await get_tree().process_frame
	chomp._tick()
	var chomp_pose: Transform3D = chomp.global_transform
	chomp._visual_interpolator.render(0.5)
	var model: Node3D = chomp.get_node("Model")
	var expected: Transform3D = chomp._visual_interpolator.previous[model].interpolate_with(chomp._visual_interpolator.current[model], 0.5)
	check(model.global_transform.is_equal_approx(expected), "Chain Chomp model interpolates between native poses")
	check(chomp.global_transform.is_equal_approx(chomp_pose), "Chain Chomp rendering leaves collision root unchanged")
	var ball: Node3D = chomp.balls[0]
	expected = chomp._visual_interpolator.previous[ball].interpolate_with(chomp._visual_interpolator.current[ball], 0.5)
	check(ball.global_transform.is_equal_approx(expected), "independent chain links interpolate their native poses")
	var effect := preload("res://assets/bob_omb_explosion.tscn").instantiate()
	add_child(effect)
	effect.set_physics_process(false)
	effect.set_process(false)
	effect._physics_process(2.0 / 30.0)
	effect._render_visual(0.5)
	check(effect.visual.scale.is_equal_approx(effect._scale_previous.lerp(effect._scale_current, 0.5)), "explosion scale interpolates between native frames")
	check(is_equal_approx(effect._material.albedo_color.a, lerpf(effect._alpha_previous, effect._alpha_current, 0.5)), "explosion opacity interpolates with scale")
	for fps in [30, 60, 120]:
		var sample := preload("res://assets/bob_omb_explosion.tscn").instantiate()
		add_child(sample)
		sample.set_physics_process(false)
		sample.set_process(false)
		for frame in int(fps / 5.0):
			sample._physics_process(1.0 / fps)
		check(sample._timer == 6, "explosion native clock is unchanged at %d Hz" % fps)
		sample.queue_free()
	var spawner := GoombaSpawner3D.new()
	spawner.interpolate = false
	spawner.formation = GoombaSpawner3D.Formation.SINGLE
	add_child(spawner)
	spawner.set_physics_process(false)
	spawner._spawn()
	check(spawner.spawned.size() == 1 and not spawner.spawned[0].interpolate, "Goomba spawner passes interpolation setting")
	var pair := preload("res://models/elevators.tscn").instantiate()
	pair.interpolate = false
	add_child(pair)
	check(not pair.get_node("Platform1").interpolate and not pair.get_node("Platform2").interpolate, "elevator group passes setting to both platforms")
	var koopa := preload("res://assets/koopa.tscn").instantiate() as Koopa3D
	koopa.race_mode = false
	add_child(koopa)
	koopa.set_process(false)
	koopa.set_physics_process(false)
	await get_tree().process_frame
	koopa._visual_interpolator.begin_tick()
	var previous_koopa_position := koopa.global_position
	koopa.position.x += 2.0
	koopa._visual_interpolator.end_tick()
	var collision_position := koopa.global_position
	koopa._visual_interpolator.render(0.5)
	for child_name in ["Shelled", "Shelless"]:
		var visual_root := koopa.get_node(child_name) as Node3D
		var expected_pose: Transform3D = koopa._visual_interpolator.previous[visual_root].interpolate_with(koopa._visual_interpolator.current[visual_root], 0.5)
		check(visual_root.global_transform.is_equal_approx(expected_pose), "Koopa %s visual interpolates movement independently of collision" % child_name)
	check(koopa.global_position == collision_position and not previous_koopa_position.is_equal_approx(collision_position), "Koopa visual smoothing never moves its simulation root")
	koopa._visual_interpolator.begin_tick()
	check(is_zero_approx(koopa.get_node("Shelled").position.x), "Koopa restores local simulation pose before the next physics update")
	koopa._visual_interpolator.end_tick()
	koopa.interpolate = false
	koopa._process(0.0)
	check(koopa.get_node("Shelled").global_transform.is_equal_approx(koopa._visual_interpolator.current[koopa.get_node("Shelled")]), "Koopa interpolation toggle displays the current simulation pose")
	koopa._physics_process(1.0 / 60.0)
	var koopa_native_pose := koopa.global_transform
	koopa._visual_interpolator.render(0.25)
	check(koopa.global_transform.is_equal_approx(koopa_native_pose), "actual Koopa physics updates retain their collision pose during rendering")
	var koopa_visual := koopa.get_node("Shelled") as Node3D
	var koopa_expected := History.interpolate_pose(koopa._visual_interpolator.previous[koopa_visual], koopa._visual_interpolator.current[koopa_visual], 0.25)
	check(koopa_visual.global_transform.is_equal_approx(koopa_expected), "Koopa physics callback captures native endpoints for smooth rendered motion")
	var trail := preload("res://assets/star_sparkle_trail.gd").new()
	add_child(trail)
	trail.set_process(false)
	trail.emit_at(Vector3(1, 2, 3))
	trail.advance_tick()
	trail._render(trail.particles[0], 0.5)
	check(trail.particles[0].visual.global_position.is_equal_approx(Vector3(1, 2 + 2.5 / LibSM64.scale_factor, 3)), "star sparkles interpolate their native falling motion")
	trail.advance_tick()
	trail._render(trail.particles[0], 1.0)
	check(is_equal_approx(trail.particles[0].visual.global_position.y, 2 - 20.0 / LibSM64.scale_factor), "sparkle render interpolation does not feed back into simulation")
	var wipe := preload("res://assets/warp_transition.gd").new()
	add_child(wipe)
	wipe.set_physics_process(false)
	wipe.set_process(false)
	for shape in ["color", "star", "circle", "mario", "bowser"]:
		wipe.start(shape, 16, Color.WHITE)
		wipe.step()
		wipe.step()
		wipe._render_progress(0.5)
		check(is_equal_approx(wipe.rect.material.get_shader_parameter("progress"), 1.5 / 15.0), "transition %s renders between native ticks" % shape)
		check(wipe.frame == 2 and wipe.active, "transition interpolation leaves native timing unchanged")
		wipe.interpolate = false
		wipe._render_progress(0.5)
		check(is_equal_approx(wipe.rect.material.get_shader_parameter("progress"), 2.0 / 15.0), "disabled transition interpolation shows current native tick")
		wipe.interpolate = true
		for tick in 14:
			wipe.step()
		check(not wipe.active and wipe.frame == 16, "interpolated transitions finish on original native tick")
	var clock := LibSM64Mario.new()
	add_child(clock)
	clock.play_mode = LibSM64Mario.PlayMode.PAUSED
	wipe.bind_mario(clock)
	wipe.start("star", 16, Color.BLACK)
	wipe.step()
	wipe._physics_process(1.0)
	wipe._process(0.0)
	check(wipe.frame == 1, "paused Mario freezes the native transition clock")
	check(is_equal_approx(wipe.rect.material.get_shader_parameter("progress"), 1.0 / 15.0), "frame advance displays the current transition tick without interpolation delay")
	clock.set_physics_process(false)
	for fps in [30, 60, 120]:
		wipe.start("circle", 16, Color.BLACK)
		for frame in int(fps / 5.0):
			wipe._physics_process(1.0 / fps)
		check(wipe.frame == 6, "menu transition clock retains 30 Hz timing at %d physics FPS" % fps)
	wipe.set_process(true)
	print("Object interpolation regression: ", checks, " checks, ", failures, " failures")
	get_tree().quit(1 if failures else 0)
