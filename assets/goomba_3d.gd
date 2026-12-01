class_name Goomba3D
extends CharacterBody3D
const History = preload("res://assets/sm64_visual_interpolator.gd")
## goomba.inc.c; speeds and gravity are N64 units per 30 Hz frame.

signal defeated
signal blink_changed(closed: bool)
enum Size { REGULAR, HUGE, TINY }
enum State { WALK = 0, ATTACKED_MARIO = 1, JUMP = 2, STUNNED = 3, KNOCKBACK = 100, SQUISHED = 102 }
enum Attack { PUNCH, KICK, STOMP, GROUND_POUND, FAST, FROM_BELOW }
const STEP := 1.0 / 30.0
const ANGLE_UNIT := TAU / 65536.0
const WALK_ANIMATION := &"0 - Walking"
const CLOSED_FACE: Texture2D = preload("res://models/goomba_face_blink.rgba16.png")
const WORLD_MASK: int = 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
const SCALES := [1.5, 3.5, 0.5]
const DRAW_DISTANCES := [4000.0, 4000.0, 1500.0]
const DAMAGES := [1, 2, 0]
const HUGE_SPIN_STUN_TICKS := 90
const STUN_FINISH_SPEED := 2.0
@export var goomba_size: Size = Size.REGULAR
@export var interpolate := true
@export var coin_scene: PackedScene = preload("res://assets/coin.tscn")
@export_flags_3d_physics var world_mask := WORLD_MASK
@export var death_plane_y := -100.0

var state: State = State.WALK
var mario: LibSM64Mario
var spawner: Node3D
var spawn_slot := -1
var home_position: Vector3
var move_yaw := 0.0
var target_yaw := 0.0
var forward_speed := 0.0
var vertical_speed := 0.0
var relative_speed := 0.0
var size_scale := 1.5
var grounded := false
var _turning := false
var _wall_normal := Vector3.ZERO
var _hit_edge := false
var _walk_timer := 0
var _state_timer := 0
var _blink_timer := 0
var _contact_cooldown := 0
var _marked_dead := false
var _finished := false
var _blue_reward := false
var _knockback_vertical := false
var _normal_model_scale := Vector3.ONE
var _accumulator := 0.0
var _floor_initialized: bool = false
var _previous_pose := Transform3D.IDENTITY
var _current_pose := Transform3D.IDENTITY
var _model_pose := Transform3D.IDENTITY
var _previous_model_pose := Transform3D.IDENTITY
var _previous_animation_time := 0.0
var _animation_time := 0.0
var _face_materials: Array[StandardMaterial3D] = []
var _open_faces: Array[Texture2D] = []
var _mario_bodies: Array[CollisionObject3D] = []
var _collision_mario: LibSM64Mario
var _visible_to_camera := false
@onready var model: Node3D = $Model
var animation_player: AnimationPlayer

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)
	collision_layer = 0
	collision_mask = world_mask
	process_physics_priority = -10
	size_scale = SCALES[goomba_size]
	# Imported geometry is in metres; geo.inc.c adds a 0.25 scale. The
	# existing model has an authored 0.2 armature scale, so compensate here.
	model.scale *= size_scale * 0.25 / 0.2
	_normal_model_scale = model.scale
	model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	move_yaw = global_rotation.y
	target_yaw = move_yaw
	home_position = global_position
	var collider := $CollisionShape3D as CollisionShape3D
	var shape := CylinderShape3D.new()
	shape.radius = 40.0 / LibSM64.scale_factor
	shape.height = 50.0 * size_scale / LibSM64.scale_factor
	collider.shape = shape
	collider.position.y = shape.height / 2.0
	animation_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if animation_player and animation_player.has_animation(WALK_ANIMATION):
		animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var animation := animation_player.get_animation(WALK_ANIMATION).duplicate() as Animation
		animation.loop_mode = Animation.LOOP_LINEAR
		animation_player.get_animation_library("").add_animation(WALK_ANIMATION, animation)
		animation_player.play(WALK_ANIMATION)
		animation_player.advance(0.0)
	for visual: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := visual as MeshInstance3D
		mesh.visibility_range_end = DRAW_DISTANCES[goomba_size] / LibSM64.scale_factor
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			if material and material.albedo_texture:
				# The imported walking mesh has one textured face surface.
				if material.resource_name == "Material.001" or "face" in material.albedo_texture.resource_path:
					material = material.duplicate() as StandardMaterial3D
					mesh.set_surface_override_material(surface, material)
					_face_materials.append(material)
					_open_faces.append(material.albedo_texture)
	var library := model.find_child("fast64_f3d_material_library*", true, false) as Node3D
	if library:
		library.hide()
	var visibility_notifier := VisibleOnScreenNotifier3D.new()
	var bounds := 0.6 * size_scale
	visibility_notifier.aabb = AABB(Vector3(-bounds, 0.0, -bounds), Vector3(bounds * 2.0, bounds * 2.5, bounds * 2.0))
	visibility_notifier.screen_entered.connect(_on_screen_entered)
	visibility_notifier.screen_exited.connect(_on_screen_exited)
	add_child(visibility_notifier)
	_model_pose = model.transform
	_find_mario()
	reset_visual_interpolation()
	add_to_group("goombas")

