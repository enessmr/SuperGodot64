@icon("res://assets/coin3d.svg")
class_name Coin3D
extends MeshInstance3D

signal purple_collected(coin: Coin3D)

const MAX_STEP := 0.5  # max raycast distance per substep, in meters
const SKIN := 0.01     # lift off surfaces so rays never start inside geometry

const History = preload("res://assets/sm64_visual_interpolator.gd")
const PURPLE_COIN_MODEL = preload("res://models/purple_coin_bake.tscn")
const STEP := 1.0 / 30.0
const PURPLE_SPIN_SPEED := TAU / 2.0
const BLINK_START_SEC := 400.0 * STEP
const BLINK_TOGGLE_SEC := STEP
const DESPAWN_SEC := 443.0 * STEP
# sound/sequences/00_sound_player.s: .major_scale for red coin pickups.
const RED_COIN_SEMITONES := [0, 2, 4, 5, 7, 9, 11, 12]

@export_group("Collection")
@export var give_radius := 2.0
@export var meshwc: GeometryInstance3D
@export var coin_amount: int = 1
@export var red_coin : bool = false
@export var blue_coin : bool = false
@export var yellow_coin : bool = true
@export var purple_coin := false

@export_group("Moving Coin Mode")
@export var moving_coin := false
## Additional N64 vertical launch speed for loot (oCoinBaseVelY).
@export var spawn_base_velocity := 0.0
@export var interpolate: bool = true
@export var gravity := 36.0
@export var bounce_damping := 0.7
@export var ground_friction := 1.0
## Native oDragStrength=10: quadratic drag of 0.001 per N64 velocity component.
@export var drag_strength := 10.0
@export var drop_sound := LibSM64.SOUND_GENERAL_COIN_DROP

@export_group("Hitbox")
## Full extents of the hitbox. Vertical range runs from
## (origin.y + hitbox_bottom_offset) up by hitbox_size.y.
@export var hitbox_size := Vector3(2.0, 0.64, 2.0)
@export var mario_center_height := 0.8

## Distance from Coin3D's origin down to the bottom of the hitbox.
@export var hitbox_bottom_offset := 0.0

@export_group("Sprite")
@export var sprite_frames_file: SpriteFrames = preload("res://assets/coin_rotation_frames.tres")
@export var sprite_color: Color = Color("#e3e300")
@export var sprite_color_2: Color = Color("#E60003")
@export var sprite_color_3: Color = Color("#6D6DE8")
@export var sprite_pixel_size := 0.0013
@export var sprite_pixel_size_2 := 0.002
@export var animationname := "rotation"

## Sprite center offset from the origin.
@export var sprite_offset_y := 0.32

## Half the coin's visual height.
@export var coin_half_height := 0.32

## Extra nudge on the floor ray only.
@export var ray_extra_offset := 0.0

var _used := false
# Spawned coins become collectible on their first descent (SM64 coin.inc.c).
var _spawn_collectible := true
var _velocity := Vector3.ZERO
var _grounded := false
var _bounce_count := 0
var _lifetime := 0.0
var _blink_timer := 0.0
var _motion_accumulator := 0.0
var _animation_accumulator := 0.0
var _animation_state := 0
var _floor_normal := Vector3.UP
var _visual_previous := Transform3D.IDENTITY
var _visual_current := Transform3D.IDENTITY
var _sprite_rest := Transform3D.IDENTITY
var _model_rest := Transform3D.IDENTITY
var _spin_angle := 0.0
var sprite: AnimatedSprite3D
var purple_model: Node3D

var _mario: LibSM64Mario = null


func _apply_interpolation_setting() -> void:
	# Coin motion has its own 30 Hz clock; interpolate only the visual.
	PhysicsInterpolationSetting.apply_to(self, false)
	if is_instance_valid(sprite):
		PhysicsInterpolationSetting.apply_to(sprite, false)
	if is_instance_valid(purple_model):
		PhysicsInterpolationSetting.apply_to(purple_model, false)


