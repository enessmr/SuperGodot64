class_name BobOmb3D
extends CharacterBody3D
const History = preload("res://assets/sm64_visual_interpolator.gd")
## Port of bobomb.inc.c and obj_behaviors.c. Speeds are N64 units/30 Hz frame.
## The binding has no native heldObj API; grab/throw/drop use a Godot owner.

signal exploded
signal respawned
signal fuse_smoke_requested(world_position: Vector3)
signal blink_changed(closed: bool)

enum BobOmbState { PATROL = 0, LAUNCHED = 1, CHASE = 2, EXPLODE = 3, LAVA_DEATH = 100, DEATH_PLANE_DEATH = 101 }
enum HeldState { FREE, HELD, THROWN, DROPPED }
const FPS := 30.0
const STEP := 1.0 / FPS
const FUSE_TIME := 151
const EXPLOSION_FRAMES := 5
const WALK_ANIMATION := &"0 - Walking_002"
const HELD_ANIMATION := &"1 - Strugling_002"
const CLOSED_EYES: Texture2D = preload("res://models/bob-omb_eyes_blink.rgba16.png")
const EYE_SURFACE := 4 # Godot's Surface 5 in the skinned Bob-omb mesh.
const OWNER_META := &"held_bob_omb"
const FLOOR_AND_OBJECT_MASK: int = 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
const ACT_PICKING_UP := 0x00000383
const ACT_DIVE_PICKING_UP := 0x00000385
const ACT_THROWING := 0x80000588
const ACT_HEAVY_THROW := 0x80000589
const ACT_AIR_THROW := 0x830008AB
const ACT_AIR_THROW_LAND := 0x80000A36

@export var stationary := false
@export var patrol_speed := 5.0
@export var chase_speed := 20.0
@export var gravity := 2.5
@export var friction := 0.8
@export var buoyancy := 1.3
@export var fuse_time := FUSE_TIME
@export var interpolate := true
## Visual facing correction in degrees; does not change the movement heading.
@export_range(-180.0, 180.0, 0.1) var model_yaw_offset := 0.0
@export var grab_action: StringName = &"libsm64_mario_inputs_button_b"
@export var explosion_scene: PackedScene = preload("res://assets/bob_omb_explosion.tscn")
@export var coin_scene: PackedScene = preload("res://assets/coin.tscn")
## Optional level adapter exposing water_level_at(world_position) in world units.
@export var water_provider: Node
@export var death_plane_y := -100.0
@export_flags_3d_physics var world_mask: int = FLOOR_AND_OBJECT_MASK

var state: BobOmbState = BobOmbState.PATROL:
	set(value):
		if state != value:
			state = value
			_action_timer = 0
