class_name SM64ParticleSystem
extends Node3D
## SM64's object_list_processor.c particle table and behavior_data.c, at 30 Hz.
## Positions exposed by this API are Godot world coordinates; motion parameters,
## mesh dimensions, gravity and lifetimes below are original SM64 units/ticks.
## Driven by Mario's native tick, including pause and frame advance.

enum Flag {
	DUST = 1, VERTICAL_STAR = 2, SPARKLES = 8, HORIZONTAL_STAR = 16,
	BUBBLE = 32, WATER_SPLASH = 64, IDLE_WATER_WAVE = 128,
	SHALLOW_WATER_WAVE = 256, PLUNGE_BUBBLE = 512, WAVE_TRAIL = 1024,
	FIRE = 2048, SHALLOW_WATER_SPLASH = 4096, LEAF = 8192,
	SNOW = 16384, DIRT = 32768, MIST_CIRCLE = 65536, BREATH = 131072,
	TRIANGLE = 262144,
}
const FLAGS := [Flag.DUST, Flag.VERTICAL_STAR, Flag.HORIZONTAL_STAR, Flag.SPARKLES,
	Flag.BUBBLE, Flag.WATER_SPLASH, Flag.IDLE_WATER_WAVE, Flag.PLUNGE_BUBBLE,
	Flag.WAVE_TRAIL, Flag.FIRE, Flag.SHALLOW_WATER_WAVE, Flag.SHALLOW_WATER_SPLASH,
	Flag.LEAF, Flag.SNOW, Flag.BREATH, Flag.DIRT, Flag.MIST_CIRCLE, Flag.TRIANGLE]
const TRI_ANGLES := [-12288, 0, 12288, 0, -8601, 8601, 8601, 8601, -8601, -8601, 8601, -8601]
const STAR_ANGLES := [-8192, 0, 0, 0, 8192, 0, -5734, 5734, 5734, 5734, -5734, -5734, 5734, -5734]
const TAU_PER_UNIT := TAU / 65536.0
const NO_WATER := -1000000.0
const Fish = preload("res://assets/particles/shallow_water_fish.gd")
const History = preload("res://assets/sm64_visual_interpolator.gd")
# Width, height, bottom anchored. Unlike pixel_size these survive HD textures.
const DIMENSIONS := {
	"mist": Vector3(50, 50, 0), "walk_smoke": Vector3(64, 64, 1),
	"sand": Vector3(16, 16, 0), "white_particle": Vector3(30, 30, 0),
	"white_particle_small": Vector3(8, 8, 1), "leaves": Vector3(20, 20, 0),
	"sparkle": Vector3(64, 64, 1), "sparkle_animation": Vector3(64, 64, 1),
	"bubble": Vector3(32, 32, 1), "water_wave": Vector3(128, 128, 0),
	"stomp_smoke": Vector3(64, 64, 0), "water_splash": Vector3(128, 256, 1),
	"flame": Vector3(50, 50, 0), "burn_smoke": Vector3(100, 100, 0),
	"explosion": Vector3(256, 256, 0), "smoke": Vector3(51, 51, 0),
}
const FILES := {
	"mist": "mist.ia16", "sand": "sand_particle.rgba16", "leaves": "leaf.rgba16",
	"white_particle": "snow_particle.rgba16", "white_particle_small": "small_snow_particle.rgba16",
	"blue_fish": "blue_fish.rgba16", "bubble": "bubble.rgba16", "burn_smoke": "burn_smoke.ia16", "smoke": "smoke.ia16",
}
const COUNTS := {"walk_smoke": 7, "sparkle": 6, "sparkle_animation": 5,
	"water_wave": 4, "water_splash": 8, "flame": 8, "explosion": 7, "stomp_smoke": 6}

class Particle:
	extends RefCounted
	var visual: MeshInstance3D
	var material: StandardMaterial3D
	var model := ""
	var behavior := ""
	var at := Vector3.ZERO
	var previous := Vector3.ZERO
	var previous_size := 1.0
	var previous_alpha := 1.0
	var previous_phase := Vector2.ZERO
	var previous_rotation := Vector3.ZERO
	var has_history := false
	var velocity := Vector3.ZERO
	var gravity := 0.0
	var size := 1.0
	var initial_size := 1.0
	var alpha := 1.0
	var age := 0
	var life := 1
	var frame_ticks := 1
	var angle := 0.0
	var phase := Vector2.ZERO
	var phase_speed := Vector2.ZERO
	var rotation_speed := Vector3.ZERO
	var rotation := Vector3.ZERO
	var flat := false
	var lock_flag := 0

