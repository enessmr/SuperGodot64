@icon("res://models/WCBox_ICON.svg")
class_name EBox3D
extends MeshInstance3D
const History = preload("res://assets/sm64_visual_interpolator.gd")

signal broken
signal contents_spawned(contents: Node3D)
const STEP := 1.0 / 30.0
const STAR_MOTION = preload("res://assets/box_star_motion.gd")
@export var interpolate := true
@export_enum("None:-1", "Wing:0", "Metal:1", "Vanish:2") var cap_kind := -1
## Decomp's first behavior byte bypasses the cap-switch save flag.
@export var force_cap_enabled := false
var _solid_mesh: Mesh
var _empty_visual: Node3D
@export var give_radius := 2.0 # Retained for scene compatibility; attacks use box bounds.
@export var respawnable := false
@export var respawn_time := 10.0
@export var object_spawnable: ExclamationBoxSpawnableObjects
@export var YellowBoxStar: Node3D
@export_range(1, 6) var star_id := 1

var _used := false
var _mario: LibSM64Mario
var _state := 2
var _timer := 0
var _accumulator := 0.0
var _home := Transform3D.IDENTITY
var _position_sim := Vector3.ZERO
var _velocity_y := 0.0
var _gravity := 0.0
var _angle := 0x4000
var _previous := Transform3D.IDENTITY
var _current := Transform3D.IDENTITY
var _handler: LibSM64SurfaceObjectsHandler

func _ready() -> void:
	_home = transform
	_position_sim = position
	_previous = transform
	_current = transform
	PhysicsInterpolationSetting.apply_to(self, false)
	add_to_group("libsm64_surface_objects")
	_find_mario()
	_solid_mesh = mesh
	# Older scenes have a detached Empty display. The behavior owns all
	# visibility, movement and lifetime; never leave that sibling behind.
	if cap_kind >= 0:
		var old_visual: Variant = get("cap_block_visual")
		if is_instance_valid(old_visual):
			old_visual.hide()
		visible = true
	if cap_kind >= 0:
		SaveManager.cap_switch_changed.connect(_cap_switch_changed)
		if not force_cap_enabled and not SaveManager.cap_enabled(cap_kind):
			_lock_cap_box()
	if is_instance_valid(YellowBoxStar):
		YellowBoxStar.visible = false
		YellowBoxStar.set_physics_process(false)

func _find_mario() -> void:
	var scene := get_tree().current_scene
	if scene != null:
		_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
		for node in scene.find_children("*", "Node", true, false):
			if node is LibSM64SurfaceObjectsHandler:
				_handler = node
				break

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_mario) or not is_instance_valid(_handler):
		_find_mario()
	if _state == 2 and is_instance_valid(_handler) and LibSM64Global.mario_texture != null and _handler.get_surface_object_id(self) < 0:
		if _timer == 0:
			transform = _home
			_current = _home
		_handler.load_surface_object(self)
	_accumulator += delta
	while _accumulator >= STEP:
		_accumulator -= STEP
		_tick()

func _tick() -> void:
	transform = _current
	_previous = _current
	match _state:
		1:
			if force_cap_enabled or SaveManager.cap_enabled(cap_kind):
				_unlock_cap_box()
			elif is_instance_valid(_empty_visual):
				_empty_visual.tick()
		2:
			if _timer == 0:
				_used = false
				visible = true
				transform = _home
				_position_sim = _home.origin
				if is_instance_valid(_handler) and LibSM64Global.mario_texture != null:
					_handler.load_surface_object(self)
			if is_instance_valid(_mario) and _is_attacking_box():
				_spawn_obj()
		3:
			_velocity_y += _gravity
			_position_sim.y += _velocity_y / LibSM64.scale_factor
			if _velocity_y < 0.0:
				_velocity_y = 0.0
				_gravity = 0.0
			var wave := sin(float(_angle) * TAU / 65536.0)
			var squash := Vector3((-wave + 1.0) * 0.5 + 1.0, (wave + 1.0) * 0.3, (-wave + 1.0) * 0.5 + 1.0)
			transform = Transform3D(_home.basis.scaled_local(squash), _position_sim + Vector3.UP * ((-wave + 1.0) * 26.0 / LibSM64.scale_factor))
			_angle += 0x1000
			if _timer == 7:
				_state = 4
				_timer = -1
		4:
			var particles := SM64ParticleSystem.for_node(self)
			if particles:
				particles.emit_object_mist(_contents_position())
				particles.emit_break_stars(_contents_position(), cap_kind if cap_kind >= 0 else 3)
			_spawn_contents()
			LibSM64.play_sound(LibSM64.SOUND_GENERAL_BREAK_BOX, global_position)
			visible = false
			_state = 5 if respawnable else 6
			_timer = -1
		5:
			# Original cap-box wait: timer 0..301, then restore on next tick.
			if _timer > maxi(300, int(round(respawn_time * 30.0))):
				_state = 2
				_timer = -1
	_current = transform
	_timer += 1