func _ready() -> void:
	_apply_interpolation_setting()
	_try_find_mario()

	if purple_coin:
		purple_model = PURPLE_COIN_MODEL.instantiate() as Node3D
		add_child(purple_model)
		PhysicsInterpolationSetting.apply_to(purple_model, false)
		_model_rest = purple_model.transform
		# The imported mesh already has its own height and floor clearance.
		coin_half_height = 0.5
		sprite_offset_y = 0.7
		hitbox_size.y = 1.2
	else:
		sprite = AnimatedSprite3D.new()
		add_child(sprite)
		_setup_sprite()
	if purple_coin:
		add_to_group("purple_coins")
		var save_manager := get_node_or_null("/root/SaveManager")
		if save_manager == null or not save_manager.purple_switch_enabled():
			_set_all_visible(false)
			set_physics_process(false)
	reset_visual_interpolation()
	if moving_coin:
		_init_moving_coin()


func _setup_sprite() -> void:
	if yellow_coin:
		sprite.modulate = sprite_color
	elif red_coin:
		sprite.modulate = sprite_color_2
	elif blue_coin:
		sprite.modulate = sprite_color_3
	else:
		sprite.modulate = sprite_color
	sprite.sprite_frames = sprite_frames_file
	# actor/coin vertices use world dimensions independent of replacement
	# texture resolution: yellow=64, red=70, blue=100 native units high.
	var height := (100.0 if blue_coin else (70.0 if red_coin else 64.0)) / LibSM64.scale_factor
	coin_half_height = height * 0.5
	sprite_offset_y = coin_half_height
	sprite.pixel_size = height / sprite_frames_file.get_frame_texture(animationname, 0).get_height()
	sprite.centered = true
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Coin artwork already contains its lighting; keep it bright while
	# retaining the cutout caster in the directional-light shadow pass.
	sprite.shaded = false
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	sprite.animation = animationname
	sprite.position.y = sprite_offset_y
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	# coin/geo.inc.c repeats each image for two native ticks.
	sprite.stop()

	_sprite_rest = sprite.transform
	PhysicsInterpolationSetting.apply_to(sprite, false)


func reset_visual_interpolation() -> void:
	_visual_previous = global_transform
	_visual_current = global_transform
	if is_instance_valid(sprite):
		sprite.transform = _sprite_rest
	if is_instance_valid(purple_model):
		purple_model.transform = _model_rest * Transform3D(Basis(Vector3.UP, _spin_angle), Vector3.ZERO)


func _process(delta: float) -> void:
	if _used:
		return
	var paused := is_instance_valid(_mario) and _mario.play_mode != LibSM64Mario.PlayMode.NORMAL
	if is_instance_valid(purple_model) and not paused:
		_spin_angle = fposmod(_spin_angle + delta * PURPLE_SPIN_SPEED, TAU)
	if not moving_coin:
		if is_instance_valid(sprite):
			sprite.transform = _sprite_rest
		if is_instance_valid(purple_model):
			purple_model.transform = _model_rest * Transform3D(Basis(Vector3.UP, _spin_angle), Vector3.ZERO)
		return
	if not global_transform.is_equal_approx(_visual_current):
		# Level/spawner repositioning is a teleport, not a motion sample.
		reset_visual_interpolation()
	_render_visual(1.0 if paused else History.fraction(_motion_accumulator, interpolate))


func _render_visual(alpha: float) -> void:
	if is_instance_valid(sprite):
		sprite.global_transform = History.interpolate_pose(_visual_previous, _visual_current, alpha) * _sprite_rest
	if is_instance_valid(purple_model):
		purple_model.global_transform = History.interpolate_pose(_visual_previous, _visual_current, alpha) * _model_rest * Transform3D(Basis(Vector3.UP, _spin_angle), Vector3.ZERO)


func _try_find_mario() -> void:
	if is_instance_valid(_mario):
		return

	if get_tree().current_scene != null:
		_mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario


func _init_moving_coin() -> void:
	reset_physics_interpolation()
	var velocity_scale := 1.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)
	# bhv_spawned_coin_init draws vertical speed, forward speed, then yaw.
	_velocity.y = (SM64RNG.random_float() * 10.0 + 30.0 + spawn_base_velocity + (20.0 if blue_coin else 0.0)) * velocity_scale
	var forward_speed := SM64RNG.random_float() * 10.0 * velocity_scale
	var yaw := float(SM64RNG.random_u16()) * TAU / 65536.0
	_velocity.x = sin(yaw) * forward_speed
	_velocity.z = cos(yaw) * forward_speed
	_spawn_collectible = false