@export_range(32, 2048) var capacity := 512
@export var interpolate := true
## Object cutscenes and scenes without Mario can own an independent 30 Hz clock.
var autonomous := false
var register_as_world_system := true
var _accumulator := 0.0
## Optional level service implementing water_level_at(world_position).
var water_provider: Node
## CCM / SL: can also be set explicitly by a level.
var snowy_trees := false
var mario: Node3D
var particles: Array[Particle] = []
var _pool: Array[Particle] = []
var _textures: Dictionary = {}
var _meshes: Dictionary = {}
var _locks: Dictionary = {}
var _cooldowns: Dictionary = {}
var _breaths: Array[Dictionary] = []
var _sparkle_spawners: Array[Dictionary] = []
var _bubble_delay := -1
var _bubble_origin := Vector3.ZERO
var _tick_number := 0
var _origin := Vector3.ZERO
var _yaw := 0.0
var _flags := 0

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	PhysicsInterpolationSetting.apply_to(self, false)
	if register_as_world_system:
		add_to_group("sm64_particle_systems")

static func for_node(node: Node) -> SM64ParticleSystem:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return null
	return node.get_tree().get_first_node_in_group("sm64_particle_systems") as SM64ParticleSystem

static func ensure_for_node(node: Node) -> SM64ParticleSystem:
	var system := for_node(node)
	if system: return system
	system = SM64ParticleSystem.new()
	system.name = "SM64WorldParticles"
	system.autonomous = true
	var scene := node.get_tree().current_scene
	(scene if scene else node.get_tree().root).add_child(system)
	return system

func _physics_process(delta: float) -> void:
	if not autonomous: return
	_accumulator += delta
	while _accumulator + 0.0000001 >= 1.0 / 30.0:
		_accumulator -= 1.0 / 30.0
		tick(0, Vector3.ZERO, 0)

func clear() -> void:
	for p in particles:
		for child in p.visual.get_children(): child.free()
		p.visual.hide()
		_pool.append(p)
	particles.clear()
	_locks.clear()
	_cooldowns.clear()
	_breaths.clear()
	_sparkle_spawners.clear()
	_bubble_delay = -1

func _process(_delta: float) -> void:
	var fraction := History.fraction(_accumulator, interpolate) if autonomous else 1.0
	if not autonomous and is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.PAUSED:
		fraction = History.fraction(mario._physics_time_since_last_tick, interpolate)
	for p in particles:
		_render(p, fraction)

func tick(flags: int, origin: Vector3, yaw: float) -> void:
	_flags = flags
	_origin = origin
	_yaw = yaw
	_tick_number += 1
	for flag in _cooldowns.keys():
		_cooldowns[flag] -= 1
		if _cooldowns[flag] <= 0:
			_cooldowns.erase(flag)
			_locks.erase(flag)
	# Existing objects update before this tick's new emitters are installed.
	for i in range(particles.size() - 1, -1, -1):
		var p := particles[i]
		p.previous = p.at
		p.previous_size = p.size
		p.previous_alpha = p.alpha
		p.previous_phase = p.phase
		p.previous_rotation = p.rotation
		p.has_history = true
		p.age += 1
		if p.age >= p.life or not _advance(p):
			_release(i)
		else:
			_render(p, 1.0)
	if _bubble_delay >= 0:
		_bubble_delay -= 1
		if _bubble_delay < 0:
			_spawn_bubble(_bubble_origin)
			_locks.erase(Flag.BUBBLE)
	for i in range(_breaths.size() - 1, -1, -1):
		var emitter: Dictionary = _breaths[i]
		_spawn_breath(emitter.at, emitter.yaw)
		emitter.remaining -= 1
		if emitter.remaining <= 0:
			_breaths.remove_at(i)
	for i in range(_sparkle_spawners.size() - 1, -1, -1):
		var emitter: Dictionary = _sparkle_spawners[i]
		if emitter.kind == "coin":
			_spawn_coin_sparkle(emitter.at)
		else:
			_spawn_star_sparkle(emitter.at)
		emitter.remaining -= 1
		if emitter.remaining <= 0: _sparkle_spawners.remove_at(i)
	for flag in FLAGS:
		if flags & flag and not _locks.has(flag):
			emit_flags(flag, origin, yaw)

