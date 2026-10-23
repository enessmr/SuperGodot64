extends Node3D
## spawn_star.inc.c bhv_star_spawn_{init,loop}; original units and 30 Hz ticks.
const STEP := 1.0 / 30.0
const History = preload("res://assets/sm64_visual_interpolator.gd")
var star: PowerStar3D
var phase := 0
var timer := 0
var _accumulator := 0.0
var interpolate := true
var position_sim := Vector3.ZERO
var previous_position := Vector3.ZERO
var home := Vector3.ZERO
var travel := Vector3.ZERO
var baseline_y := 0.0
var yaw := 0.0
var previous_yaw := 0.0
var shot: Node
var _started := false
var _returning := false

func start(target: PowerStar3D, origin: Variant = null) -> void:
	star = target
	interpolate = star.interpolate
	home = star.global_position
	position_sim = origin if origin is Vector3 else home
	previous_position = position_sim
	travel = (home - position_sim) / 30.0
	baseline_y = position_sim.y
	yaw = star.mesh.rotation.y
	previous_yaw = yaw
	star._star_spawn_active = true
	star._external_spawn_motion = true
	star._spawned = false
	star.mesh.show()
	star.global_position = position_sim
	star.area_3d.set_deferred("monitoring",false)
	star.area_3d.set_deferred("monitorable",false)
	shot = preload("res://assets/chain_chomp_cutscene.gd").new()
	add_child(shot)

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and not is_queued_for_deletion():
		_accumulator -= STEP
		_tick()

func _tick() -> void:
	if not is_instance_valid(star):
		queue_free()
		return
	star.global_position = position_sim
	if not _started:
		if is_instance_valid(star._mario) and star._mario.id >= 0:
			if not shot.begin(self,star._mario,false,0.5): return
		_started = true
	previous_position = position_sim
	previous_yaw = yaw
	if not _returning:
		match phase:
			0:
				yaw += TAU * 0x1000 / 65536.0
				if timer > 20: _enter(1)
			1:
				position_sim += Vector3(travel.x,0,travel.z)
				baseline_y += travel.y
				position_sim.y = baseline_y + sin(float(timer) * PI / 30.0) * 400.0 / LibSM64.scale_factor
				yaw += TAU * 0x1000 / 65536.0
				star._spawn_sparkle(position_sim)
				_play(LibSM64.SOUND_ENV_STAR)
				if timer == 30:
					_enter(2)
					_play(LibSM64.SOUND_GENERAL2_STAR_APPEARS)
			2:
				position_sim.y += (20.0 - timer if timer < 20 else -10.0) / LibSM64.scale_factor
				star._spawn_sparkle(position_sim)
				yaw += TAU * (0x1000 - timer * 0x10) / 65536.0
				_play(LibSM64.SOUND_ENV_STAR)
				if position_sim.y < home.y:
					position_sim.y = home.y
					_enter(3)
					star._activate_star()
					_play(LibSM64.SOUND_GENERAL2_STAR_APPEARS)
			3:
				yaw += TAU * 0x800 / 65536.0
				if timer == 20:
					_returning = true
					shot.finish_tracking()
		timer += 1
	star.global_position = position_sim
	shot.advance_tick()
	if _returning and not shot.active:
		star._star_spawn_active = false
		star._external_spawn_motion = false
		star._spin_previous = yaw
		star._spin_current = yaw
		star.mesh.rotation.y = yaw
		queue_free()

func _enter(next: int) -> void:
	phase = next
	timer = -1

func _play(sound: int) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(sound,position_sim)

func _process(_delta: float) -> void:
	if not is_instance_valid(star): return
	var alpha := History.fraction(_accumulator,interpolate)
	star.global_position = previous_position.lerp(position_sim,alpha)
	star.mesh.rotation.y = lerpf(previous_yaw,yaw,alpha)