var held_state: HeldState = HeldState.FREE
var fuse_lit := false
var fuse_timer := 0
var home_position: Vector3
var move_yaw := 0.0
var mario: LibSM64Mario
var explosion_scale := 1.0
var model: Node3D
var animation_player: AnimationPlayer
var _base_model_scale := Vector3.ONE
var _forward_speed := 0.0
var _vertical_speed := 0.0
var _grounded := false
var _floor_initialized := false
var _action_timer := 0
var _accumulator := 0.0
var _blink_timer := 0
var _waiting_respawn := false
var _coin_dropped := false
var _grab_pressed := false
var _grab_pending := false
var _face_follows_move := true
var _eye_materials: Array[StandardMaterial3D] = []
var _visual_previous := Transform3D.IDENTITY
var _visual_current := Transform3D.IDENTITY
var _model_simulation_transform := Transform3D.IDENTITY
var _animation_previous_time := 0.0
var _animation_current_time := 0.0
var _collision_mario: LibSM64Mario
var _mario_bodies: Array[CollisionObject3D] = []
var _throw_frames := 0
var _hand_anchor: Marker3D
const OPEN_EYES: Texture2D = preload("res://models/bob_omb_bob-omb_eyes.rgba16.png")

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)
	collision_layer = 0
	collision_mask = world_mask
	model = get_node_or_null("Model") as Node3D
	if model:
		_base_model_scale = model.scale
		model.rotate_y(deg_to_rad(model_yaw_offset))
		# Rendering interpolates the 30 Hz behavior itself, independently of
		# Godot's physics tick rate and global interpolation setting.
		model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	animation_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if animation_player:
		animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var walk := animation_player.get_animation(WALK_ANIMATION)
		if walk:
			# ANIMATE(0) in the behavior script loops the imported walking clip.
			walk = walk.duplicate() as Animation
			walk.loop_mode = Animation.LOOP_LINEAR
			animation_player.get_animation_library("").add_animation(WALK_ANIMATION, walk)
	if model:
		var visual := model.get_node_or_null("ArmatureObj/Skeleton3D/skinned") as MeshInstance3D
		if visual and visual.mesh and visual.mesh.get_surface_count() > EYE_SURFACE:
			var material := visual.get_active_material(EYE_SURFACE) as StandardMaterial3D
			if material:
				# Each Bob-omb blinks independently without changing the shared mesh.
				material = material.duplicate() as StandardMaterial3D
				material.albedo_texture = OPEN_EYES
				visual.set_surface_override_material(EYE_SURFACE, material)
				_eye_materials.append(material)
	var collider := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider == null:
		collider = CollisionShape3D.new()
		collider.name = "CollisionShape3D"
		add_child(collider)
	var shape := CylinderShape3D.new()
	shape.radius = 65.0 / LibSM64.scale_factor
	shape.height = 113.0 / LibSM64.scale_factor
	collider.shape = shape
	collider.scale = Vector3.ONE / global_basis.get_scale().abs()
	collider.position.y = shape.height * 0.5 / global_basis.get_scale().y
	move_yaw = global_rotation.y
	home_position = global_position
	add_to_group("bob_ombs")
	find_mario()
	play_animation(WALK_ANIMATION)
	_reset_visual_interpolation()

func _drop_to_floor() -> void:
	if not is_inside_tree():
		return
	var hit: Dictionary = _ray(global_position + Vector3.UP * 200.0 / LibSM64.scale_factor, global_position + Vector3.DOWN * 200.0)
	if not hit.is_empty():
		global_position.y = hit.position.y
		_grounded = true
	home_position = global_position
	reset_physics_interpolation()
	_reset_visual_interpolation()
	_floor_initialized = true

func _reset_visual_interpolation() -> void:
	if model:
		_model_simulation_transform = model.transform
		_visual_current = model.global_transform
		_visual_previous = _visual_current
	_animation_previous_time = _animation_current_time

func _restore_visual_simulation() -> void:
	if model:
		model.transform = _model_simulation_transform
	if animation_player and animation_player.current_animation != &"":
		animation_player.seek(_animation_current_time, true)

func _render_visual(alpha: float) -> void:
	if model:
		if held_state == HeldState.HELD and is_instance_valid(mario):
			# Follow the same rendered Mario pose as his hands, without a second
			# interpolation delay from the Bob-omb's 30 Hz history.
			var hand_pose := _held_body_pose(true)
			hand_pose.basis = hand_pose.basis.orthonormalized()
			model.global_transform = hand_pose * _model_simulation_transform
		else:
			model.global_transform = History.interpolate_pose(_visual_previous, _visual_current, alpha)
	if animation_player and animation_player.current_animation != &"":
		var clip := animation_player.get_animation(animation_player.current_animation)
		var interval := _animation_current_time - _animation_previous_time
		if interval < 0.0 and clip.loop_mode != Animation.LOOP_NONE:
			interval += clip.length
		var time := _animation_previous_time + interval * alpha
		if clip.loop_mode != Animation.LOOP_NONE:
			time = fposmod(time, clip.length)
		animation_player.seek(time, true)