## Public entry point for objects as well as Mario. No edge-triggering: each
## invocation represents one decomp particle request on a simulation tick.
func emit_flags(flags: int, origin: Vector3, yaw := 0.0) -> void:
	for flag in FLAGS:
		if not flags & flag or _locks.has(flag):
			continue
		match flag:
			Flag.DUST:
				var p := _spawn("mist", "dust", origin + _random_xz(40) + _units(0, 30, 0), 6)
				_configure(p, 0.1, 50.0 / 255.0)
				p = _spawn("walk_smoke", "animation", origin + _random_xz(40), 7)
				_configure(p, 1, 100.0 / 255.0)
			Flag.VERTICAL_STAR, Flag.HORIZONTAL_STAR, Flag.TRIANGLE:
				_spawn_collision(flag, origin, yaw)
			Flag.SPARKLES:
				_spawn("sparkle", "sparkle", origin + _random_xyz(100) + _units(0, 25, 0), 12)
			Flag.BUBBLE:
				_locks[flag] = true
				_bubble_origin = origin
				_bubble_delay = 2 + int(_random() * 9)
			Flag.PLUNGE_BUBBLE:
				for i in 3:
					var p := _spawn("white_particle_small", "plunge", origin + _random_xyz(100), 70)
					if p:
						p.phase_speed = Vector2(2048 + _random() * 2048, 2048 + _random() * 2048) * TAU_PER_UNIT
						p.size = 2
			Flag.WATER_SPLASH:
				if _has_water(origin):
					var p := _spawn("water_splash", "splash", _at_water(origin), 16)
					_lock(p, flag)
					_spawn_droplets(origin, 3, 5, 3, 30, 20)
			Flag.IDLE_WATER_WAVE:
				if _has_water(origin):
					var p := _spawn("water_wave", "idle_wave", _at_water(origin, 5), 2147483647, true)
					_configure(p, 1, 200.0 / 255.0)
					_lock(p, flag)
			Flag.WAVE_TRAIL:
				if _tick_number % 2 == 0 and _has_water(origin):
					var p := _spawn("water_wave", "wave", _at_water(origin, 5), 16, true)
					_configure(p, 1, 200.0 / 255.0)
			Flag.FIRE:
				var p := _spawn("flame", "fire", origin + _units(-sin(yaw) * 120, 120, -cos(yaw) * 120), 2147483647)
				_configure(p, 2, 200.0 / 255.0)
				if p: p.material.albedo_color = Color(1, 50.0 / 255.0, 0)
				_lock(p, flag)
			Flag.SHALLOW_WATER_WAVE:
				_locks[flag] = true
				_cooldowns[flag] = 2
				_spawn_droplets(origin, 5, 2, 8, 10, 10, yaw)
			Flag.SHALLOW_WATER_SPLASH:
				_locks[flag] = true
				_cooldowns[flag] = 2
				_spawn_droplets(origin, 18, 2, 3, 20, 20)
				# The original 1-in-256 shallow-water fish easter egg.
				if (SM64RNG.random_u16() & 255) == 0 and _has_water(origin):
					_spawn_fish(origin)
			Flag.LEAF:
				emit_tree_leaf(origin, snowy_trees or CustomGlobals.course_number in [4, 10])
			Flag.SNOW, Flag.DIRT:
				_spawn_ground(origin, flag == Flag.SNOW)
			Flag.MIST_CIRCLE:
				emit_mist(origin)
			Flag.BREATH:
				_spawn_breath(origin, yaw)
				# A new eight-frame spawner can be requested on every tick.
				if _breaths.size() < capacity:
					_breaths.append({"at": origin, "yaw": yaw, "remaining": 7})

