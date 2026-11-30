extends Node

# bhvSpawnedStar: box stars have oBhvParams2ndByte = 1, so their home
# is the spawn position, not Mario or a separate star-location marker.
@export var interpolate := true
signal settled
const STEP := 1.0 / 30.0
var phase := 0
var timer := 0
var velocity_y := 50.0
var gravity := -4.0
var spin := 0x800
var position_sim := Vector3.ZERO
var home_y := 0.0
var _previous := Vector3.ZERO
var _rotation_previous := 0.0
var _rotation_current := 0.0
var _accumulator := 0.0
var _star: PowerStar3D
var _mario: LibSM64Mario
var _old_mode: int
var _paused := false

func start(star: PowerStar3D, at: Vector3, mario: LibSM64Mario) -> void:
	_star = star
	_mario = mario
	position_sim = at
	_previous = at
	home_y = at.y
	_rotation_current = star.mesh.rotation.y
	_rotation_previous = _rotation_current
	star.global_position = at
	star.visible = true
	star.mesh.visible = true
	star._star_spawn_active = false
	star._external_spawn_motion = true
	star._spawned = false
	star.give_radius = 80.0 / LibSM64.scale_factor
	var saves := get_node_or_null("/root/SaveManager")
	var globals := get_node_or_null("/root/CustomGlobals")
	if saves != null and globals != null and saves.is_star_collected(saves.active_slot, globals.course_number, star.star_id):
		star.mesh.mesh = preload("res://models/star.tres")
	star.area_3d.set_deferred("monitoring", false)
	star.area_3d.set_deferred("monitorable", false)
	PhysicsInterpolationSetting.apply_to(star, false)
	if is_instance_valid(mario):
		_old_mode = mario.play_mode
		mario.pause_game()
		_paused = true
	LibSM64.play_sound(LibSM64.SOUND_GENERAL2_STAR_APPEARS, at)
	star.reset_physics_interpolation()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_star) or _star._is_collected:
		_release_mario()
		set_physics_process(false)
		set_process(false)
		return
	_accumulator += delta
	while _accumulator >= STEP:
		_accumulator -= STEP
		_tick()

func _tick() -> void:
	_previous = position_sim
	_rotation_previous = _rotation_current
	match phase:
		0:
			if velocity_y < 0.0 and position_sim.y < home_y:
				phase = 1
				timer = -1
				velocity_y = 20.0
				gravity = -1.0
				LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV, LibSM64.SEQ_EVENT_CUTSCENE_STAR_SPAWN)
		1:
			velocity_y = maxf(velocity_y, -4.0)
			if velocity_y < 0.0 and position_sim.y < home_y:
				phase = 2
				timer = -1
				velocity_y = 0.0
				gravity = 0.0
		2:
			# Godot has no native object cutscene. End its adapted time stop here.
			phase = 3
			timer = -1
			_star._activate_star()
			_release_mario()
			settled.emit()
		3:
			spin = maxi(spin - 0x40, 0x400)
	if phase < 2:
		_star._spawn_sparkle(position_sim)
		if phase == 0:
			LibSM64.play_sound(LibSM64.SOUND_ENV_STAR, position_sim, 1.0, get_instance_id())
	velocity_y += gravity
	position_sim.y += velocity_y / LibSM64.scale_factor
	_rotation_current += float(spin) * TAU / 65536.0
	_star.global_position = position_sim
	_star.mesh.rotation.y = _rotation_current
	timer += 1

func _process(_delta: float) -> void:
	if not is_instance_valid(_star):
		return
	var fraction := clampf((_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / STEP, 0.0, 1.0) if interpolate else 1.0
	_star.global_position = _previous.lerp(position_sim, fraction)
	_star.mesh.rotation.y = lerpf(_rotation_previous, _rotation_current, fraction)

func _release_mario() -> void:
	if _paused and is_instance_valid(_mario):
		if _old_mode == LibSM64Mario.PlayMode.NORMAL:
			_mario.resume_game()
		else:
			_mario.play_mode = _old_mode
	_paused = false

func _exit_tree() -> void:
	_release_mario()