func _process(_delta: float) -> void:
	var fraction := Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
	var alpha := clampf((_accumulator + fraction) / STEP, 0.0, 1.0) if interpolate else 1.0
	_render_visual(alpha)

func _physics_process(delta: float) -> void:
	if not _floor_initialized:
		var physics_space: PhysicsDirectSpaceState3D = PhysicsSpaceQuery3D.state_for(self)
		if physics_space == null:
			return
		_drop_to_floor()
	find_mario()
	var pressed := InputMap.has_action(grab_action) and Input.is_action_pressed(grab_action)
	_grab_pending = _grab_pending or (pressed and not _grab_pressed)
	_grab_pressed = pressed
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		_restore_visual_simulation()
		_visual_previous = _visual_current
		_animation_previous_time = _animation_current_time
		_step()
		if model:
			_model_simulation_transform = model.transform
			_visual_current = model.global_transform
		if animation_player:
			_animation_current_time = animation_player.current_animation_position

func _step() -> void:
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	if _waiting_respawn:
		if is_instance_valid(mario) and home_position.distance_to(mario.global_position) >= 3000.0 / LibSM64.scale_factor:
			_respawn()
		_grab_pending = false
		return
	# bhv_bobomb_loop freezes movement, fuse, blink and held logic outside 4000.
	if not is_instance_valid(mario) or global_position.distance_to(mario.global_position) >= 4000.0 / LibSM64.scale_factor:
		# oTimer is maintained by the behavior interpreter, outside the radius gate.
		_action_timer += 1
		_grab_pending = false
		return
	var previous_action := state
	match held_state:
		HeldState.FREE:
			_free_loop()
		HeldState.HELD:
			_held_loop()
		HeldState.THROWN:
			_release_owner()
			held_state = HeldState.FREE
			_face_follows_move = false
			_forward_speed = 25.0
			_vertical_speed = 20.0
			state = BobOmbState.LAUNCHED
		HeldState.DROPPED:
			_release_owner()
			held_state = HeldState.FREE
			_forward_speed = 0.0
			_vertical_speed = 0.0
			state = BobOmbState.PATROL
			play_animation(WALK_ANIMATION)
	if _waiting_respawn:
		return
	_blink()
	if fuse_lit:
		var period_mask := 1 if fuse_timer > 120 else 7
		if (fuse_timer & period_mask) == 0:
			_spawn_fuse_smoke()
		_sound(LibSM64.SOUND_AIR_BOBOMB_LIT_FUSE)
		fuse_timer += 1
	if state == previous_action:
		_action_timer += 1
	if _face_follows_move and held_state != HeldState.HELD:
		global_rotation.y = move_yaw
	if animation_player:
		animation_player.advance(STEP * (2.0 if state == BobOmbState.CHASE else 1.0))
	_grab_pending = false

func _free_loop() -> void:
	match state:
		BobOmbState.PATROL:
			if not stationary:
				_forward_speed = patrol_speed
				_object_step()
				# Original gate is Mario's distance to HOME, not to the Bob-omb.
				if home_position.distance_to(mario.global_position) < 400.0 / LibSM64.scale_factor:
					if absf(wrapf(calculate_angle_to_mario() - move_yaw, -PI, PI)) < TAU * 0x2000 / 65536.0:
						fuse_lit = true
						state = BobOmbState.CHASE
				else:
					move_yaw = rotate_toward(move_yaw, _yaw_to(home_position), TAU * 320.0 / 65536.0)
				_check_floor_death()
		BobOmbState.CHASE:
			_forward_speed = chase_speed
			_object_step()
			if animation_player:
				var frame := int(animation_player.current_animation_position * FPS)
				if frame == 5 or frame == 16:
					_sound(LibSM64.SOUND_OBJ_BOBOMB_WALK)
			move_yaw = rotate_toward(move_yaw, calculate_angle_to_mario(), TAU * 0x800 / 65536.0)
			_check_floor_death()
		BobOmbState.LAUNCHED:
			_object_step()
			if _grounded:
				start_explosion()
		BobOmbState.EXPLODE:
			if _action_timer < EXPLOSION_FRAMES:
				explosion_scale = 1.0 + float(_action_timer) / 5.0
				if model:
					model.scale = _base_model_scale * explosion_scale
			else:
				spawn_explosion()
				_spawn_coin()
				exploded.emit()
				_deactivate()
		BobOmbState.LAVA_DEATH:
			if _action_timer > 30:
				_deactivate()
			else:
				global_position.y -= 10.0 / LibSM64.scale_factor
		BobOmbState.DEATH_PLANE_DEATH:
			_deactivate()
	if _waiting_respawn:
		return
	_check_mario_interaction()
	_check_object_attacks()
	if fuse_timer >= fuse_time:
		start_explosion()