func _is_attacking_box() -> bool:
	if _mario.id < 0 or mesh == null:
		return false
	var state: LibSM64MarioState = _mario._mario_interpolator.mario_state_current
	var bounds := global_transform * mesh.get_aabb()
	var point := state.position
	var center := bounds.get_center()
	var reach := 1.2 if _mario.is_spin_punch_active() else 0.35
	var near_xz := absf(point.x - center.x) <= bounds.size.x * 0.5 + reach and absf(point.z - center.z) <= bounds.size.z * 0.5 + reach
	if not near_xz:
		return false
	var action := int(_mario.action)
	var previous: LibSM64MarioState = _mario._mario_interpolator.mario_state_previous
	var rising := state.velocity.y > 0.0 or (previous != null and previous.velocity.y > 0.0)
	# Mario's head, rather than his feet, strikes the underside. Check both
	# native poses so a 30 Hz jump cannot pass through the contact window.
	var previous_head := previous.position.y + 1.6 if previous != null else point.y + 1.6
	var current_head := point.y + 1.6
	var underside := bounds.position.y
	var airborne := (action & LibSM64.ACT_FLAG_AIR) != 0
	var hit_from_below := (rising or airborne) and point.y < underside and current_head >= underside - 0.2 and previous_head <= underside + 0.35
	var pound := action in [LibSM64.ACT_GROUND_POUND, LibSM64.ACT_GROUND_POUND_LAND] and point.y >= center.y and point.y <= bounds.end.y + 0.3
	var attack := false
	var to_box := Vector3(center.x - point.x, 0.0, center.z - point.z).normalized()
	var forward := Vector3(-cos(state.face_angle), 0.0, sin(state.face_angle))
	if action in [LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, LibSM64.ACT_JUMP_KICK]:
		var attacking_flags := int(state.flags) & (LibSM64.MARIO_PUNCHING | LibSM64.MARIO_KICKING)
		attack = attacking_flags != 0 and forward.dot(to_box) >= 0.5
		if (int(state.flags) & LibSM64.MARIO_TRIPPING) != 0:
			attack = forward.dot(to_box) >= 0.0
	elif action in [LibSM64.ACT_SLIDE_KICK, LibSM64.ACT_SLIDE_KICK_SLIDE] or (action & LibSM64.ACT_FLAG_RIDING_SHELL) != 0:
		attack = true
	elif (action & LibSM64.ACT_FLAG_ATTACKING) != 0:
		attack = absf(state.forward_velocity) >= 26.0 / (LibSM64.scale_factor * STEP)
	attack = attack and point.y + 1.6 >= bounds.position.y and point.y <= bounds.end.y
	if _mario.is_spin_punch_active():
		attack = point.y + 1.6 >= bounds.position.y and point.y <= bounds.end.y
	if hit_from_below:
		var velocity := _mario.velocity
		velocity.y = 0.0
		_mario.velocity = velocity
	return hit_from_below or pound or attack

func _spawn_obj() -> void:
	if _used or _state == 1:
		return
	_used = true
	_state = 3
	_timer = -1
	_angle = 0x4000
	_velocity_y = 30.0
	_gravity = -8.0
	if is_instance_valid(_handler):
		_handler.delete_surface_object(self)
	broken.emit()

func _spawn_contents() -> void:
	if object_spawnable != null:
		obj_matching_spawning(object_spawnable)
	elif cap_kind >= 0:
		_spawn_cap(_contents_position(), cap_kind)

func _spawn_cap(at: Vector3, kind: int) -> void:
	match kind:
		0: _spawn_pickup(at, LibSM64.MARIO_WING_CAP, 60.0)
		1: _spawn_pickup(at, LibSM64.MARIO_METAL_CAP, 20.0)
		2: _spawn_pickup(at, LibSM64.MARIO_VANISH_CAP, 20.0)

func _contents_position() -> Vector3:
	return get_parent().to_global(_position_sim) if get_parent() is Node3D else _position_sim