func _advance(p: Particle) -> bool:
	match p.behavior:
		"celebration_sparkle": p.at.y -= 15.0 / LibSM64.scale_factor
		"coin_sparkle":
			if p.age >= 8: p.size = 0.6
		"dust": p.size = float(p.age) * 0.5 + 0.1
		"star": p.size = 0.28 - float(p.age) * 0.015
		"triangle": p.size = maxf(0.001, 1.28 - float(p.age) * 0.2)
		"mist":
			p.alpha = float(254 - 13 * (p.age + 1)) / 255.0
			p.size = p.initial_size * (1.0 - p.alpha * 255.0 / 254.0)
			if p.alpha < 2.0 / 255.0: return false
			_apply_drag(p, 30)
		"ground": _apply_drag(p, 30)
		"object_mist":
			p.alpha = float(254 - 21 * (p.age + 1)) / 255.0
			p.size = p.initial_size * p.alpha * 255.0 / 254.0
			if p.alpha < 2.0 / 255.0: return false
			_apply_drag(p, 30)
		"break_star": p.rotation += p.rotation_speed
		"explosion":
			p.size = 1.0 + float(p.age) / 9.0
			p.alpha = float(255 - 14 * (p.age + 1)) / 255.0
			if p.age == 9: emit_explosion_aftermath(p.at - _units(0, 100, 0))
		"explosion_bubble":
			p.at += _random_xz(4)
			p.phase += p.phase_speed
			if not _has_water(p.at): return false
			if p.at.y > water_level_at(p.at):
				emit_small_splash(p.at)
				return false
		"breath":
			p.alpha = float(254 - 42 * (p.age + 1)) / 255.0
			p.size = float(254 - maxi(0, 254 - 42 * (p.age + 1))) / 254.0 + 0.5
			if p.alpha < 2.0 / 255.0: return false
		"idle_wave":
			if not _flags & Flag.IDLE_WATER_WAVE or not _has_water(_origin): return false
			p.at = _at_water(_origin, 5)
		"wave":
			if p.age > 7: p.size = maxf(0.001, p.size - 0.1)
		"splash":
			if p.age < 6: _spawn_droplets(p.at, 3, 5, 3, 30, 20)
		"fire":
			if not _flags & Flag.FIRE: return false
			# geo_move_mario_part_from_parent attaches to the hip, whose local
			# X points upward. The wrapper exposes world pose, so use its
			# upright hip offset here rather than treating local Y as world Y.
			p.at = _origin + _units(-sin(_yaw) * 120, 120, -cos(_yaw) * 120)
			if p.age % 2 == 1: emit_burn_smoke(_origin, _yaw)
		"burn_smoke": pass
		"bubble", "plunge":
			p.at += _units(-2 + _random() * 5, 7, -2 + _random() * 5) if p.behavior == "bubble" else _random_xz(4) + _units(0, 5, 0)
			p.phase += p.phase_speed
			if p.age > 0 and p.at.y > water_level_at(p.at):
				emit_small_splash(p.at)
				return false
		"leaf":
			p.velocity.y = maxf(-8, p.velocity.y - 3)
			p.phase.x += p.phase_speed.x
			p.at += _units(sin(p.angle) * sin(p.phase.x) * 4, 0, cos(p.angle) * sin(p.phase.x) * 4)
			p.rotation += p.rotation_speed
			if _below_floor(p.at): return false
	# Movement helpers in the decomp add gravity before translating.
	p.velocity.y += p.gravity
	p.at += p.velocity / LibSM64.scale_factor
	if p.behavior == "droplet" or p.behavior == "fish":
		var water := water_level_at(p.at)
		if water < -10000.0 / LibSM64.scale_factor: return false
		if p.velocity.y < 0 and p.at.y < water:
			emit_small_splash(Vector3(p.at.x, water, p.at.z), true)
			return false
	return true

func _spawn_collision(flag: int, origin: Vector3, yaw: float) -> void:
	var triangle := flag == Flag.TRIANGLE
	var horizontal := flag == Flag.HORIZONTAL_STAR
	var count := 6 if triangle else (8 if horizontal else 7)
	var table: Array = TRI_ANGLES if triangle else STAR_ANGLES
	for i in count:
		var a := float(i) * TAU / 8 if horizontal else yaw + float(table[i * 2]) * TAU_PER_UNIT + PI
		var pitch := 0.0 if horizontal else float(table[i * 2 + 1]) * TAU_PER_UNIT
		var at := origin + (_units(0, -20, 0) if horizontal else _units(sin(yaw) * (100 if triangle else 110), 60 if triangle else 30, cos(yaw) * (100 if triangle else 110)))
		var p := _spawn("triangle" if triangle else "star", "triangle" if triangle else "star", at, 8 if triangle else 10)
		if p:
			p.size = 1.28 if triangle else 0.28
			p.velocity = Vector3(sin(a) * cos(pitch) * 25, 14 if horizontal else sin(pitch) * 25, cos(a) * cos(pitch) * 25)