func _object_step() -> void:
	var speed_scale := FPS / LibSM64.scale_factor
	var horizontal := Vector3(sin(move_yaw), 0, cos(move_yaw)) * _forward_speed
	var next := global_position + horizontal / LibSM64.scale_factor
	var floor_hit := _ray(next + Vector3.UP * 0.37, next + Vector3.DOWN * 200.0)
	var water_y := -INF
	if is_instance_valid(water_provider) and water_provider.has_method("water_level_at"):
		water_y = float(water_provider.call("water_level_at", global_position))
	var underwater := water_y > global_position.y
	_vertical_speed = clampf(_vertical_speed - gravity * (buoyancy - 1.0 if underwater else 1.0), -75.0, 75.0)
	var vertical_motion := _vertical_speed / LibSM64.scale_factor
	_grounded = false
	if not floor_hit.is_empty():
		var normal: Vector3 = floor_hit.normal
		var floor_y: float = floor_hit.position.y
		if normal.y < 0.5 and floor_y > global_position.y:
			var reflected := horizontal.bounce(normal)
			move_yaw = atan2(reflected.x, reflected.z)
			vertical_motion = 0.0
		else:
			if global_position.y + vertical_motion < floor_y:
				vertical_motion = floor_y - global_position.y
				_grounded = true
				_vertical_speed = -_vertical_speed * 0.5 if _vertical_speed < -17.5 else 0.0
			var height_above_floor := (global_position.y + vertical_motion - floor_y) * LibSM64.scale_factor
			if height_above_floor >= 0.0 and height_above_floor < 37.0:
				var acceleration := gravity * (buoyancy - 1.0 if underwater else 1.0)
				var slope := Vector3(normal.x, 0, normal.z)
				horizontal += slope * slope.length_squared() * acceleration * 2.0
				if not horizontal.is_zero_approx():
					move_yaw = atan2(horizontal.x, horizontal.z)
				_forward_speed = horizontal.length() * (0.8 if underwater else friction)
			elif underwater:
				_forward_speed *= 0.8
	else:
		# object_step turns away from missing floors instead of walking off the map.
		move_yaw = wrapf(move_yaw + PI, -PI, PI)
		vertical_motion = 0.0
	var motion := Vector3(sin(move_yaw) * _forward_speed / LibSM64.scale_factor, vertical_motion, cos(move_yaw) * _forward_speed / LibSM64.scale_factor)
	var reflected_wall := false
	for i in 4:
		if motion.is_zero_approx():
			break
		var collision := move_and_collide(motion)
		if collision == null:
			break
		var normal := collision.get_normal()
		if normal.y >= 0.5:
			_grounded = true
			if _vertical_speed < 0.0:
				_vertical_speed = -_vertical_speed * 0.5 if _vertical_speed < -17.5 else 0.0
		elif normal.y <= -0.5:
			_vertical_speed = minf(_vertical_speed, 0.0)
		elif not reflected_wall:
			var reflected := Vector3(sin(move_yaw), 0, cos(move_yaw)).bounce(normal)
			move_yaw = atan2(reflected.x, reflected.z)
			reflected_wall = true
		motion = collision.get_remainder().slide(normal)
	if underwater:
		_vertical_speed *= 0.8
	velocity = Vector3(sin(move_yaw) * _forward_speed, _vertical_speed, cos(move_yaw) * _forward_speed) * speed_scale

