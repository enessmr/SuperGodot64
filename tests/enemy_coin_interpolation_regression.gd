extends Node3D

var failures := 0
var checks := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(100,1,100)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = box.create_convex_shape()
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position.x = -20
	add_child(mario)
	mario.camera = self
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var goomba := preload("res://assets/goomba_3d.tscn").instantiate() as Goomba3D
	goomba.position = Vector3(10,0,0)
	add_child(goomba)
	goomba.mario = mario
	goomba.set_process(false)
	goomba.set_physics_process(false)
	goomba._floor_initialized = true
	goomba.coin_scene = null
	goomba.receive_attack(Goomba3D.Attack.STOMP)
	goomba._physics_process(Goomba3D.STEP)
	var collision := goomba.global_transform
	var previous := goomba._previous_model_pose
	var current := goomba._model_pose
	check(not previous.basis.get_scale().is_equal_approx(current.basis.get_scale()), "squash advances scale on a native tick")
	for fraction in [0.0, 0.25, 0.5, 0.75, 1.0]:
		goomba._render_visual(fraction)
		var expected := goomba._previous_pose.interpolate_with(goomba._current_pose,fraction) * previous.interpolate_with(current,fraction)
		check(goomba.model.global_transform.is_equal_approx(expected), "squash renders its intermediate scale at %s" % fraction)
		check(goomba.global_transform.is_equal_approx(collision) and goomba._model_pose.is_equal_approx(current), "squash rendering leaves simulation unchanged")
	goomba._render_visual(0.25)
	goomba._physics_process(Goomba3D.STEP)
	check(goomba._previous_model_pose.is_equal_approx(current), "next squash tick restores the simulation scale rather than rendered scale")
	goomba.interpolate = false
	goomba._process(0)
	check(goomba.model.global_transform.is_equal_approx(goomba._current_pose * goomba._model_pose), "Goomba interpolation switch shows current squash pose")

	var coin := Coin3D.new()
	coin.position = Vector3(0,10,0)
	add_child(coin)
	coin.set_process(false)
	coin.set_physics_process(false)
	coin.moving_coin = true
	coin._velocity = Vector3(3,4,0)
	coin._process_moving_coin(Coin3D.STEP)
	collision = coin.global_transform
	for fraction in [0.0, 0.25, 0.5, 0.75, 1.0]:
		coin._render_visual(fraction)
		var expected := coin._visual_previous.interpolate_with(coin._visual_current,fraction) * coin._sprite_rest
		check(coin.sprite.global_transform.is_equal_approx(expected), "coin renders between native motion ticks at %s" % fraction)
		check(coin.global_transform.is_equal_approx(collision), "coin rendering leaves collection hitbox unchanged")
	coin.interpolate = false
	coin._process(0)
	check(coin.sprite.global_transform.is_equal_approx(coin.global_transform * coin._sprite_rest), "coin interpolation switch shows current native pose")
	coin.interpolate = true
	coin.position = Vector3(8,10,0)
	coin._process(0)
	check(coin.sprite.global_transform.is_equal_approx(coin.global_transform * coin._sprite_rest), "coin repositioning resets visual history without streaking")
	var reference := Vector3.ZERO
	for hz in [30,60,120]:
		var sample := Coin3D.new()
		sample.position = Vector3(0,20,0)
		add_child(sample)
		sample.set_process(false)
		sample.set_physics_process(false)
		sample.moving_coin = true
		sample._velocity = Vector3(3,4,0)
		for frame in hz:
			sample._process_moving_coin(1.0 / hz)
			sample._render_visual(0.37)
		if hz == 30: reference = sample.global_position
		check(sample.global_position.is_equal_approx(reference), "coin motion is unchanged at %d physics Hz" % hz)
		sample.queue_free()

	var bomb := preload("res://assets/bob_omb_3d.tscn").instantiate() as BobOmb3D
	bomb.position = Vector3(10,0,10)
	add_child(bomb)
	bomb.mario = mario
	bomb.find_mario()
	bomb.set_process(false)
	bomb.set_physics_process(false)
	bomb._floor_initialized = true
	bomb.state = BobOmb3D.BobOmbState.EXPLODE
	bomb._action_timer = 1
	bomb._physics_process(BobOmb3D.STEP)
	collision = bomb.global_transform
	bomb._render_visual(0.5)
	check(bomb.model.global_transform.is_equal_approx(bomb._visual_previous.interpolate_with(bomb._visual_current,0.5)), "Bob-omb swelling interpolates its full visual transform")
	check(bomb.global_transform.is_equal_approx(collision), "Bob-omb interpolation leaves collision unchanged")
	check(bomb.process_priority > mario.process_priority, "carried Bob-ombs render after Mario's interpolated hand pose")

	var fx := SM64ParticleSystem.new()
	add_child(fx)
	fx.set_process(false)
	fx.emit_object_mist(Vector3.ZERO,46,1)
	var particle := fx.particles[0]
	fx._render(particle,0)
	check(particle.visual.scale.is_equal_approx(Vector3.ONE * particle.size), "new particles use their configured scale without default-pose interpolation")
	fx.tick(0,Vector3.ZERO,0)
	var native_size := particle.size
	fx._render(particle,0.5)
	check(is_equal_approx(particle.visual.scale.x,lerpf(particle.previous_size,particle.size,0.5)), "particle growth/shrinking interpolates")
	check(is_equal_approx(particle.material.albedo_color.a,lerpf(particle.previous_alpha,particle.alpha,0.5)), "particle fading interpolates")
	check(is_equal_approx(particle.size,native_size), "particle rendering leaves native state unchanged")
	fx.clear()
	fx.emit_tree_leaf(Vector3(0,10,0),false,true)
	particle = fx.particles[0]
	fx.tick(0,Vector3.ZERO,0)
	fx._render(particle,0.5)
	var first := particle.previous_rotation
	var second := particle.rotation
	var history = preload("res://assets/sm64_visual_interpolator.gd")
	var rotation := Quaternion.from_euler(Vector3(history.interpolate_angle(first.x,second.x,0.5),history.interpolate_angle(first.y,second.y,0.5),history.interpolate_angle(first.z,second.z,0.5)))
	check(particle.visual.basis.orthonormalized().is_equal_approx(Basis(rotation)), "leaf rotation interpolates between native poses")

	for node in [goomba,coin,bomb,fx]: node.queue_free()
	mario.delete()
	mario.queue_free()
	await get_tree().process_frame
	LibSM64Global.terminate()
	print("Enemy/coin interpolation: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