func _physics_process(delta: float) -> void:
	_apply_interpolation_setting()
	if _used:
		return

	_try_find_mario()

	if is_instance_valid(_mario) and _mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return

	_animation_accumulator += delta
	while _animation_accumulator + 0.0000001 >= STEP:
		_animation_accumulator -= STEP
		_animation_state = (_animation_state + 1) % 8
		if is_instance_valid(sprite):
			sprite.frame = (_animation_state / 2) % sprite.sprite_frames.get_frame_count(animationname)

	if moving_coin:
		_process_moving_coin(delta)
		if _velocity.y <= 0.0:
			_spawn_collectible = true

	if not _mario:
		return

	if _spawn_collectible and _mario_in_hitbox():
		_use_coin()


func _mario_in_hitbox() -> bool:
	if not is_instance_valid(_mario) or _mario.id < 0 or (int(_mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) != 0:
		return false
	var pose := _mario._mario_interpolator.mario_state_current
	var at: Vector3 = pose.position + _mario.collision_position_offset if pose != null else _mario.global_position
	var offset := at - global_position
	var mario_height := (100.0 if (int(_mario.action) & LibSM64.ACT_FLAG_SHORT_HITBOX) != 0 else 160.0) / LibSM64.scale_factor
	var radius := hitbox_size.x * 0.5 + 37.0 / LibSM64.scale_factor
	return Vector2(offset.x, offset.z).length() < radius and offset.y >= hitbox_bottom_offset - mario_height and offset.y <= hitbox_bottom_offset + hitbox_size.y


func _process_moving_coin(delta: float) -> void:
	# Never advance through an unavailable space while surfaces initialize.
	if PhysicsSpaceQuery3D.state_for(self) == null:
		return
	if not global_transform.is_equal_approx(_visual_current):
		reset_visual_interpolation()
	_motion_accumulator += delta
	while _motion_accumulator + 0.0000001 >= STEP and not is_queued_for_deletion():
		_motion_accumulator -= STEP
		_visual_previous = global_transform
		_step_moving_coin()
		_visual_current = global_transform


func _drag_component(value: float) -> float:
	var native := value * LibSM64.scale_factor * STEP
	var deceleration := native * native * drag_strength * 0.0001
	native = move_toward(native, 0.0, deceleration)
	if absf(native) < 0.001:
		native = 0.0
	return native / (LibSM64.scale_factor * STEP)


func _step_moving_coin() -> void:
	_velocity.x = _drag_component(_velocity.x)
	_velocity.z = _drag_component(_velocity.z)
	_velocity.y = maxf(-78.0 / (LibSM64.scale_factor * STEP), _velocity.y - gravity * STEP)
	if _velocity.y < 0.0:
		_spawn_collectible = true
	var ray_offset := Vector3(0, sprite_offset_y - coin_half_height + ray_extra_offset - 0.013, 0)
	_recover_floor_overlap(ray_offset)
	var steps := maxi(1, ceili((_velocity * STEP).length() / MAX_STEP))
	var step_delta := STEP / float(steps)
	var floor_contact := false
	_grounded = false
	for i in steps:
		var remaining := step_delta
		# Consume the rest of a tick after impact so contact cannot eat the
		# horizontal displacement of a sliding or bouncing coin.
		for contact in 4:
			var motion := _velocity * remaining
			if motion.length_squared() < 0.00000001:
				break
			var from := global_position + ray_offset
			var query := PhysicsRayQueryParameters3D.create(from, from + motion, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
			var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
			if hit.is_empty():
				global_position += motion
				break
			remaining *= 1.0 - clampf(from.distance_to(hit.position) / motion.length(), 0.0, 1.0)
			var normal: Vector3 = hit.normal
			global_position = hit.position - ray_offset + normal * SKIN
			if normal.y > 0.5 and _velocity.y < 0.0:
				floor_contact = true
				_on_ground_contact(normal)
			elif normal.y < -0.5 and _velocity.y > 0.0:
				_velocity.y = 0.0
			else:
				# Walls change heading without consuming forward momentum.
				var wall_normal := Vector3(normal.x, 0, normal.z).normalized()
				var reflected := Vector3(_velocity.x, 0, _velocity.z).bounce(wall_normal)
				_velocity.x = reflected.x
				_velocity.z = reflected.z

	# Only maintain actual floor contact. A long downward probe used to snap
	# descending coins to the floor half a metre before their landing.
	if not floor_contact and _velocity.y <= 0.0:
		var bottom := global_position + ray_offset
		var query := PhysicsRayQueryParameters3D.create(bottom, bottom + Vector3.DOWN * SKIN * 2.0, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
		var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
		if not hit.is_empty() and hit.normal.y > 0.5:
			global_position.y = hit.position.y - ray_offset.y + SKIN
			_on_ground_contact(hit.normal)

	if _grounded:
		_velocity.x *= ground_friction
		_velocity.z *= ground_friction
		if _floor_normal.y < 0.9:
			var speed := Vector2(_velocity.x, _velocity.z).length()
			var yaw := atan2(_velocity.x, _velocity.z)
			yaw = rotate_toward(yaw, atan2(_floor_normal.x, _floor_normal.z), TAU * 0x400 / 65536.0)
			_velocity.x = sin(yaw) * speed
			_velocity.z = cos(yaw) * speed

	_lifetime += STEP
	if _lifetime + 0.0000001 >= BLINK_START_SEC:
		var blinking_tick := roundi((_lifetime - BLINK_START_SEC) / STEP)
		_set_all_visible((blinking_tick & 1) == 0)
		if _lifetime + 0.0000001 >= DESPAWN_SEC:
			queue_free()


func _recover_floor_overlap(ray_offset: Vector3) -> void:
	# Recover the small collision skin if a floor spawn starts the bottom
	# sweep just beneath a single-sided level triangle.
	var bottom := global_position + ray_offset
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * SKIN, bottom + Vector3.DOWN * SKIN, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	query.hit_back_faces = false
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if hit.is_empty() or hit.normal.y <= 0.5:
		return
	var correction: float = hit.position.y + SKIN - bottom.y
	if correction > 0.00001:
		global_position.y += correction
		# Keep launch/bounce velocity; only move the embedded visual clear.
		if correction > SKIN * 2.0:
			_visual_previous = global_transform
			reset_physics_interpolation()


func _on_ground_contact(normal: Vector3) -> void:
	var rebound := -_velocity.y * bounce_damping
	_floor_normal = normal
	if rebound > 5.0 / (LibSM64.scale_factor * STEP):
		_velocity.y = rebound
		if _bounce_count < 5 and LibSM64Global.mario_texture != null:
			LibSM64.play_sound(drop_sound, global_position, 1.0, get_instance_id())
		_bounce_count += 1
		_grounded = false
	else:
		_velocity.y = 0.0
		_grounded = true


func _set_all_visible(value: bool) -> void:
	visible = value

	if sprite:
		sprite.visible = value
	if purple_model:
		purple_model.visible = value

	if meshwc:
		meshwc.visible = value


func _use_coin() -> void:
	if _used:
		return

	_used = true
	_set_all_visible(false)
	if is_instance_valid(sprite):
		sprite.stop()
	_play_collection_sparkle()

	if _mario:
		if not purple_coin:
			_mario.add_coins(coin_amount)

		# interact_coin adds four healing frames per coin value. Each native
		# frame restores 0x40 health, so four frames restore one 0x100 wedge.
		if not purple_coin:
			LibSM64.mario_heal(_mario._id, coin_amount * 4)
		

		if purple_coin:
			LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COIN)
			purple_collected.emit(self)
		elif yellow_coin:
			LibSM64.play_sound_global(
				LibSM64.SOUND_GENERAL_COIN)
		elif red_coin:
			var index := clampi(CustomGlobals.red_coin_count, 0, RED_COIN_SEMITONES.size() - 1)
			var pitch := pow(2.0, float(RED_COIN_SEMITONES[index]) / 12.0)
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_COLLECT_RED_COIN, pitch)
			CustomGlobals.red_coin_count += 1
		elif blue_coin:
			for i in coin_amount:
				LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_COIN)
				await get_tree().create_timer(0.2).timeout

	_on_used()


func _play_collection_sparkle() -> void:
	SM64ParticleSystem.ensure_for_node(self).emit_coin_pickup(global_position)


func _on_used() -> void:
	pass