func _check_floor_death() -> void:
	if global_position.y < death_plane_y:
		state = BobOmbState.DEATH_PLANE_DEATH
		return
	if not _grounded:
		return
	var hit := _ray(global_position + Vector3.UP * 0.1, global_position + Vector3.DOWN * 0.2)
	if hit.is_empty():
		return
	var floor_node := hit.collider as Node
	var surface_type := int(floor_node.get_meta("sm64_surface_type", 0))
	var properties := LibSM64SurfaceHandlerBase.find_surface_properties(floor_node)
	if properties == null and floor_node.get_parent():
		properties = LibSM64SurfaceHandlerBase.find_surface_properties(floor_node.get_parent())
	if properties:
		surface_type = int(properties.surface_type)
	if surface_type == 1:
		state = BobOmbState.LAVA_DEATH
	elif surface_type == 10:
		state = BobOmbState.DEATH_PLANE_DEATH

func grab(holder: LibSM64Mario) -> bool:
	if _waiting_respawn or held_state != HeldState.FREE or not is_instance_valid(holder) or holder.id < 0:
		return false
	var current: Variant = holder.get_meta(OWNER_META) if holder.has_meta(OWNER_META) else null
	if is_instance_valid(current) and current != self:
		return false
	mario = holder
	holder.set_meta(OWNER_META, self)
	held_state = HeldState.HELD
	_throw_frames = 0
	fuse_lit = true
	velocity = Vector3.ZERO
	if (int(holder.action) & LibSM64.ACT_FLAG_AIR) != 0:
		holder.action = LibSM64.ACT_HOLD_FREEFALL
	elif (int(holder.action) & LibSM64.ACT_FLAG_SWIMMING) != 0:
		holder.action = LibSM64.ACT_HOLD_WATER_IDLE
	else:
		holder.action = LibSM64.ACT_HOLD_WALKING if absf(holder.forward_velocity) > 0.5 else LibSM64.ACT_HOLD_IDLE
	play_animation(HELD_ANIMATION)
	_hand_anchor = holder.get_node_or_null("HeldObjectPos") as Marker3D
	# Keep compatibility with levels using the earlier hand marker names.
	if _hand_anchor == null:
		_hand_anchor = holder.get_node_or_null("HOP") as Marker3D
	if _hand_anchor == null:
		_hand_anchor = holder.get_node_or_null("Marker3D") as Marker3D
	var hand_pose := _held_body_pose()
	global_position = hand_pose.origin
	global_basis = hand_pose.basis.orthonormalized()
	return true