func _spawn_ground(origin: Vector3, snow: bool) -> void:
	for i in 5:
		var size := _random() * 0.2 + (0.2 if snow else 0.5)
		var a := _random() * TAU
		var speed := _random() * 20
		_random() # velYRange is zero, but still consumes a draw.
		var p := _spawn("white_particle" if snow else "sand", "ground", origin, 21)
		if p:
			p.size = size
			p.velocity = Vector3(sin(a) * speed, 20, cos(a) * speed)
			p.gravity = -4 # u8 252 assigned to the signed gravity field.

func emit_mist(origin: Vector3, count := 20) -> void:
	for i in mini(count, capacity):
		var size := _random() * 0.15 + 3.0
		var a := _random() * TAU
		var speed := _random() * 5 + 10
		_random()
		var p := _spawn("mist", "mist", origin + _units(0, 20, 0), 20)
		if p:
			p.initial_size = size
			p.size = size * 13.0 / 254.0
			p.alpha = 241.0 / 255.0
			p.velocity = Vector3(sin(a) * speed, 0, cos(a) * speed)

func _spawn_droplets(origin: Vector3, count: int, speed_base: float, speed_range: float, y_base: float, y_range: float, yaw := -100.0) -> void:
	if not _has_water(origin): return
	for i in count:
		var a := _random() * TAU
		if yaw != -100:
			a += PI + (_random() - 0.5) * 24576.0 * TAU_PER_UNIT
		var speed := speed_base + _random() * speed_range
		var vy := y_base + _random() * y_range
		var size := 0.5 + _random()
		var p := _spawn("white_particle_small", "droplet", _at_water(origin), 22)
		if p:
			p.size = size
			p.velocity = Vector3(sin(a) * speed, vy, cos(a) * speed)
			p.gravity = -4

func _spawn_breath(origin: Vector3, yaw: float) -> void:
	var p := _spawn("mist", "breath", origin + _random_xz(10) + _units(0, 62, 0), 6)
	if p:
		p.velocity = Vector3(sin(yaw) * 20, -8, cos(yaw) * 20)
		p.size = 42.0 / 254.0 + 0.5
		p.alpha = 212.0 / 255.0

func _spawn_bubble(origin: Vector3) -> void:
	var p := _spawn("bubble", "bubble", origin + _random_xz(100) + _units(0, _random() * 50, 0), 61)
	if p:
		p.phase_speed = Vector2(2048 + _random() * 2048, 2048 + _random() * 2048) * TAU_PER_UNIT

func emit_small_splash(origin: Vector3, random_size := false) -> void:
	var p := _spawn("stomp_smoke", "animation", origin + _units(0, 5, 0), 6, true)
	_configure(p, 1.5 + _random() if random_size else 1.0, 200.0 / 255.0)

func emit_tree_leaf(origin: Vector3, snow := false, force := false) -> void:
	if not force and _random() >= (0.5 if snow else 0.3): return
	var p := _spawn("white_particle" if snow else "leaves", "leaf", origin, 102)
	if p:
		p.size = _random() * (1 if snow else 3)
		p.angle = _random() * TAU
		_random() # Forward velocity is decreased but not used in tree motion.
		p.velocity.y = _random() * 15
		if not snow:
			p.rotation = Vector3(_random() * TAU, _random() * TAU, _random() * TAU)
		p.rotation_speed = Vector3((_random() - 0.5) * 4096, 0, (_random() - 0.5) * 4096) * TAU_PER_UNIT
		p.phase_speed.x = (_random() * 1024 + 1536) * TAU_PER_UNIT

func emit_fuse_smoke(origin: Vector3) -> void:
	# Caller supplies the bobomb.inc.c randomized position (preserves RNG order).
	var p := _spawn("walk_smoke", "animation", origin, 12)
	_configure(p, 1.2, 180.0 / 255.0)

func emit_burn_smoke(origin: Vector3, yaw: float) -> void:
	var a := yaw + (28672 + _random() * 8192) * TAU_PER_UNIT
	var speed := 0.5 + _random() * 2
	var p := _spawn("burn_smoke", "burn_smoke", origin - _units(sin(yaw) * 30, -50, cos(yaw) * 30), 40)
	if p:
		p.velocity = Vector3(sin(a) * speed, 8, cos(a) * speed)
		p.material.albedo_color = Color(20.0 / 255, 10.0 / 255, 10.0 / 255)

func emit_explosion(origin: Vector3) -> void:
	var p := _spawn("explosion", "explosion", origin + _units(0, 100, 0), 10)
	if p: p.frame_ticks = 1

