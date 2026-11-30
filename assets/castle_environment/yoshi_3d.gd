class_name Yoshi3D
extends "res://assets/bob_objects/actor.gd"
## Yoshi's meshes, bones, and editable animation tracks live in
## models/yoshi3d_model.tscn. The JSON supplies clip lengths for gameplay.

const CLIP_NAMES := ["Idle", "Walk", "Jump", "Flutter", "Fall", "FallStatic"]
const MESH_NAMES := ["Torso", "Neck", "Head", "LowerJaw", "LeftUpperArm", "LeftForearm", "LeftHand", "RightUpperArm", "RightForearm", "RightHand", "LeftThigh", "LeftShin", "LeftFoot", "Tail", "RightThigh", "RightShin", "RightFoot"]
const NPC_COLLISION = preload("res://assets/npc_collision.gd")
const FLUTTER_SFX: AudioStream = preload("res://assets/audio/rideable_yoshi/flutter.mp3")
const FLUTTER_SHORT_SFX: AudioStream = preload("res://assets/audio/rideable_yoshi/flutter-short.mp3")
const HIT_SFX: AudioStream = preload("res://assets/audio/rideable_yoshi/yoshi_hit.mp3")
const WATER_DEATH_SFX: AudioStream = preload("res://assets/audio/rideable_yoshi/mk64_yoshi_water_death.wav")
const RIDER_POSE_BASE := 0x700

@export_range(0, 5, 1) var animation_index := 0
@export var autoplay := true
@export var animation_speed := 1.0
@export_group("Riding")
@export var ride_interaction_enabled := true
@export var debug_ride_without_unlock := true
@export_range(0.0, 2.0, 0.05) var rider_height := 0.25
@export_range(0.0, 1.0, 0.05) var rider_back_offset := 0.4
@export var managed_by_npc := false
@export_range(1.0, 20.0, 0.1) var ride_run_speed := 14.4
@export_range(1.0, 20.0, 0.1) var ride_jump_speed := 15.0
@export_group("Gravity")
@export_range(1.0, 80.0, 0.5) var gravity := 36.0
@export_range(1.0, 50.0, 0.5) var terminal_fall_speed := 24.0
@export_group("Side Flip")
@export_range(0.3, 1.0, 0.05) var side_flip_duration := 0.6
@export_range(0.5, 2.0, 0.05) var side_flip_pivot_height := 1.1
@export_group("Flutter")
@export var flutter_enabled := true
@export_range(1, 60, 1) var flutter_duration_ticks := 20
@export_range(0.0, 10.0, 0.1) var flutter_lift_per_tick := 5.0
@export_group("Water Allergy")
@export var water_allergy_enabled := true
@export var water_damage := 10
@export_range(1, 99, 1) var max_hp := 3
@export var egg_scene: PackedScene
@export var respawn_enabled := true
@export var water_hurt_sound_id := LibSM64.SOUND_GENERAL_YOSHI_TALK
@export_group("Walk Animation")
@export_range(1.0, 20.0, 0.1) var walk_reference_speed := 4.8
@export_range(0.1, 5.0, 0.1) var walk_animation_speed_scale := 1.0
signal mounted_changed(is_mounted: bool)
signal water_allergy_triggered(damage: int)
signal yoshi_died
var animation_frame := 0.0
var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var mario: LibSM64Mario
var mounted := false
var _last_dismount := false
var _mount_grace_ticks := 0
var _last_rider_health := -1
var hatch_mount_delay := 0.0
var _ride_collider: StaticBody3D
var _ride_collider_layer := 0
var _autoplay_before_mount := false
var _airborne_ticks := 0
var _flutter_ticks := 0
var _flutter_cooldown_ticks := 10
var _flutter_active := false
var _side_flip_active := false
var _side_flip_time := 0.0
var _last_walk_step_frame := -1.0
var _model: Node3D
var _model_rest_transform := Transform3D.IDENTITY
var vertical_velocity := 0.0
var grounded := false
var _falling_unmounted := false
var _ground_animation_index := 0
var current_hp := 0