func throw_from_holder() -> void:
	if held_state == HeldState.HELD:
		if is_instance_valid(mario):
			global_position = _hand_pose().origin
			move_yaw = mario.face_angle - PI / 2.0
			if is_instance_valid(_hand_anchor):
				# This hand marker's throw axis is local -X. Model correction
				# affects appearance, not the marker's throw direction.
				var forward := -_hand_pose().basis.x
				if Vector2(forward.x, forward.z).length_squared() > 0.000001:
					move_yaw = atan2(forward.x, forward.z)
		if is_instance_valid(mario) and int(mario.action) not in [ACT_THROWING, ACT_HEAVY_THROW, ACT_AIR_THROW, ACT_AIR_THROW_LAND]:
			mario.action = ACT_AIR_THROW if (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 else ACT_THROWING
		held_state = HeldState.THROWN

func drop_from_holder() -> void:
	if held_state == HeldState.HELD:
		held_state = HeldState.DROPPED

func kick(yaw: float) -> void:
	if _waiting_respawn or held_state != HeldState.FREE:
		return
	move_yaw = yaw
	_forward_speed = 25.0
	_vertical_speed = 30.0
	state = BobOmbState.LAUNCHED

func receive_object_attack() -> void:
	if not _waiting_respawn:
		start_explosion()

func _held_loop() -> void:
	if not is_instance_valid(mario):
		drop_from_holder()
		return
	var hand_pose := _held_body_pose()
	global_position = hand_pose.origin
	global_basis = hand_pose.basis.orthonormalized()
	velocity = Vector3.ZERO
	fuse_lit = true
	if fuse_timer >= fuse_time:
		state = BobOmbState.EXPLODE
		drop_from_holder()
	elif int(mario.action) in [ACT_THROWING, ACT_HEAVY_THROW, ACT_AIR_THROW, ACT_AIR_THROW_LAND]:
		_throw_frames += 1
		var release_frame := 4 if int(mario.action) in [ACT_AIR_THROW, ACT_AIR_THROW_LAND] else (13 if int(mario.action) == ACT_HEAVY_THROW else 7)
		if _throw_frames >= release_frame:
			throw_from_holder()
	elif _grab_pending:
		mario.action = ACT_AIR_THROW if (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 else ACT_THROWING
		_throw_frames = 0
	elif (int(mario.action) & (LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE)) != 0:
		drop_from_holder()
	else:
		# Keep the Godot owner in the matching native carry action if another
		# controller requests ordinary locomotion while we're still holding.
		match mario.action:
			LibSM64.ACT_IDLE:
				mario.action = LibSM64.ACT_HOLD_IDLE
			LibSM64.ACT_WALKING:
				mario.action = LibSM64.ACT_HOLD_WALKING
			LibSM64.ACT_DECELERATING:
				mario.action = LibSM64.ACT_HOLD_DECELERATING
			LibSM64.ACT_JUMP:
				mario.action = LibSM64.ACT_HOLD_JUMP
			LibSM64.ACT_FREEFALL:
				mario.action = LibSM64.ACT_HOLD_FREEFALL
			_:
				if not mario.action_name.begins_with("ACT_HOLD_"):
					drop_from_holder()

func _held_body_pose(rendered := false) -> Transform3D:
	var hand_pose := _hand_pose(rendered)
	# The model correction makes a free Bob-omb face +Z. In Mario's hands,
	# align that forward axis with the hand marker's -X throw direction.
	hand_pose.basis *= Basis(Vector3.UP, -PI / 2.0)
	return hand_pose


func _hand_pose(rendered := false) -> Transform3D:
	var holder_pose := mario.global_transform
	if not rendered and mario._mario_interpolator.mario_state_current:
		var pose: LibSM64MarioState = mario._mario_interpolator.mario_state_current
		holder_pose = Transform3D(Basis(Vector3.UP, pose.face_angle).scaled(mario.global_basis.get_scale()), pose.position + mario.collision_position_offset)
	if is_instance_valid(_hand_anchor):
		var local_anchor := mario.global_transform.affine_inverse() * _hand_anchor.global_transform
		return holder_pose * local_anchor
	# Other levels can omit a hand marker; use the original carry pose there.
	return holder_pose * Transform3D(Basis.IDENTITY, Vector3(-100.0, 60.0, 0) / LibSM64.scale_factor)

func _check_mario_interaction() -> void:
	if mario.id < 0 or held_state != HeldState.FREE or state in [BobOmbState.LAVA_DEATH, BobOmbState.DEATH_PLANE_DEATH]:
		return
	var mario_feet: Vector3 = mario._mario_interpolator.mario_state_current.position + mario.collision_position_offset
	var offset := mario_feet - global_position
	var radius := (65.0 + 37.0) / LibSM64.scale_factor
	if mario.spin_attack_reaches(global_position + Vector3.UP * 0.5, 0.65):
		if mario.claim_spin_hit(self):
			kick(mario.face_angle)
		return
	if Vector2(offset.x, offset.z).length() >= radius or offset.y < -160.0 / LibSM64.scale_factor or offset.y > 113.0 / LibSM64.scale_factor:
		return
	var action := int(mario.action)
	if (action & (LibSM64.ACT_FLAG_INTANGIBLE | LibSM64.ACT_FLAG_INVULNERABLE)) != 0:
		return
	var flags := int(mario.flags)
	var facing_error := absf(wrapf(calculate_angle_to_mario() + PI - mario.face_angle, -PI, PI))
	if ((flags & LibSM64.MARIO_KICKING) != 0 and facing_error <= PI / 3.0) or ((flags & LibSM64.MARIO_TRIPPING) != 0 and facing_error <= PI / 2.0):
		kick(mario.face_angle)
		return
	if action in [LibSM64.ACT_DIVE, LibSM64.ACT_DIVE_SLIDE, LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, ACT_PICKING_UP, ACT_DIVE_PICKING_UP] or (_grab_pending and facing_error < PI / 3.0):
		grab(mario)
		return
	# Contact is one-way: Mario's proxy must never block or deflect us.
	var horizontal := Vector3(offset.x, 0, offset.z)
	var direction := horizontal.normalized() if not horizontal.is_zero_approx() else Vector3(sin(move_yaw), 0, cos(move_yaw))
	var target := global_position + direction * (radius + 0.001)
	target.y = mario_feet.y
	mario.push_by(target - mario_feet)

func _check_object_attacks() -> void:
	# obj_attack_collided_from_other_object flags the touched Chomp as attacked
	# and makes the Bob-omb explode, including after a throw or kick.
	for chomp: Node in get_tree().get_nodes_in_group("chain_chomps"):
		if not chomp is ChainChomp3D or chomp.state == ChainChomp3D.State.DONE or chomp.is_queued_for_deletion():
			continue
		var offset: Vector3 = chomp.global_position - global_position
		if Vector2(offset.x, offset.z).length() < (65.0 + 160.0) / LibSM64.scale_factor and offset.y <= 113.0 / LibSM64.scale_factor and offset.y >= -320.0 / LibSM64.scale_factor:
			chomp.receive_object_attack()
			receive_object_attack()
	for other: Node in get_tree().get_nodes_in_group("bob_ombs"):
		if other == self or not other is BobOmb3D or other._waiting_respawn or other.held_state != HeldState.FREE:
			continue
		var offset: Vector3 = other.global_position - global_position
		if Vector2(offset.x, offset.z).length() < 130.0 / LibSM64.scale_factor and absf(offset.y) < 113.0 / LibSM64.scale_factor:
			other.receive_object_attack()
			receive_object_attack()

func _release_owner() -> void:
	if is_instance_valid(mario) and mario.has_meta(OWNER_META) and mario.get_meta(OWNER_META) == self:
		mario.remove_meta(OWNER_META)
		if mario.action_name.begins_with("ACT_HOLD_"):
			mario.action = LibSM64.ACT_FREEFALL if (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 else LibSM64.ACT_IDLE

func _exit_tree() -> void:
	_release_owner()

func _deactivate() -> void:
	_release_owner()
	held_state = HeldState.FREE
	_waiting_respawn = true
	velocity = Vector3.ZERO
	hide()

func _respawn() -> void:
	_restore_visual_simulation()
	_waiting_respawn = false
	global_position = home_position
	move_yaw = 0.0
	global_rotation.y = move_yaw
	state = BobOmbState.PATROL
	_action_timer = 0
	fuse_lit = false
	fuse_timer = 0
	_forward_speed = 0.0
	_vertical_speed = 0.0
	_blink_timer = 0
	_set_blink(false)
	_face_follows_move = true
	explosion_scale = 1.0
	if model:
		model.scale = _base_model_scale
	play_animation(WALK_ANIMATION)
	show()
	reset_physics_interpolation()
	_reset_visual_interpolation()
	respawned.emit()

func _spawn_coin() -> void:
	if _coin_dropped:
		return
	_coin_dropped = true
	if coin_scene == null:
		return
	var instance := coin_scene.instantiate()
	var coin := instance as Coin3D
	if coin == null:
		instance.free()
		push_error("BobOmb3D: coin_scene must have a Coin3D root.")
		return
	coin.interpolate = interpolate
	coin.moving_coin = true
	coin.yellow_coin = true
	coin.blue_coin = false
	coin.red_coin = false
	coin.coin_amount = 1
	var parent := get_tree().current_scene if get_tree().current_scene else get_parent()
	var at := global_position + Vector3.UP * (coin.coin_half_height - coin.sprite_offset_y + 0.05)
	coin.position = parent.to_local(at) if parent is Node3D else at
	parent.add_child(coin)
	coin.owner = parent
	coin.reset_physics_interpolation()

func _blink() -> void:
	# curr_obj_random_blink in sm64/src/game/behaviors/bobomb.inc.c:
	# 1% chance per 30 Hz frame, closed 1-5, open 6-10, closed 11-15.
	if _blink_timer == 0:
		if int(SM64RNG.random_float() * 100.0) == 0:
			_blink_timer = 1
			_set_blink(true)
	else:
		_blink_timer += 1
		if _blink_timer == 6 or _blink_timer > 15:
			_set_blink(false)
		elif _blink_timer == 11:
			_set_blink(true)
		if _blink_timer > 15:
			_blink_timer = 0

func _set_blink(closed: bool) -> void:
	for material in _eye_materials:
		material.albedo_texture = CLOSED_EYES if closed else OPEN_EYES
	blink_changed.emit(closed)

func _spawn_fuse_smoke() -> void:
	# bhv_bobomb_fuse_smoke_init consumes three RNG draws in X/Y/Z order.
	var offset := Vector3(int(SM64RNG.random_float() * 80.0) - 40,
		int(SM64RNG.random_float() * 80.0) + 60, int(SM64RNG.random_float() * 80.0) - 40)
	var at := global_position + offset / LibSM64.scale_factor
	fuse_smoke_requested.emit(at)
	var particles := SM64ParticleSystem.for_node(self)
	if particles:
		particles.emit_fuse_smoke(at)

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

func calculate_angle_to_mario() -> float:
	return _yaw_to(mario.global_position) if is_instance_valid(mario) else move_yaw

func play_animation(anim_name: StringName) -> void:
	if animation_player and animation_player.has_animation(anim_name) and animation_player.current_animation != anim_name:
		animation_player.play(anim_name)
		_animation_current_time = 0.0
		_animation_previous_time = 0.0

func find_mario() -> void:
	if not is_instance_valid(mario):
		var root := get_tree().current_scene
		if root:
			mario = root.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if is_instance_valid(mario) and mario != _collision_mario:
		# Held visuals must read Mario after his render interpolation, even
		# when the Bob-omb appears earlier in the scene tree.
		process_priority = maxi(process_priority, mario.process_priority + 1)
		_collision_mario = mario
		for body in _mario_bodies:
			if is_instance_valid(body):
				remove_collision_exception_with(body)
		_mario_bodies.clear()
		for body: Node in mario.find_children("*", "CollisionObject3D", true, false):
			var collider := body as CollisionObject3D
			add_collision_exception_with(collider)
			_mario_bodies.append(collider)

func start_explosion() -> void:
	state = BobOmbState.EXPLODE

func spawn_explosion() -> void:
	if explosion_scene:
		var explosion := explosion_scene.instantiate() as Node3D
		if explosion is BobOmbExplosion:
			explosion.interpolate = interpolate
		explosion.position = get_parent().to_local(global_position)
		get_parent().add_child(explosion)
		if explosion.has_method("set_mario"):
			explosion.set_mario(mario)

func _sound(sound: int) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(sound, global_position, 1.0, get_instance_id())