func _drop_to_floor() -> void:
	if not is_inside_tree():
		return
	var hit: Dictionary = _ray(global_position + Vector3.UP * 0.78, global_position + Vector3.DOWN * 200.0)
	if not hit.is_empty():
		global_position.y = hit.position.y
		grounded = true
	home_position = global_position
	reset_visual_interpolation()

func reset_visual_interpolation() -> void:
	_previous_pose = global_transform
	_current_pose = global_transform
	_previous_animation_time = _animation_time
	_previous_model_pose = _model_pose
	_render_visual(1.0)

func _process(_delta: float) -> void:
	if not _visible_to_camera and get_viewport().get_camera_3d() != null:
		return
	var fraction := Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
	_render_visual(clampf((_accumulator + fraction) / STEP, 0.0, 1.0) if interpolate else 1.0)

func _on_screen_entered() -> void:
	_visible_to_camera = true

func _on_screen_exited() -> void:
	_visible_to_camera = false

func _render_visual(alpha: float) -> void:
	model.global_transform = History.interpolate_pose(_previous_pose, _current_pose, alpha) * History.interpolate_pose(_previous_model_pose, _model_pose, alpha)
	if animation_player and animation_player.current_animation != &"":
		var animation := animation_player.get_animation(WALK_ANIMATION)
		var interval := _animation_time - _previous_animation_time
		if interval < 0.0:
			interval += animation.length
		animation_player.seek(fposmod(_previous_animation_time + interval * alpha, animation.length), true)

func _physics_process(delta: float) -> void:
	if not _floor_initialized and is_instance_valid(PhysicsSpaceQuery3D.state_for(self)):
		_drop_to_floor()
		_floor_initialized = true
	_find_mario()
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP and not _finished:
		_accumulator -= STEP
		model.transform = _model_pose
		_previous_model_pose = _model_pose
		_previous_pose = _current_pose
		_previous_animation_time = _animation_time
		if animation_player:
			animation_player.seek(_animation_time, true)
		_step()
		_current_pose = global_transform
		_model_pose = model.transform
		if animation_player:
			_animation_time = animation_player.current_animation_position

func _step() -> void:
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	if not is_instance_valid(mario) or mario.id < 0:
		return
	var distance := global_position.distance_to(_mario_position()) * LibSM64.scale_factor
	# AI and blink partially update outside draw distance; native movement stops.
	var previous_state := state
	_contact_cooldown = maxi(0, _contact_cooldown - 1)
	if state == State.SQUISHED:
		model.scale.y = move_toward(model.scale.y, size_scale * 1.25 * 0.3, size_scale * 1.25 * 0.14)
		model.scale.x = size_scale * 1.25 * 2.0 - model.scale.y
		model.scale.z = model.scale.x
		if _state_timer > 15:
			_finish_death()
	elif state == State.KNOCKBACK:
		if grounded or not _wall_normal.is_zero_approx() or (_knockback_vertical and _state_timer >= 9):
			_finish_death()
	else:
		_blink()
		var speed := maxf(1.0, forward_speed / size_scale * 0.4)
		if animation_player:
			var previous_frame := int(animation_player.current_animation_position / STEP)
			animation_player.advance(STEP * speed)
			var frame := int(animation_player.current_animation_position / STEP)
			if relative_speed > 4.0 / 3.0 and frame != previous_frame and frame in [2, 17]:
				_sound(LibSM64.SOUND_OBJ_GOOMBA_WALK)
		match state:
			State.WALK:
				_walk(distance)
			State.ATTACKED_MARIO:
				if goomba_size == Size.TINY:
					_mark_dead()
					_finish_death(false)
				else:
					_begin_jump()
					target_yaw = _yaw_to(_mario_position())
					_turning = false
			State.JUMP:
				if grounded and vertical_speed <= 0.0:
					state = State.WALK
				else:
					move_yaw = rotate_toward(move_yaw, target_yaw, 0x800 * ANGLE_UNIT)
			State.STUNNED:
				forward_speed = 0.0
				if _state_timer >= HUGE_SPIN_STUN_TICKS:
					model.scale = _normal_model_scale
					state = State.WALK
		_check_mario_interaction()
		_check_object_attacks()
	if _finished:
		return
	if distance < DRAW_DISTANCES[goomba_size]:
		_move()
	if global_position.y < death_plane_y:
		_mark_dead()
		_finish_death(false)
	if state != State.KNOCKBACK:
		global_rotation.y = move_yaw
	_state_timer = _state_timer + 1 if state == previous_state else 0