func _ready() -> void:
	process_priority = 100
	asset_folder = "res://assets/castle_environment/"
	actor_name = "yoshi"
	data = JSON.parse_string(FileAccess.get_file_as_string(asset_folder + "yoshi.json"))
	var model := get_node_or_null("Model") as Node3D
	if model == null:
		model = preload("res://models/yoshi3d_model.tscn").instantiate()
		model.name = "Model"
		add_child(model)
	_model = model
	_model_rest_transform = model.transform
	skeleton = model.get_node("Skeleton3D") as Skeleton3D
	animation_player = model.get_node("AnimationPlayer") as AnimationPlayer
	_ride_collider = get_node_or_null("RideCollider") as StaticBody3D
	if _ride_collider != null:
		_ride_collider_layer = _ride_collider.collision_layer
	for mesh_name in MESH_NAMES:
		var mesh_instance := model.find_child(mesh_name, true, false) as MeshInstance3D
		if mesh_instance != null:
			mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			meshes.append(mesh_instance)
	pose_animation(animation_index, animation_frame)
	if autoplay:
		animation_player.play(CLIP_NAMES[animation_index])
		animation_player.speed_scale = animation_speed
	current_hp = max_hp

func _process(delta: float) -> void:
	if mounted:
		if not is_instance_valid(mario) or mario.id < 0:
			dismount()
			return
		if mario.is_collecting_star():
			dismount()
			return
		global_position = mario.global_position - mario.collision_position_offset
		rotation.y = mario.face_angle - PI * 0.5
		var pose := mario._mario_interpolator.mario_state_current
		var next_clip := 0
		if pose != null and (int(pose.action) & LibSM64.ACT_FLAG_AIR) != 0:
			if _flutter_active:
				next_clip = 3
			elif animation_index == 5 or (animation_index == 4 and animation_frame >= float(data.animations[4].frames) - 1.0):
				next_clip = 5
			elif pose.velocity.y < -6.3:
				next_clip = 4
			else:
				next_clip = 2
		elif pose != null and Vector2(pose.velocity.x, pose.velocity.z).length() > 0.25:
			next_clip = 1
		if animation_index != next_clip:
			animation_index = next_clip
			animation_frame = 0.0
			_last_walk_step_frame = -1.0
		var speed_scale := 1.0
		if next_clip == 1 and pose != null:
			var h_speed := Vector2(pose.velocity.x, pose.velocity.z).length()
			if walk_reference_speed > .0:
				speed_scale = clampf((h_speed / walk_reference_speed) * walk_animation_speed_scale, 0.25, 3.5)
		animation_frame += delta * 30.0 * animation_speed * speed_scale
		pose_animation(animation_index, animation_frame)
		if next_clip == 1:
			var prev_step := int(_last_walk_step_frame / 14.5) if _last_walk_step_frame >= 0.0 else -1
			var curr_step := int(animation_frame / 14.5)
			if prev_step != curr_step and prev_step != -1:
				sound(LibSM64.SOUND_GENERAL_YOSHI_WALK)
			_last_walk_step_frame = animation_frame
		else:
			_last_walk_step_frame = -1.0
		if _side_flip_active:
			_side_flip_time = minf(_side_flip_time + delta, side_flip_duration)
		_apply_rider_transform()
		return
	if autoplay:
		var clip_name: String = CLIP_NAMES[clampi(animation_index, 0, CLIP_NAMES.size() - 1)]
		if animation_player.current_animation != clip_name:
			animation_player.play(clip_name)
		var current_speed_scale := animation_speed
		if animation_index == 1:
			current_speed_scale *= walk_animation_speed_scale
		animation_player.speed_scale = current_speed_scale
		animation_frame = animation_player.current_animation_position * 30.0
		if animation_index == 1:
			var prev_step := int(_last_walk_step_frame / 14.5) if _last_walk_step_frame >= 0.0 else -1
			var curr_step := int(animation_frame / 14.5)
			if prev_step != curr_step and prev_step != -1:
				sound(LibSM64.SOUND_GENERAL_YOSHI_WALK)
			_last_walk_step_frame = animation_frame
		else:
			_last_walk_step_frame = -1.0