func emit_water_bomb(origin: Vector3) -> void:
	# water_bomb_spawn_explode_particles(25, 60, 10).
	for i in 5:
		var size := 3.5 + _random()
		var a := _random() * TAU
		var speed := 20 + _random() * 60
		var vy := 10 + _random() * 10
		var p := _spawn("bubble", "debris", origin + _units(0, 25, 0), 21)
		if p:
			p.size = size
			p.velocity = Vector3(sin(a) * speed, vy, cos(a) * speed)
			p.gravity = -2

## coin.inc.c / bhvGoldenCoinSparkles: one child on each of three ticks.
func emit_coin_pickup(origin: Vector3) -> void:
	_spawn_coin_sparkle(origin)
	if _sparkle_spawners.size() < capacity:
		_sparkle_spawners.append({"kind": "coin", "at": origin, "remaining": 2})

func _spawn_coin_sparkle(origin: Vector3) -> void:
	# bhvCoinSparkles: eight animation ticks, then two ticks at scale 0.6.
	_spawn("sparkle", "coin_sparkle", origin + _random_xz(30) + _units(0,25,0), 10)

## bhvSparkleSpawn lasts timer 0..2 and spawns a bhvSparkle each tick.
func emit_sparkle_spawn(origin: Vector3) -> void:
	_spawn_star_sparkle(origin)
	if _sparkle_spawners.size() < capacity:
		_sparkle_spawners.append({"kind": "star", "at": origin, "remaining": 2})

func _spawn_star_sparkle(origin: Vector3) -> void:
	var at := origin + _random_xyz(90)
	var size := _random()
	var p := _spawn("sparkle_animation", "star_sparkle", at, 9)
	if p:
		p.size = size
		p.material.albedo_color = Color(1,1,100.0 / 255.0)

func emit_celebration_sparkle(origin: Vector3) -> void:
	# celebration_star.inc.c: graphYOffset=25, subtract 15 on the first
	# update and every subsequent native tick; timer 12 deactivates it.
	_spawn("sparkle", "celebration_sparkle", origin + _units(0,10,0), 13)

func emit_object_mist(origin: Vector3, size := 46.0, count := 20) -> void:
	# behavior_actions.c sMistParticles (bhvParam 2), distinct from pound mist.
	for i in mini(count, capacity):
		var particle_size := (size + _random() * size / 20.0) * 0.1
		var a := _random() * TAU
		var speed := 40 + _random() * 5
		var vy := 30 + _random() * 20
		var p := _spawn("mist", "object_mist", origin, 13)
		if p:
			p.initial_size = particle_size
			p.alpha = 233.0 / 255.0
			p.size = particle_size * 233.0 / 254.0
			p.velocity = Vector3(sin(a) * speed, vy, cos(a) * speed)
			p.gravity = -4

func emit_break_stars(origin: Vector3, color_index := 3, count := 20) -> void:
	# spawn_triangle_break_particles: box debris is a rotating cartoon star.
	var colors := [Color(1,0.392,0.392), Color(0.392,1,0.392), Color(0.392,0.392,1), Color(1,1,0.392), Color.YELLOW]
	for i in mini(count, capacity):
		var yaw := _random() * TAU
		var pitch := _random() * TAU
		var vy := (_random() - 0.5) * 50
		var angular_speed := 128.0 * int(_random() + 50.0)
		var p := _spawn("star", "break_star", origin + _units(0,100,0), 18)
		if p:
			p.size = 0.3
			p.rotation = Vector3(pitch, yaw, 0)
			p.rotation_speed.x = angular_speed * TAU_PER_UNIT
			p.material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
			p.material.albedo_color = colors[clampi(color_index,0,4)]
			p.velocity = Vector3(sin(yaw) * 30, vy, cos(yaw) * 30)

func emit_explosion_aftermath(origin: Vector3) -> void:
	if _has_water(origin) and water_level_at(origin) > origin.y:
		for i in 40:
			var sx := 2048 + int(_random() * 2048)
			var sy := 2048 + int(_random() * 2048)
			var age := int(_random() * 10)
			var vy := 4 + int(_random() * 4)
			var p := _spawn("white_particle_small", "explosion_bubble", origin + _random_xyz(100), 61 - age)
			if p:
				p.phase_speed = Vector2(sx,sy) * TAU_PER_UNIT
				p.size = 2
				p.velocity.y = vy
	else:
		var p := _spawn("walk_smoke", "animation", origin - _units(0,300,0), 12)
		_configure(p, 10, 100.0 / 255.0)