func _walk(distance: float) -> void:
	var goal := _mario_position()
	if global_position.distance_to(home_position) * LibSM64.scale_factor > 1000.0:
		goal = home_position
		distance = 25000.0
	elif home_position.distance_to(goal) * LibSM64.scale_factor > 1000.0:
		distance = 20000.0
	forward_speed = move_toward(forward_speed, relative_speed * size_scale, 0.4)
	if _turning:
		move_yaw = rotate_toward(move_yaw, target_yaw, 0x200 * ANGLE_UNIT)
		_turning = absf(wrapf(target_yaw - move_yaw, -PI, PI)) > 0.00001
		return
	if distance >= 25000.0:
		target_yaw = _yaw_to(home_position)
		_walk_timer = SM64RNG.random_linear_offset(20, 30)
	if not _wall_normal.is_zero_approx():
		var reflected := Vector3(sin(move_yaw), 0, cos(move_yaw)).bounce(_wall_normal)
		target_yaw = atan2(reflected.x, reflected.z)
		_turning = true
	elif _hit_edge:
		target_yaw = wrapf(move_yaw + PI, -PI, PI)
		_turning = true
	elif _resolve_goomba_contact():
		_turning = true
	elif distance < 500.0:
		if relative_speed <= 2.0:
			_begin_jump()
		target_yaw = _yaw_to(goal)
		relative_speed = 20.0
	else:
		relative_speed = 4.0 / 3.0
		if _walk_timer > 0:
			_walk_timer -= 1
		elif (SM64RNG.random_u16() & 3) != 0:
			target_yaw = move_yaw + SM64RNG.random_sign() * 0x2000 * ANGLE_UNIT
			_walk_timer = SM64RNG.random_linear_offset(100, 100)
		else:
			_begin_jump()
			target_yaw = move_yaw + SM64RNG.random_sign() * 0x6000 * ANGLE_UNIT
	move_yaw = rotate_toward(move_yaw, target_yaw, 0x200 * ANGLE_UNIT)

func _begin_jump() -> void:
	state = State.JUMP
	forward_speed = 0.0
	vertical_speed = 50.0 / 3.0 * size_scale
	grounded = false
	_sound(LibSM64.SOUND_OBJ_GOOMBA_ALERT)

func _move() -> void:
	var direction := Vector3(sin(move_yaw), 0, cos(move_yaw))
	var horizontal := direction * forward_speed
	# SET_OBJ_PHYSICS stores drag 1000 / 100 = 10. The shared helper
	# removes velocity^2 * drag * 0.0001 independently on X and Z.
	horizontal.x = signf(horizontal.x) * maxf(0.0, absf(horizontal.x) - horizontal.x * horizontal.x * 0.001)
	horizontal.z = signf(horizontal.z) * maxf(0.0, absf(horizontal.z) - horizontal.z * horizontal.z * 0.001)
	forward_speed = horizontal.length()
	var motion := horizontal / LibSM64.scale_factor
	var next := global_position + motion
	var floor := _ray(next + Vector3.UP * 0.78, next + Vector3.DOWN * 2.0)
	_hit_edge = grounded and vertical_speed <= 0.0 and (floor.is_empty() or floor.normal.y < cos(deg_to_rad(78.0)) or global_position.y - floor.position.y > 0.5)
	if _hit_edge:
		motion = Vector3.ZERO
	vertical_speed = maxf(-78.0, vertical_speed - 8.0 / 3.0 * size_scale)
	motion.y = vertical_speed / LibSM64.scale_factor
	grounded = false
	_wall_normal = Vector3.ZERO
	for iteration in 4:
		if motion.is_zero_approx():
			break
		var collision := move_and_collide(motion)
		if collision == null:
			break
		var normal := collision.get_normal()
		if normal.y > 0.2:
			grounded = true
			if vertical_speed < 0:
				vertical_speed = 0.0
		elif normal.y < -0.5:
			vertical_speed = minf(0.0, vertical_speed)
		else:
			_wall_normal = normal
		motion = collision.get_remainder().slide(normal)
	velocity = (direction * forward_speed + Vector3.UP * vertical_speed) / (LibSM64.scale_factor * STEP)

