extends Node3D
## A loose school of individual SM64 fish. They steer toward changing
## waypoints, keep a little space from one another, and flee Mario up close.

const ACTOR := preload("res://assets/jrb_actor.gd")
const INTERPOLATOR := preload("res://assets/sm64_visual_interpolator.gd")
const SIMULATION_STEP := 1.0 / 30.0
const FISH_COUNT := 5
const SCHOOL_RADIUS := 3.4
const SEPARATION_RADIUS := 1.0
const FLEE_RADIUS := 4.0

@export var actor_asset := "blue_fish"

var _fish: Array[Node3D] = []
var _headings: Array[Vector3] = []
var _targets: Array[Vector3] = []
var _target_times: Array[float] = []
var _speeds: Array[float] = []
var _animation_phases: Array[float] = []
var _time := 0.0
var _accumulator := 0.0
var _history := INTERPOLATOR.new()
var _rng := RandomNumberGenerator.new()
var _visible_to_camera := false

func _ready() -> void:
	_rng.randomize()
	var visibility_notifier := VisibleOnScreenNotifier3D.new()
	visibility_notifier.aabb = AABB(Vector3(-5.0, -4.0, -5.0), Vector3(10.0, 8.0, 10.0))
	visibility_notifier.screen_entered.connect(_on_screen_entered)
	visibility_notifier.screen_exited.connect(_on_screen_exited)
	add_child(visibility_notifier)
	for index in FISH_COUNT:
		var fish := ACTOR.new()
		fish.name = "Fish%02d" % index
		add_child(fish)
		fish.load_jrb_actor(actor_asset)
		fish.position = Vector3(
			_rng.randf_range(-1.7, 1.7),
			_rng.randf_range(-0.8, 0.8),
			_rng.randf_range(-1.7, 1.7)
		)
		_fish.append(fish)
		_history.add_visual(fish)
		var initial_heading := _rng.randf_range(-PI, PI)
		_headings.append(Vector3(sin(initial_heading), 0.0, cos(initial_heading)))
		_targets.append(_random_waypoint())
		_target_times.append(_rng.randf_range(0.3, 2.0))
		_speeds.append(_rng.randf_range(0.7, 1.15))
		_animation_phases.append(_rng.randf_range(0.0, 30.0))

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator + 0.0000001 >= SIMULATION_STEP:
		_accumulator -= SIMULATION_STEP
		_history.begin_tick()
		_simulate_school_tick()
		_history.end_tick()

func _process(_delta: float) -> void:
	var alpha := INTERPOLATOR.fraction(_accumulator, true)
	_history.render(alpha)
	if not _visible_to_camera and get_viewport().get_camera_3d() != null:
		return
	for index in _fish.size():
		_fish[index].pose(_time * 30.0 - 1.0 + alpha + _animation_phases[index])

func _on_screen_entered() -> void:
	_visible_to_camera = true

func _on_screen_exited() -> void:
	_visible_to_camera = false

func _simulate_school_tick() -> void:
	var delta := SIMULATION_STEP
	_time += delta
	var mario_position := Vector3.ZERO
	var has_mario := false
	var parent_node := get_parent()
	if parent_node != null:
		var player: Variant = parent_node.get("mario")
		if player is LibSM64Mario and is_instance_valid(player):
			mario_position = to_local(player.global_position)
			has_mario = true

	for index in _fish.size():
		var fish := _fish[index]
		var position := fish.position
		_target_times[index] -= delta
		if _target_times[index] <= 0.0:
			_targets[index] = _random_waypoint()
			_target_times[index] = _rng.randf_range(1.1, 3.8)

		var steering := (_targets[index] - position).normalized()
		var neighbors := 0
		var flock_center := Vector3.ZERO
		var flock_heading := Vector3.ZERO
		var separation := Vector3.ZERO
		for other_index in _fish.size():
			if other_index == index:
				continue
			var offset: Vector3 = position - _fish[other_index].position
			var distance := offset.length()
			if distance < 2.6:
				neighbors += 1
				flock_center += _fish[other_index].position
				flock_heading += _headings[other_index]
			if distance > 0.001 and distance < SEPARATION_RADIUS:
				separation += offset / distance
		if neighbors > 0:
			flock_center /= float(neighbors)
			flock_heading = (flock_heading / float(neighbors)).normalized()
			steering += (flock_center - position).normalized() * 0.24
			steering += flock_heading * 0.18
		steering += separation * 0.5

		if position.length() > SCHOOL_RADIUS:
			steering += (-position).normalized() * 0.9
		if has_mario:
			var away := position - mario_position
			if away.length() < FLEE_RADIUS and away.length() > 0.001:
				steering = steering.lerp(away.normalized(), 1.0 - away.length() / FLEE_RADIUS)

		if steering.length_squared() > 0.001:
			var desired := steering.normalized()
			_headings[index] = _headings[index].slerp(desired, clampf(delta * 1.7, 0.0, 1.0)).normalized()
		fish.position += _headings[index] * _speeds[index] * delta
		fish.rotation.y = atan2(_headings[index].x, _headings[index].z)

func _random_waypoint() -> Vector3:
	return Vector3(
		_rng.randf_range(-2.6, 2.6),
		_rng.randf_range(-1.1, 1.1),
		_rng.randf_range(-2.6, 2.6)
	)