func water_level_at(at: Vector3) -> float:
	if is_instance_valid(water_provider) and water_provider.has_method("water_level_at"):
		return water_provider.water_level_at(at)
	if is_instance_valid(mario): return mario.water_level
	return NO_WATER

func _has_water(at: Vector3) -> bool:
	return water_level_at(at) > -10000.0 / LibSM64.scale_factor

func _at_water(at: Vector3, offset := 0.0) -> Vector3:
	return Vector3(at.x, water_level_at(at) + offset / LibSM64.scale_factor, at.z)

func _below_floor(at: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(at + _units(0, 10, 0), at - _units(0, 10, 0), 1)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	return not hit.is_empty() and at.y < hit.position.y

func _spawn_fish(origin: Vector3) -> void:
	var a := _random() * TAU
	var speed := 2 + _random() * 3
	var vy := 20 + _random() * 20
	_random() # randSizeScale is zero.
	var p := _spawn("blue_fish", "fish", _at_water(origin), 22)
	if p:
		p.angle = a
		p.velocity = Vector3(sin(a) * speed, vy, cos(a) * speed)
		p.gravity = -4
		var tail := MeshInstance3D.new()
		tail.mesh = Fish.mesh(true)
		tail.material_override = p.material
		tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visual.add_child(tail)
		Fish.pose(p.visual, 0, p.at, p.angle)

func _apply_drag(p: Particle, drag: float) -> void:
	# cur_obj_apply_drag_xz: quadratic drag, per axis, with a 0.001 cutoff.
	for axis in [0, 2]:
		var v := p.velocity[axis]
		var deceleration := v * v * drag * 0.0001
		p.velocity[axis] = move_toward(v, 0, deceleration)
		if absf(p.velocity[axis]) < 0.001: p.velocity[axis] = 0

func _lock(p: Particle, flag: int) -> void:
	if p:
		p.lock_flag = flag
		_locks[flag] = true

func _configure(p: Particle, size: float, alpha: float) -> void:
	if p:
		p.size = size
		p.alpha = alpha

func _spawn(model: String, behavior: String, at: Vector3, life: int, flat := false) -> Particle:
	if particles.size() >= capacity: return null
	var p := Particle.new()
	if not _pool.is_empty():
		var recycled := _pool.pop_back() as Particle
		p.visual = recycled.visual
		p.material = recycled.material
	else:
		p.visual = MeshInstance3D.new()
		p.material = StandardMaterial3D.new()
		p.material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		p.material.vertex_color_use_as_albedo = true
		p.material.billboard_keep_scale = true
		p.material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		p.material.cull_mode = BaseMaterial3D.CULL_DISABLED
		p.material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		p.visual.material_override = p.material
		p.visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p.visual)
		PhysicsInterpolationSetting.apply_to(p.visual, false)
	p.model = model
	p.behavior = behavior
	p.at = at
	p.previous = at
	p.life = life
	p.flat = flat
	p.material.albedo_color = Color.YELLOW if model in ["star", "triangle"] else Color.WHITE
	p.material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if flat or model in ["leaves", "blue_fish"] else BaseMaterial3D.BILLBOARD_ENABLED
	p.visual.mesh = _mesh(model)
	p.visual.show()
	particles.append(p)
	_render(p, 1.0)
	return p

func _release(index: int) -> void:
	var p := particles[index]
	if p.lock_flag: _locks.erase(p.lock_flag)
	for child in p.visual.get_children(): child.free()
	p.visual.hide()
	_pool.append(p)
	particles.remove_at(index)