func _resolve_goomba_contact() -> bool:
	for other in get_tree().get_nodes_in_group("goombas"):
		if other == self or other.is_queued_for_deletion() or other.state >= 100:
			continue
		var offset: Vector3 = global_position - other.global_position
		var horizontal := Vector3(offset.x, 0, offset.z)
		var radius: float = 42.0 * (size_scale + other.size_scale) / LibSM64.scale_factor
		if absf(offset.y) < 50.0 * size_scale / LibSM64.scale_factor and horizontal.length() < radius:
			var away := horizontal.normalized() if not horizontal.is_zero_approx() else Vector3.RIGHT
			global_position += away * (radius - horizontal.length()) * 0.5
			target_yaw = atan2(away.x, away.z)
			return true
	return false

func _check_mario_interaction() -> void:
	if state >= 100 or not is_instance_valid(mario) or mario.id < 0:
		return
	var offset := _mario_position() - global_position
	var radius := (72.0 * size_scale + 37.0) / LibSM64.scale_factor
	var top := 50.0 * size_scale / LibSM64.scale_factor
	if mario.spin_attack_reaches(global_position + Vector3.UP * (0.25 * size_scale), 0.42 * size_scale):
		if mario.claim_spin_hit(self):
			if goomba_size == Size.HUGE:
				_stun_from_spin()
			else:
				receive_attack(Attack.PUNCH)
		return
	if Vector2(offset.x, offset.z).length() >= radius or offset.y < -1.6 or offset.y > top:
		return
	if state == State.STUNNED:
		if mario.is_spin_punch_active():
			return
		var horizontal_speed := Vector2(mario.velocity.x, mario.velocity.z).length()
		var finish_radius := (40.0 * size_scale + 37.0) / LibSM64.scale_factor
		if Vector2(offset.x, offset.z).length() < finish_radius and horizontal_speed >= STUN_FINISH_SPEED \
				and (int(mario.action) & LibSM64.ACT_FLAG_AIR) == 0 and mario.kick_stunned_enemy(global_position):
			receive_attack(Attack.STOMP)
		return
	var action := int(mario.action)
	var flags := int(mario.flags)
	if (action & LibSM64.ACT_FLAG_INTANGIBLE) != 0 or (flags & LibSM64.MARIO_VANISH_CAP) != 0:
		return
	var descending := mario.velocity.y < 0.0
	if (flags & LibSM64.MARIO_METAL_CAP) != 0:
		receive_attack(Attack.FAST)
		return
	if descending and action == LibSM64.ACT_GROUND_POUND:
		receive_attack(Attack.GROUND_POUND)
		return
	if (action & LibSM64.ACT_FLAG_AIR) != 0 and descending and offset.y > 0.0:
		var bounce := mario.velocity
		bounce.y = 30.0 / (LibSM64.scale_factor * STEP)
		mario.push_by(Vector3(0, global_position.y + top - _mario_position().y, 0))
		mario.action = LibSM64.ACT_FREEFALL
		mario.flags = (flags & ~LibSM64.MARIO_UNKNOWN_08) as LibSM64.MarioFlags
		mario.velocity = bounce
		receive_attack(Attack.STOMP)
		_sound(LibSM64.SOUND_ACTION_BOUNCE_OFF_OBJECT)
		return
	var facing := absf(wrapf(_yaw_to(_mario_position()) + PI - mario.face_angle, -PI, PI))
	if facing <= PI / 3 and (flags & (LibSM64.MARIO_PUNCHING | LibSM64.MARIO_KICKING)) != 0:
		receive_attack(Attack.KICK if (flags & LibSM64.MARIO_KICKING) != 0 else Attack.PUNCH)
		return
	if facing <= PI / 2 and (flags & LibSM64.MARIO_TRIPPING) != 0:
		receive_attack(Attack.KICK)
		return
	if (action & (LibSM64.ACT_FLAG_ATTACKING | LibSM64.ACT_FLAG_RIDING_SHELL)) != 0 and (absf(mario.forward_velocity) >= 26.0 / (LibSM64.scale_factor * STEP) or action in [LibSM64.ACT_SLIDE_KICK, LibSM64.ACT_SLIDE_KICK_SLIDE]):
		receive_attack(Attack.FAST)
		return
	if _contact_cooldown == 0 and mario.invincibility_time <= 0 and (action & LibSM64.ACT_FLAG_INVULNERABLE) == 0:
		if DAMAGES[goomba_size] > 0:
			mario.take_damage(DAMAGES[goomba_size], 0, global_position)
		state = State.ATTACKED_MARIO
		_contact_cooldown = 12