func _physics_process(delta: float) -> void:
	hatch_mount_delay = maxf(hatch_mount_delay - delta, 0.0)
	if not is_instance_valid(mario):
		var scene := get_tree().current_scene
		if scene != null:
			mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if mounted and is_instance_valid(mario):
		if _last_rider_health >= 0 and mario.health < _last_rider_health:
			YoshiModAudio.play_at(self, HIT_SFX)
		_last_rider_health = mario.health
	if not mounted and not managed_by_npc:
		if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
			return
		step_unmounted_gravity(delta)
		if autoplay:
			if not grounded and not _falling_unmounted:
				_ground_animation_index = animation_index
				animation_index = 5
			elif grounded and _falling_unmounted:
				animation_index = _ground_animation_index
				animation_frame = 0.0
		_falling_unmounted = not grounded
	if not mounted and is_instance_valid(mario):
		# Like the source mod, landing on Yoshi mounts him without an extra button.
		if can_mount() and (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 and mario.velocity.y < 0.0:
			var feet := mario.global_position - mario.collision_position_offset
			var offset := feet - global_position
			if Vector2(offset.x, offset.z).length() < 0.85 and offset.y > 1.2 and offset.y < 2.3:
				mount()
		if not managed_by_npc and not mounted:
			NPC_COLLISION.push_mario(mario, global_position, 1.1, 2.4)

func _trigger_water_allergy() -> void:
	if not water_allergy_enabled:
		return
	vertical_velocity = 0.0
	grounded = false
	water_allergy_triggered.emit(water_damage)
	current_hp -= water_damage
	if current_hp <= 0:
		YoshiModAudio.play_at(self, WATER_DEATH_SFX)
		_handle_water_death()
	else:
		YoshiModAudio.play_at(self, HIT_SFX)

func _handle_water_death() -> void:
	yoshi_died.emit()
	var atoms := YoshiAtomAscension.new()
	var host: Node = get_tree().current_scene
	if host == null:
		host = get_parent()
	host.add_child(atoms)
	atoms.global_position = global_position
	atoms.start(meshes)
	if mounted:
		dismount()
	if respawn_enabled and egg_scene != null:
		var egg := egg_scene.instantiate()
		egg.transform = get_parent().global_transform.affine_inverse() * global_transform
		get_parent().add_child(egg)
	if managed_by_npc:
		get_parent().queue_free()
	else:
		queue_free()

func _apply_rider_transform() -> void:
	var angle := TAU * smoothstep(0.0, side_flip_duration, _side_flip_time) if _side_flip_active else 0.0
	var local_roll := Basis(Vector3.BACK, angle)
	var local_pivot := Vector3.UP * side_flip_pivot_height
	_model.transform = Transform3D(local_roll, local_pivot - local_roll * local_pivot) * _model_rest_transform
	if is_instance_valid(mario._mesh_instance):
		var forward := Vector3(-cos(mario.face_angle), 0.0, sin(mario.face_angle))
		var seat := Vector3.UP * rider_height - forward * rider_back_offset
		var roll := Basis(forward, angle)
		var pivot := global_position + local_pivot
		# Native Mario vertices already contain their world position. Rotate both
		# characters around the same pivot without moving their physics bodies.
		mario._mesh_instance.global_transform = Transform3D(roll, pivot + roll * (seat - pivot))

func _rider_pose_index() -> int:
	if _flutter_active:
		return 3
	var state = mario._mario_interpolator.mario_state_current
	if state != null and (int(state.action) & LibSM64.ACT_FLAG_AIR) != 0:
		return 2 if state.velocity.y > 0.0 else 4
	return 1 if mario.forward_velocity > 0.25 else 0

func _native_rider_poses_available() -> bool:
	# The bundled Linux and Android libsm64 builds carry the five custom poses.
	return OS.get_name() == "Linux" or OS.get_name() == "Android"

func _exit_tree() -> void:
	dismount()

func _seek_clip(index: int, frame: float) -> void:
	var clip := clampi(index, 0, CLIP_NAMES.size() - 1)
	var clip_name: String = CLIP_NAMES[clip]
	var clip_data: Dictionary = data.animations[clip]
	var sampled_frame := fposmod(frame, float(clip_data.frames)) if bool(clip_data.get("loop", true)) else clampf(frame, 0.0, float(clip_data.frames) - 1.0)
	if animation_player.assigned_animation != clip_name:
		animation_player.assigned_animation = clip_name
	animation_player.seek(sampled_frame / 30.0, true)
	animation_player.pause()

func pose_animation(index: int, frame: float) -> void:
	_seek_clip(index, frame)

func pose_animation_between(previous_index: int, previous_frame: float, index: int, frame: float, alpha: float) -> void:
	var sampled_frame := lerpf(previous_frame if previous_index == index else frame, frame, alpha)
	_seek_clip(index, sampled_frame)

func pose(frame: float) -> void:
	pose_animation(animation_index, frame)

func pose_between(previous_frame: float, current_frame: float, alpha: float) -> void:
	pose_animation(animation_index, lerpf(previous_frame, current_frame, alpha))

func play_animation(index: int, start_frame := 0.0) -> void:
	animation_index = clampi(index, 0, CLIP_NAMES.size() - 1)
	animation_frame = start_frame
	pose_animation(animation_index, animation_frame)
	if autoplay:
		animation_player.play(CLIP_NAMES[animation_index])
		animation_player.speed_scale = animation_speed

func sound(sound_id: int, pitch: float = 1.0) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(sound_id, global_position, pitch, get_instance_id())

func step_unmounted_gravity(delta: float, motion_root: Node3D = null) -> bool:
	var body: Node3D = self if motion_root == null else motion_root
	if mounted or PhysicsSpaceQuery3D.state_for(body) == null:
		return grounded
	var previous := body.global_position
	vertical_velocity = maxf(vertical_velocity - gravity * delta, -terminal_fall_speed)
	var next := previous + Vector3.UP * vertical_velocity * delta
	grounded = false
	var query: PhysicsRayQueryParameters3D
	if vertical_velocity <= 0.0:
		query = PhysicsRayQueryParameters3D.create(previous + Vector3.UP * 0.1, next - Vector3.UP * 0.05, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	else:
		query = PhysicsRayQueryParameters3D.create(previous + Vector3.UP * 2.6, next + Vector3.UP * 2.6, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	if is_instance_valid(_ride_collider):
		query.exclude = [_ride_collider.get_rid()]
	var hit := PhysicsSpaceQuery3D.intersect_ray(body, query)
	if not hit.is_empty():
		if vertical_velocity <= 0.0 and hit.normal.y > 0.1:
			next.y = hit.position.y
			vertical_velocity = 0.0
			grounded = true
		elif vertical_velocity > 0.0 and hit.normal.y < -0.1:
			next.y = hit.position.y - 2.6
			vertical_velocity = 0.0
	body.global_position = next
	return grounded

func can_mount() -> bool:
	if hatch_mount_delay > 0.0 or not ride_interaction_enabled or mounted or not is_instance_valid(mario) or mario.id < 0:
		return false
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL or mario.is_collecting_star() or is_instance_valid(mario.external_motion_controller):
		return false
	if managed_by_npc and int(get_parent().get("state")) > 1:
		return false
	return debug_ride_without_unlock or SaveManager.yoshi_ride_requirements_met()

func _input(event: InputEvent) -> void:
	if not can_mount() or event.is_echo():
		return
	if not (event.is_action_pressed(mario.mario_inputs_button_a) or event.is_action_pressed(mario.mario_inputs_button_b)):
		return
	var feet := mario.global_position - mario.collision_position_offset
	var offset := global_position - feet
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	if Vector2(offset.x, offset.z).length() >= 1.97 or offset.y <= -1.5 or offset.y >= 1.6:
		return
	if forward.dot(Vector3(offset.x, 0, offset.z)) < 0 or (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0:
		return
	if mount():
		get_viewport().set_input_as_handled()

func mount() -> bool:
	if not can_mount():
		return false
	mounted = true
	_last_rider_health = mario.health
	_autoplay_before_mount = autoplay
	autoplay = false
	_mount_grace_ticks = 1
	_airborne_ticks = 0
	_flutter_ticks = 0
	_flutter_cooldown_ticks = 10
	_flutter_active = false
	_side_flip_active = false
	_side_flip_time = 0.0
	vertical_velocity = 0.0
	grounded = false
	_falling_unmounted = false
	_last_dismount = Input.is_action_pressed(mario.mario_inputs_button_z)
	mario.external_motion_controller = self
	if _native_rider_poses_available():
		LibSM64.call("set_mario_animation", mario.id, RIDER_POSE_BASE)
	global_position = mario.global_position - mario.collision_position_offset
	rotation.y = mario.face_angle - PI * 0.5
	if _ride_collider != null:
		_ride_collider.collision_layer = 0
	mario.reset_interpolation()
	sound(LibSM64.SOUND_GENERAL_YOSHI_TALK)
	mounted_changed.emit(true)
	return true

func dismount() -> void:
	if not mounted:
		return
	mounted = false
	_last_rider_health = -1
	_mount_grace_ticks = 0
	_airborne_ticks = 0
	_flutter_ticks = 0
	_flutter_active = false
	_side_flip_active = false
	_side_flip_time = 0.0
	if is_instance_valid(_model):
		_model.transform = _model_rest_transform
	autoplay = _autoplay_before_mount
	animation_index = 0
	animation_frame = 0.0
	if is_instance_valid(animation_player):
		pose_animation(0, 0.0)
		if autoplay:
			animation_player.play("Idle")
	if _ride_collider != null:
		_ride_collider.collision_layer = _ride_collider_layer
	if is_instance_valid(mario):
		vertical_velocity = mario.velocity.y
		grounded = false
		if mario.id >= 0 and _native_rider_poses_available():
			LibSM64.call("set_mario_animation", mario.id, -1)
		if mario.external_motion_controller == self:
			mario.external_motion_controller = null
		if is_instance_valid(mario._mesh_instance):
			mario._mesh_instance.global_transform = Transform3D.IDENTITY
	sound(LibSM64.SOUND_GENERAL_YOSHI_TALK, 0.95)
	mounted_changed.emit(false)

func tick_mario(inputs: LibSM64MarioInputs) -> Array:
	var dismount_pressed: bool = inputs.button_z and not _last_dismount
	_last_dismount = inputs.button_z
	if dismount_pressed:
		dismount()
		inputs.button_z = false
		mario.action = LibSM64.ACT_TRIPLE_JUMP
	elif _mount_grace_ticks > 0:
		_mount_grace_ticks -= 1
		inputs.button_a = false
		inputs.button_b = false
	if mounted:
		inputs.button_b = false
		if _native_rider_poses_available():
			LibSM64.call("set_mario_animation", mario.id, RIDER_POSE_BASE + _rider_pose_index())
	var previous_action := int(mario.action)
	var was_airborne := (previous_action & LibSM64.ACT_FLAG_AIR) != 0
	# Let the native turnaround decelerate and finish, preserving its A-button
	# side flip window instead of applying run acceleration during the skid.
	if mounted and int(mario.action) == LibSM64.ACT_WALKING and inputs.stick.length() > 0.375:
		mario.forward_velocity = minf(ride_run_speed, mario.forward_velocity + 0.33)
	var output: Array = LibSM64.mario_tick(mario.id, inputs)
	if not mounted:
		return output
	var state = output[0]
	# Trigger only on Mario's non-swimming -> swimming action transition.
	if water_allergy_enabled and (previous_action & LibSM64.ACT_FLAG_SWIMMING) == 0 and (int(state.action) & LibSM64.ACT_FLAG_SWIMMING) != 0:
		_trigger_water_allergy()
		if not mounted:
			return output
	var airborne := (int(state.action) & LibSM64.ACT_FLAG_AIR) != 0
	var side_flipping := int(state.action) == LibSM64.ACT_SIDE_FLIP
	if side_flipping != _side_flip_active:
		_side_flip_time = 0.0
		_side_flip_active = side_flipping
	if airborne and not was_airborne and inputs.button_a:
		var jump_velocity: Vector3 = state.velocity
		jump_velocity.y = maxf(jump_velocity.y, ride_jump_speed)
		mario.velocity = jump_velocity
		state.velocity = jump_velocity
	elif was_airborne and not airborne:
		sound(LibSM64.SOUND_ACTION_TERRAIN_LANDING)
	if not flutter_enabled:
		return output
	if not airborne:
		if _flutter_active:
			YoshiModAudio.play_at(self, FLUTTER_SFX)
		_airborne_ticks = 0
		_flutter_ticks = 0
		_flutter_cooldown_ticks = 10
		_flutter_active = false
		return output
	_airborne_ticks += 1
	_flutter_cooldown_ticks -= 1
	# Finish the roll before starting a held-A flutter.
	if _side_flip_active and _side_flip_time < side_flip_duration:
		return output
	# The source mod starts flutter after takeoff and only while A is held.
	if inputs.button_a and _airborne_ticks > 1 and _flutter_cooldown_ticks <= 0 and _flutter_ticks < flutter_duration_ticks:
		var velocity: Vector3 = state.velocity
		if not _flutter_active:
			velocity.y = clampf(velocity.y, -10.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time), 0.0)
			_flutter_active = true
		velocity.y += flutter_lift_per_tick / (LibSM64.scale_factor * LibSM64.tick_delta_time)
		mario.velocity = velocity
		state.velocity = velocity
		_flutter_ticks += 1
		if (_flutter_ticks % 6) == 1:
			YoshiModAudio.play_at(self, FLUTTER_SHORT_SFX)
	elif _flutter_active:
		_flutter_active = false
		_flutter_cooldown_ticks = 15
		_flutter_ticks = 0
		YoshiModAudio.play_at(self, FLUTTER_SFX)
	return output
