extends Node3D
var failures := 0
var checks := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	var fx := SM64ParticleSystem.new()
	add_child(fx)
	fx.set_process(false)
	var at := Vector3(3,4,5)
	SM64RNG.reset(0)
	fx.emit_coin_pickup(at)
	check(fx.particles.size() == 1 and SM64RNG.calls == 2, "golden-coin spawner emits its first child using two RNG draws")
	var first := fx.particles[0]
	for age in 10:
		if age > 0: fx.tick(0,Vector3.ZERO,0)
		fx._render(first,1)
		var texture := fx._texture("sparkle",5 - mini(age,7) / 2)
		check(first.material.albedo_texture == texture,"coin sparkle follows native animState at tick %d" % age)
		check(is_equal_approx(first.size, 1.0 if age < 8 else 0.6), "coin sparkle matches eight frames then two scaled frames")
	check(SM64RNG.calls == 6,"golden-coin spawner creates exactly three randomized children")
	for i in 3: fx.tick(0,Vector3.ZERO,0)
	check(fx.particles.is_empty(),"coin pickup ends after the last native child expires")
	fx.clear()
	SM64RNG.reset(0)
	fx.emit_sparkle_spawn(at)
	first = fx.particles[0]
	check(first.model == "sparkle_animation" and SM64RNG.calls == 4,"star sparkle uses XYZ randomization and random scale")
	var sequence := [0,1,2,3,4,3,2,1,0]
	for age in 9:
		if age > 0: fx.tick(0,Vector3.ZERO,0)
		check(first.material.albedo_texture == fx._texture("sparkle_animation",sequence[age]),"bhvSparkle uses the nine-state geo layout at tick %d" % age)
	check(SM64RNG.calls == 12,"bhvSparkleSpawn runs for timer 0..2")
	for i in 3: fx.tick(0,Vector3.ZERO,0)
	check(fx.particles.is_empty(),"star sparkle children expire")
	fx.clear()
	var rng_before := SM64RNG.calls
	fx.emit_celebration_sparkle(at)
	first = fx.particles[0]
	check(first.at.is_equal_approx(at + Vector3.UP * 0.1),"celebration sparkle applies graphYOffset and first 15-unit fall")
	for i in 12: fx.tick(0,Vector3.ZERO,0)
	check(is_equal_approx(first.at.y,at.y + 0.1 - 12 * 0.15),"celebration sparkle falls fifteen units each tick")
	fx.tick(0,Vector3.ZERO,0)
	check(fx.particles.is_empty() and SM64RNG.calls == rng_before,"celebration sparkle expires without random draws")
	var star := load("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
	add_child(star)
	star.set_process(false)
	star.set_physics_process(false)
	star._spawn_sparkle()
	check(star._spawn_particles.particles.size() == 1 and star._spawn_particles.autonomous,"spawned stars use the native emitter on an independent cutscene clock")
	check(star.find_children("*","AnimatedSprite3D",true,false).is_empty(),"star particles do not instantiate authored SpriteFrames animations")
	star.queue_free()
	fx.queue_free()
	print("Native sparkle behaviors: %d checks, %d failures" % [checks,failures])
	get_tree().quit(1 if failures else 0)