func _render(p: Particle, fraction: float) -> void:
	# New and pooled particles start at their configured pose, with no
	# interpolation from default scale/rotation or a previous occupant.
	if not p.has_history: fraction = 1.0
	p.visual.position = p.previous.lerp(p.at, fraction)
	if p.flat:
		p.visual.rotation = Vector3(-PI / 2, 0, 0)
	else:
		var first := p.previous_rotation if p.has_history else p.rotation
		var history = preload("res://assets/sm64_visual_interpolator.gd")
		p.visual.rotation = Vector3(history.interpolate_angle(first.x, p.rotation.x, fraction), history.interpolate_angle(first.y, p.rotation.y, fraction), history.interpolate_angle(first.z, p.rotation.z, fraction))
	var size := Vector3.ONE * maxf(0.001, lerpf(p.previous_size, p.size, fraction))
	var phase := p.previous_phase.lerp(p.phase, fraction)
	if p.behavior == "bubble" or p.behavior in ["plunge", "explosion_bubble"]:
		size.x += sin(phase.x) * (0.2 if p.behavior == "bubble" else 0.5)
		size.y += sin(phase.y) * (0.2 if p.behavior == "bubble" else 0.5)
	if p.behavior == "fish":
		Fish.pose(p.visual, float(p.age) - (1.0 - fraction) if p.has_history else float(p.age), p.visual.position, p.angle)
	p.visual.scale = size
	var tint := p.material.albedo_color
	tint.a = clampf(lerpf(p.previous_alpha, p.alpha, fraction), 0, 1)
	p.material.albedo_color = tint
	var frame := p.age / p.frame_ticks
	match p.behavior:
		"sparkle": frame = 5 - mini(p.age / 2, 5)
		"coin_sparkle": frame = 5 - mini(p.age, 7) / 2
		"celebration_sparkle": frame = 5 - (p.age % 12) / 2
		"star_sparkle": frame = [0,1,2,3,4,3,2,1,0][p.age]
		"idle_wave": frame = [0, 1, 2, 3, 2, 1][(p.age / 8) % 6]
		"wave": frame = mini(p.age / 2, 3)
		"splash": frame = p.age / 2 if p.age < 6 else 3 + (p.age - 6) / 2
		"fire": frame = p.age % 8
		"explosion": frame = [0, 0, 1, 1, 2, 3, 4, 5, 6][mini(p.age, 8)]
		"animation":
			if p.model == "explosion": frame = [0, 0, 1, 1, 2, 3, 4, 5, 6][mini(p.age, 8)]
	p.material.albedo_texture = _texture(p.model, frame)

func _texture(model: String, frame: int) -> Texture2D:
	if model == "star" or model == "triangle": return null
	var count := int(COUNTS.get(model, 1))
	frame = clampi(frame, 0, count - 1)
	var key := model + str(frame)
	if not _textures.has(key):
		var file: String = FILES.get(model, "%s_%d.%s" % [model, frame, "rgba16" if model in ["sparkle", "water_splash", "explosion"] else "ia16"])
		_textures[key] = load("res://assets/textures/%s/%s.png" % [model, file])
	return _textures[key]

func _mesh(model: String) -> Mesh:
	if _meshes.has(model): return _meshes[model]
	var mesh: Mesh
	if model == "blue_fish":
		mesh = Fish.mesh(false)
		_meshes[model] = mesh
		return mesh
	if model == "star" or model == "triangle":
		# Exact dirt/model.inc.c cartoon-star and punch-triangle display lists.
		var vertices := PackedVector3Array([Vector3(-10, 10, 0), Vector3(10, 10, 0), Vector3(0, -10, 0)])
		var indices := PackedInt32Array([0, 1, 2])
		if model == "star":
			vertices = PackedVector3Array([Vector3(0,-8,0), Vector3(-32,80,0), Vector3(32,80,0), Vector3(-52,28,0), Vector3(-116,80,0), Vector3(-84,-52,0), Vector3(52,28,0), Vector3(84,-52,0), Vector3(116,80,0), Vector3(0,160,0)])
			indices = PackedInt32Array([0,1,2, 3,4,1, 0,5,3, 6,7,0, 2,8,6, 1,9,2, 0,3,1, 2,6,0])
		for i in vertices.size(): vertices[i] /= LibSM64.scale_factor
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		var colors := PackedColorArray()
		colors.resize(vertices.size())
		colors.fill(Color.WHITE)
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	else:
		var dim: Vector3 = DIMENSIONS.get(model, Vector3(64,64,0))
		var quad := QuadMesh.new()
		quad.size = Vector2(dim.x, dim.y) / LibSM64.scale_factor
		quad.center_offset.y = dim.y * 0.5 / LibSM64.scale_factor if dim.z > 0 else 0
		mesh = quad
	_meshes[model] = mesh
	return mesh

func _units(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z) / LibSM64.scale_factor

func _random() -> float:
	return SM64RNG.random_float()

func _random_xz(diameter: float) -> Vector3:
	return _units((_random() - 0.5) * diameter, 0, (_random() - 0.5) * diameter)

func _random_xyz(diameter: float) -> Vector3:
	return _units((_random() - 0.5) * diameter, (_random() - 0.5) * diameter, (_random() - 0.5) * diameter)