func obj_matching_spawning(contents: ExclamationBoxSpawnableObjects) -> void:
	var at := _contents_position()
	var parent := get_tree().current_scene
	match contents.object_type:
		"Wing Cap", "Metal Cap", "Vanish Cap":
			_spawn_cap(at, {"Wing Cap": 0, "Metal Cap": 1, "Vanish Cap": 2}[contents.object_type])
		"Star":
			var star := YellowBoxStar as PowerStar3D
			if star == null:
				star = load("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
				star.star_id = star_id
				parent.add_child(star)
			star.set_physics_process(true)
			var motion := STAR_MOTION.new()
			motion.interpolate = interpolate
			star.add_child(motion)
			motion.start(star, at, _mario)
			contents_spawned.emit(star)
		"Coin", "Triple Coins", "Ten Coins":
			var count := 1 if contents.object_type == "Coin" else (3 if contents.object_type == "Triple Coins" else 10)
			for i in count:
				var coin := load("res://assets/coin.tscn").instantiate() as Coin3D
				coin.interpolate = interpolate
				coin.moving_coin = true
				coin.spawn_base_velocity = 20.0
				parent.add_child(coin)
				coin.global_position = at
				coin.reset_physics_interpolation()
				contents_spawned.emit(coin)
		"Bob-omb":
			var bomb := load("res://assets/bob_omb_3d.tscn").instantiate() as Node3D
			bomb.set("interpolate", interpolate)
			parent.add_child(bomb)
			bomb.global_position = at
			contents_spawned.emit(bomb)
		"Koopa Shell":
			var shell := load("res://assets/koopa_shell_popped.tscn").instantiate() as KoopaShell3D
			shell.interpolate = interpolate
			parent.add_child(shell)
			shell.global_position = at
			shell.state = KoopaShell3D.State.THROWN
			shell.velocity = ((-_mario.global_basis.x * 3.0 if is_instance_valid(_mario) else Vector3.ZERO) + Vector3.UP * 20.0) / (LibSM64.scale_factor * STEP)
			shell.reset_physics_interpolation()
			contents_spawned.emit(shell)
		"1-Up":
			_spawn_pickup(at, 0, 0.0)

func _spawn_pickup(at: Vector3, cap: int, duration: float) -> void:
	var pickup := preload("res://assets/box_pickup.gd").new()
	pickup.interpolate = interpolate
	pickup.cap = cap
	pickup.duration = duration
	pickup.mario = _mario
	get_tree().current_scene.add_child(pickup)
	pickup.global_position = at
	pickup.launch(-_mario.global_basis.x if is_instance_valid(_mario) else Vector3.FORWARD)
	contents_spawned.emit(pickup)

func _process(_delta: float) -> void:
	if interpolate:
		var fraction := clampf((_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / STEP, 0.0, 1.0)
		transform = History.interpolate_pose(_previous, _current, fraction)
	else:
		transform = _current

func _exit_tree() -> void:
	if is_instance_valid(_handler) and LibSM64Global.mario_texture != null:
		_handler.delete_surface_object(self)

func _cap_switch_changed(kind: int) -> void:
	if kind == cap_kind and _state == 1:
		_unlock_cap_box()

func _lock_cap_box() -> void:
	_state = 1
	remove_from_group("libsm64_surface_objects")
	if is_instance_valid(_handler):
		_handler.delete_surface_object(self)
	LibSM64SurfaceHandlerBase.disable_object_collision(self)
	_empty_visual = preload("res://models/cap_empty.tscn").instantiate()
	add_child(_empty_visual)
	_empty_visual.set_cap_kind(cap_kind)
	# Fit the exported outline to the solid box in local space.
	var bounds := _solid_mesh.get_aabb()
	var source := AABB(Vector3(-0.25, 0.01, -0.25), Vector3(0.51, 0.51, 0.51))
	_empty_visual.scale = bounds.size / source.size
	_empty_visual.position = bounds.position - source.position * _empty_visual.scale
	mesh = null

func _unlock_cap_box() -> void:
	_state = 2
	_timer = -1
	mesh = _solid_mesh
	if is_instance_valid(_empty_visual):
		_empty_visual.hide()
		_empty_visual.queue_free()
		_empty_visual = null
	add_to_group("libsm64_surface_objects")
	if is_instance_valid(_handler) and LibSM64Global.mario_texture != null:
		_handler.load_surface_object(self)