func receive_attack(attack: Attack) -> void:
	if state >= 100 or _finished:
		return
	if state == State.STUNNED and attack not in [Attack.STOMP, Attack.GROUND_POUND]:
		return
	if goomba_size == Size.HUGE and attack not in [Attack.STOMP, Attack.GROUND_POUND]:
		state = State.ATTACKED_MARIO
		_state_timer = 0
		return
	_mark_dead()
	_state_timer = 0
	if attack in [Attack.STOMP, Attack.GROUND_POUND]:
		state = State.SQUISHED
		_blue_reward = goomba_size == Size.HUGE and attack == Attack.GROUND_POUND
		forward_speed = 0.0
	else:
		state = State.KNOCKBACK
		_knockback_vertical = attack in [Attack.KICK, Attack.FAST]
		forward_speed = 20.0 if _knockback_vertical else 50.0
		vertical_speed = 50.0 if _knockback_vertical else 30.0
		move_yaw = _yaw_to(_mario_position()) + PI if is_instance_valid(mario) else move_yaw
		grounded = false

func _stun_from_spin() -> void:
	if state == State.STUNNED:
		return
	state = State.STUNNED
	_state_timer = 0
	forward_speed = 0.0
	model.scale = Vector3(_normal_model_scale.x * 1.1, _normal_model_scale.y * 0.7, _normal_model_scale.z * 1.1)
	_sound(LibSM64.SOUND_OBJ_GOOMBA_ALERT)

func receive_object_attack() -> void:
	receive_attack(Attack.FAST)

func _mark_dead() -> void:
	if _marked_dead:
		return
	_marked_dead = true
	if is_instance_valid(spawner):
		spawner.mark_defeated(spawn_slot)
	defeated.emit()

func _finish_death(reward := true) -> void:
	if _finished:
		return
	_finished = true
	var particles := SM64ParticleSystem.for_node(self)
	if reward and particles:
		particles.emit_object_mist(global_position)
	_mark_dead()
	if reward and coin_scene:
		var coin := coin_scene.instantiate() as Coin3D
		coin.interpolate = interpolate
		coin.moving_coin = true
		coin.yellow_coin = not _blue_reward
		coin.blue_coin = _blue_reward
		coin.red_coin = false
		coin.coin_amount = 5 if _blue_reward else 1
		var parent := get_tree().current_scene
		coin.position = parent.to_local(global_position + Vector3.UP * (coin.coin_half_height - coin.sprite_offset_y + 0.05))
		parent.add_child(coin)
	_sound(LibSM64.SOUND_OBJ_ENEMY_DEATH_LOW if goomba_size == Size.HUGE else LibSM64.SOUND_OBJ_ENEMY_DEATH_HIGH)
	queue_free()

func _blink() -> void:
	if _blink_timer > 0:
		_blink_timer -= 1
	else:
		_blink_timer = SM64RNG.random_linear_offset(30, 50)
	var closed := _blink_timer <= 5
	for index in _face_materials.size():
		_face_materials[index].albedo_texture = CLOSED_FACE if closed else _open_faces[index]
	blink_changed.emit(closed)

func _check_object_attacks() -> void:
	for effect in get_tree().get_nodes_in_group("enemy_explosions"):
		if global_position.distance_to(effect.global_position) < (150.0 + 42.0 * size_scale) / LibSM64.scale_factor:
			receive_object_attack()
			return
	for shell in get_tree().get_nodes_in_group("koopa_shells"):
		if global_position.distance_to(shell.global_position) < (50.0 + 42.0 * size_scale) / LibSM64.scale_factor:
			receive_object_attack()
			return

func _mario_position() -> Vector3:
	var pose: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	return pose.position + mario.collision_position_offset if pose else mario.global_position

func _find_mario() -> void:
	if not is_instance_valid(mario) and get_tree().current_scene:
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if is_instance_valid(mario) and (mario != _collision_mario or _mario_bodies.is_empty()):
		_collision_mario = mario
		for body: Node in mario.find_children("*", "CollisionObject3D", true, false):
			var collider := body as CollisionObject3D
			add_collision_exception_with(collider)
			_mario_bodies.append(collider)

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, world_mask)
	var excluded: Array[RID] = [get_rid()]
	for body in _mario_bodies:
		if is_instance_valid(body):
			excluded.append(body.get_rid())
	query.exclude = excluded
	return PhysicsSpaceQuery3D.intersect_ray(self, query)

func _yaw_to(point: Vector3) -> float:
	return atan2(point.x - global_position.x, point.z - global_position.z)

func _sound(sound: int) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(sound, global_position)
