extends Node3D

const Particles = preload("res://assets/particles/sm64_particle_system.gd")
var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var system := Particles.new()
	add_child(system)
	var water := Node3D.new()
	water.set_script(preload("res://tests/particle_water_stub.gd"))
	add_child(water)
	system.water_provider = water
	for flag in Particles.FLAGS:
		system.clear()
		SM64RNG.reset(0)
		system.emit_flags(flag, Vector3.ZERO)
		for i in 15:
			system.tick(flag if flag in [Particles.Flag.FIRE, Particles.Flag.IDLE_WATER_WAVE] else 0, Vector3.ZERO, 0)
			for p in system.particles:
				check(p.visual.mesh != null, "effect %d has geometry" % flag)
				check(p.model in ["star", "triangle"] or p.material.albedo_texture != null, "effect %d has its texture" % flag)
		for i in 110:
			system.tick(0, Vector3.ZERO, 0)
		check(system.particles.is_empty(), "effect %d expires and releases particles" % flag)
		check(system._locks.is_empty(), "effect %d releases its active flag" % flag)
	system.clear()
	system.tick(Particles.Flag.DUST, Vector3.ZERO, 0)
	system.tick(Particles.Flag.DUST, Vector3.ZERO, 0)
	check(system.particles.size() == 4, "unchanged dust flags emit each native tick")
	system.clear()
	system.tick(Particles.Flag.HORIZONTAL_STAR, Vector3.ZERO, 0)
	check(system.particles.size() == 8, "ground pound has eight stars")
	var star := system.particles[0]
	check(star.material.billboard_keep_scale, "billboards preserve the decomp particle scale")
	var at := star.at
	system.tick(0, Vector3.ZERO, 0)
	check(is_equal_approx((star.at.y - at.y) * LibSM64.scale_factor, 14), "ground pound stars use decomp per-tick Y velocity")
	system.clear()
	system.tick(Particles.Flag.IDLE_WATER_WAVE, Vector3.ZERO, 0)
	for i in 30: system.tick(Particles.Flag.IDLE_WATER_WAVE, Vector3(i,0,0), 0)
	check(system.particles.size() == 1, "idle wave remains a single attached effect")
	check(system.particles[0].at.is_equal_approx(Vector3(29, 5.0 / LibSM64.scale_factor, 0)), "idle wave follows Mario at water level")
	system.tick(0, Vector3.ZERO, 0)
	check(system.particles.is_empty(), "idle wave ends when its flag clears")
	system.clear()
	system._spawn_fish(Vector3.ZERO)
	check(system.particles.size() == 1 and system.particles[0].visual.get_child_count() == 1, "rare shallow water fish has its decomp body and animated tail")
	system.tick(0, Vector3.ZERO, 0)
	check(system.particles[0].material.albedo_texture != null, "rare fish uses its extracted texture")
	system.clear()
	system.emit_water_bomb(Vector3.ZERO)
	check(system.particles.size() == 5 and system.particles[0].model == "bubble", "water bomb uses five decomp bubble particles")
	system.clear()
	system.emit_object_mist(Vector3.ZERO)
	system.emit_break_stars(Vector3.ZERO)
	system.emit_explosion(Vector3.ZERO)
	check(system.particles.size() == 41, "object mist, box stars and explosions create their decomp bursts")
	for i in 100: system.tick(0, Vector3.ZERO, 0)
	check(system.particles.is_empty(), "object bursts and explosion aftermath expire")
	system.clear()
	system.capacity = 32
	for i in 100: system.emit_mist(Vector3.ZERO)
	check(system.particles.size() == 32, "particle capacity bounds bursts")
	var nodes := system.get_child_count()
	system.clear()
	for i in 32: system.emit_fuse_smoke(Vector3.ZERO)
	check(system.get_child_count() == nodes, "expired visual nodes are reused")
	check(system.particles.size() == 32, "pool can refill to capacity")
	system.clear()
	system.water_provider = null
	system.tick(Particles.Flag.WATER_SPLASH | Particles.Flag.SHALLOW_WATER_WAVE, Vector3.ZERO, 0)
	check(system.particles.is_empty(), "invalid water level cannot produce water effects")
	system.queue_free()
	# Exercise real Mario wiring and pause/frame advance lifecycle.
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native runtime initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(40, 1, 40)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.camera = Node3D.new()
	mario.add_child(mario.camera)
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	check(is_instance_valid(mario.particle_system), "every Mario automatically owns a particle system")
	var before: int = mario.particle_system._tick_number
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	mario._physics_process(1.0)
	check(mario.particle_system._tick_number == before, "paused Mario does not advance particles")
	mario.advance_one_frame()
	mario._physics_process(1.0 / 30.0)
	check(mario.particle_system._tick_number == before + 1, "frame advance advances particles exactly once")
	mario.particle_system.emit_mist(Vector3.ZERO)
	mario.teleport(Vector3.ONE)
	check(mario.particle_system.particles.is_empty(), "warp clears old particles")
	mario.particle_system.emit_mist(Vector3.ZERO)
	mario.delete()
	check(mario.particle_system.particles.is_empty(), "deleting Mario clears particles")
	mario.queue_free()
	await get_tree().process_frame
	LibSM64Global.terminate()
	print("SM64 particle system: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
