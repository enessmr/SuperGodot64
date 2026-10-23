@icon("res://models/PowerStar_ICON.svg")
class_name PowerStar3D
extends Node3D

@onready var area_3d: Area3D = $Area3D
@onready var particle = get_node_or_null("%Sparkles")

@export var give_radius: float = 0.8
@export var anim: AnimationPlayer

## Uncheck for stars that are already placed in the level
## and should be collectable immediately.
@export var spawn_with_animation: bool = true

@export_category("Star")

## The ID used by LibSM64 when this star is collected.
## Star Select also uses this ID to sort stars from left to right.
@export var star_id: int = 1

## 100-coin and other stars that let Mario stay in the course.
@export var no_exit := false

## Name displayed by Star Select or other UI.
@export var star_name: String = "King Bob-Omb Atop the Mountain"

## Makes this star a display-only star.
## Display stars cannot be collected and do not use spawn/collection behavior.
@export var display_star: bool = false

## Only affects display stars.
## When enabled, the display star continuously rotates.
@export var hover: bool = false

@export_category("Star Spawn")

@export var star_spawn_height_curve: Curve
@export var star_spawn_horizontal_curve: Curve
@export var star_spawn_duration: float = 1.0
@export var star_spawn_offset: float = 3.0
@export var mesh: MeshInstance3D
@export var jumping: bool = false

var _spawned: bool = false
var _external_spawn_motion := false

var _star_spawn_active: bool = false
var _star_spawn_time: float = 0.0

var _star_spawn_old_pos: Vector3 = Vector3.ZERO
var _star_spawn_target_pos: Vector3 = Vector3.ZERO

var _mario: LibSM64Mario = null
var _camera_rig: Node3D = null
var _camera_3d: Camera3D = null
var _camera_star_grab: Marker3D = null

var _is_collected: bool = false
var _star_grab_active: bool = false
var _dance_frame := 0
var _save_prompt_requested := false
var _celebration: MeshInstance3D
var _celebration_home := Vector3.ZERO
var _celebration_yaw := 0.0
var _celebration_diameter := 100.0
var _exit_layer: CanvasLayer
var _exit_fade: ColorRect
var _collection_trail: Node3D
const VisualHistory = preload("res://assets/sm64_visual_interpolator.gd")
@export var interpolate := true
var _celebration_history := VisualHistory.new()

var _spawn_particles: SM64ParticleSystem
var _sparkle_timer: float = 0.0
var _spin_accumulator := 0.0
var _spin_previous := 0.0
var _spin_current := 0.0


func _ready() -> void:
	_spin_current = mesh.rotation.y
	_spin_previous = _spin_current
	# Display stars are completely independent from collectible stars.
	if display_star:
		_setup_display_star()
		return

	area_3d.area_entered.connect(_on_area_3d_area_entered)

	if star_spawn_height_curve == null:
		star_spawn_height_curve = _make_default_height_curve()

	if star_spawn_horizontal_curve == null:
		star_spawn_horizontal_curve = _make_default_horizontal_curve()

	_create_sparkles()
	_find_mactors_and_camera()

	if spawn_with_animation:
		# The mesh is visible in the scene, but the star cannot
		# be collected until the spawn animation activates it.
		mesh.visible = true
		area_3d.monitoring = false
		area_3d.monitorable = false
	else:
		_activate_star()


func _setup_display_star() -> void:
	_spawned = true
	_is_collected = false
	_star_spawn_active = false
	_star_grab_active = false

	mesh.visible = true

	# Display stars can never be collected.
	area_3d.monitoring = false
	area_3d.monitorable = false


func _create_sparkles() -> void:
	_spawn_particles = SM64ParticleSystem.new()
	_spawn_particles.name = "StarSpawnParticles"
	_spawn_particles.register_as_world_system = false
	_spawn_particles.autonomous = true
	_spawn_particles.interpolate = interpolate
	add_child(_spawn_particles)


func _spawn_sparkle(at: Variant = null) -> void:
	if is_instance_valid(_spawn_particles):
		_spawn_particles.emit_sparkle_spawn(at if at is Vector3 else global_position)


func _update_sparkles(delta: float) -> void:
	_sparkle_timer += delta
	while _sparkle_timer + 0.0000001 >= 1.0 / 30.0:
		_sparkle_timer -= 1.0 / 30.0
		_spawn_sparkle()


func _stop_sparkles() -> void:
	if is_instance_valid(_spawn_particles):
		_spawn_particles.clear()


func _physics_process(delta: float) -> void:
	# Display-star behavior.
	#
	# Display stars never enter the collectible-star state machine.
	if display_star:
		if hover:
			mesh.rotation_degrees.y += 180.0 * delta

		return

	# Normal collectible-star behavior.
	if is_instance_valid(_mario) and _mario.play_mode != LibSM64Mario.PlayMode.NORMAL and not _star_spawn_active:
		return
	if _star_spawn_active:
		return

	if not _spawned:
		return

	if not _external_spawn_motion:
		_spin_accumulator += delta
		while _spin_accumulator + 0.0000001 >= 1.0 / 30.0:
			_spin_accumulator -= 1.0 / 30.0
			_spin_previous = _spin_current
			_spin_current += TAU * 0x800 / 65536.0
		mesh.rotation.y = _spin_current

	if not _is_collected:
		if not is_instance_valid(_mario):
			_find_mactors_and_camera()

		if is_instance_valid(_mario):
			if _mario_in_hitbox(_mario):
				_try_collect(_mario)


func _mario_in_hitbox(player: LibSM64Mario) -> bool:
	var pose := player._mario_interpolator.mario_state_current
	var at: Vector3 = pose.position + player.collision_position_offset if pose != null else player.global_position
	var offset := at - global_position
	var height := 100.0 if (int(player.action) & LibSM64.ACT_FLAG_SHORT_HITBOX) != 0 else 160.0
	return Vector2(offset.x, offset.z).length() < give_radius + 37.0 / LibSM64.scale_factor and offset.y >= -height / LibSM64.scale_factor and offset.y <= 50.0 / LibSM64.scale_factor


func _find_mactors_and_camera() -> void:
	if not is_instance_valid(_mario):
		_mario = get_tree().current_scene.find_child(
			"LibSM64Mario",
			true,
			false
		) as LibSM64Mario

	if not is_instance_valid(_camera_rig):
		_camera_rig = get_tree().current_scene.find_child(
			"CameraRig",
			true,
			false
		) as Node3D

	if is_instance_valid(_camera_rig) and not is_instance_valid(_camera_3d):
		_camera_3d = _camera_rig.find_child(
			"Camera3D",
			true,
			false
		) as Camera3D

	if not is_instance_valid(_camera_star_grab):
		_camera_star_grab = get_tree().current_scene.find_child(
			"Camera_StarGrab",
			true,
			false
		) as Marker3D


func play_star_spawn_animation(spawn_pos: Variant = null, origin: Variant = null) -> void:
	if display_star or _star_spawn_active:
		return
	_find_mactors_and_camera()
	if spawn_pos is Vector3:
		global_position = spawn_pos
	var motion := preload("res://assets/coordinate_star_spawn.gd").new()
	add_child(motion)
	motion.start(self,origin)


func _activate_star() -> void:
	# Display stars don't use the collectible activation system.
	if display_star:
		return

	_spawned = true
	mesh.visible = true

	area_3d.set_deferred("monitoring", true)
	area_3d.set_deferred("monitorable", true)


func _try_collect(mario: LibSM64Mario) -> void:
	if display_star or not _spawned or _star_spawn_active or _is_collected:
		return
	if not is_instance_valid(mario) or mario.id < 0 or mario.is_collecting_star():
		return
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL or (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) != 0:
		return
	var coin_score := mario.get_save_coin_count()
	if not mario.collect_star(no_exit, CustomGlobals.course_number, star_id):
		return
	_is_collected = true
	_star_grab_active = true
	_mario = mario
	_mario._get_power_star(star_id, coin_score)
	area_3d.set_deferred("monitoring", false)
	area_3d.set_deferred("monitorable", false)
	mesh.visible = false
	_stop_sparkles()
	# Connect after CameraRig so its native dance view advances on the same tick.
	_collection_trail = preload("res://assets/star_sparkle_trail.gd").new()
	_collection_trail._mario = _mario
	_collection_trail.interpolate = interpolate
	add_child(_collection_trail)
	_mario.simulation_tick_completed.connect(_on_collection_tick)


func _on_collection_tick() -> void:
	if not _star_grab_active or not is_instance_valid(_mario):
		return
	_collection_trail.advance_tick()
	var frame := LibSM64.mario_get_star_dance_frame(_mario.id)
	if frame < 1:
		# Falling after a grab uses the original air/water landing actions.
		if no_exit and _dance_frame >= 80:
			_finish_collection()
		return
	_dance_frame = frame
	_update_celebration(frame)
	if no_exit and frame >= 80 and not _save_prompt_requested:
		_save_prompt_requested = true
		CustomGlobals.show_star_save_prompt(_mario, func(option: int) -> void:
			if option < 2:
				SaveManager.commit_pending_save()
			if option == 1:
				get_tree().change_scene_to_file.call_deferred(CustomGlobals.TITLE_SCENE)
			# Continue retains progress in RAM and lets the native dance
			# finish its return action, including the underwater return pose.
			_save_prompt_requested = false
		)
	if not no_exit and frame >= 80:
		_update_exit_fade(frame)
		if frame >= 112:
			_finish_collection()


func _update_celebration(frame: int) -> void:
	_celebration_history.begin_tick()
	# behaviors/celebration_star.inc.c: 41 orbit ticks, then face the camera.
	if frame == 1:
		_celebration = MeshInstance3D.new()
		_celebration.mesh = mesh.mesh
		_celebration.basis = mesh.basis
		add_child(_celebration)
		_celebration_home = _mario._mario_interpolator.mario_state_current.position
		_celebration_home.y += 30.0 / LibSM64.scale_factor
		_celebration_yaw = _mario._mario_interpolator.mario_state_current.face_angle + PI
	if not is_instance_valid(_celebration):
		return
	if frame <= 41:
		var radius := _celebration_diameter * 0.5 / LibSM64.scale_factor
		_celebration.global_position = _celebration_home + Vector3(
			-cos(_celebration_yaw) * radius, frame * 5.0 / LibSM64.scale_factor,
			sin(_celebration_yaw) * radius)
		_celebration_yaw += TAU / 8.0
		_celebration.rotate_y(TAU / 16.0)
		_celebration.scale = mesh.scale * 0.4
		_celebration_diameter += 1.0 if frame <= 35 else -20.0
		if frame <= 35:
			_collection_trail.emit_at(_celebration.global_position)
	elif frame <= 51:
		_celebration.scale = mesh.scale * float(frame - 42) / 10.0
		_celebration.rotate_y(TAU / 16.0)
	else:
		var camera := get_viewport().get_camera_3d()
		if is_instance_valid(camera):
			var toward_camera := camera.global_position - _celebration.global_position
			toward_camera.y = 0.0
			if toward_camera.length_squared() > 0.0001:
				# The imported star's eyes face local -Y, rotated to +Z by its authored tilt.
				var yaw := atan2(toward_camera.x, toward_camera.z)
				_celebration.global_basis = (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PI / 2.0)).scaled(mesh.scale)
		if frame >= 101:
			_celebration.visible = false
	if frame == 1:
		_celebration_history.add_visual(_celebration)
	_celebration_history.end_tick()


func _process(_delta: float) -> void:
	if not display_star and _spawned and not _external_spawn_motion and not _is_collected:
		mesh.rotation.y = lerpf(_spin_previous, _spin_current, VisualHistory.fraction(_spin_accumulator, interpolate))
	if not is_instance_valid(_mario):
		return
	var fraction := VisualHistory.fraction(_mario._physics_time_since_last_tick, interpolate)
	if _mario.play_mode == LibSM64Mario.PlayMode.PAUSED:
		fraction = 1.0
	_celebration_history.render(fraction)
	if is_instance_valid(_exit_fade):
		var tick := lerpf(maxi(_dance_frame - 1, 80), _dance_frame, fraction)
		_exit_fade.color.a = clampf((tick - 80.0) / 32.0, 0.0, 1.0)
		_exit_fade.material.set_shader_parameter("progress", clampf((tick - 80.0) / 31.0, 0.0, 1.0))


func _update_exit_fade(frame: int) -> void:
	if _exit_layer == null:
		_exit_layer = CanvasLayer.new()
		_exit_layer.layer = 100
		add_child(_exit_layer)
		_exit_fade = ColorRect.new()
		_exit_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_exit_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var wipe := ShaderMaterial.new()
		wipe.shader = preload("res://assets/star_exit_wipe.gdshader")
		# Load the original IA mask, including its transparent Mario silhouette.
		wipe.set_shader_parameter("mario_mask", preload(
			"res://assets/textures/segment2/segment2.10458.ia8.png"))
		_exit_fade.material = wipe
		_exit_layer.add_child(_exit_fade)
	_exit_fade.color = Color(0, 0, 0, clampf(float(frame - 80) / 32.0, 0.0, 1.0))
	_exit_fade.material.set_shader_parameter("progress", clampf(float(frame - 80) / 31.0, 0.0, 1.0))


func _finish_collection() -> void:
	_star_grab_active = false
	_mario.simulation_tick_completed.disconnect(_on_collection_tick)
	_mario._collecting_star = false
	if no_exit:
		var music := get_tree().get_first_node_in_group("level_globals") as LevelGlobals
		if is_instance_valid(music):
			music.play_musik(_mario.flags)
		queue_free()
		return
	var course := get_tree().current_scene
	CustomGlobals.pending_reveal = {"shape": "star", "ticks": 16, "color": Color.BLACK}
	if CustomGlobals.course_number == 22 or course.scene_file_path == "res://assets/vcutm.tscn":
		var target := "res://assets/peach_castle.tscn"
		CustomGlobals.pending_course_exit = {
			"scene": target, "secret": true, "success": true, "lives": _mario.lives,
			"native_action": LibSM64.ACT_SPECIAL_EXIT_AIRBORNE,
			"marker": "VCUTMSuccess", "use_entry_pose": false,
		}
		get_tree().change_scene_to_file.call_deferred(target)
		return
	if course.has_method("return_after_star"):
		course.return_after_star.call_deferred()
		return
	var target := CustomGlobals.course_return_scene
	if target.is_empty():
		target = "res://assets/castle_interior.tscn"
	CustomGlobals.pending_course_exit = {
		"scene": target, "secret": true, "success": true, "lives": _mario.lives,
		"falling_exit": CustomGlobals.star_exit_falls_straight(CustomGlobals.course_number)
			or course.scene_file_path == "res://assets/vcutm.tscn",
		"marker": "", "use_entry_pose": true, "pose": CustomGlobals.course_return_pose,
	}
	get_tree().change_scene_to_file.call_deferred(target)


func _on_area_3d_area_entered(area: Area3D) -> void:
	# Display stars never participate in collision collection.
	if display_star:
		return

	if not _spawned or _star_spawn_active:
		return

	var mario: LibSM64Mario = area.get_parent() as LibSM64Mario

	if is_instance_valid(mario):
		_try_collect(mario)


func _make_default_height_curve() -> Curve:
	var curve: Curve = Curve.new()

	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.25, 0.15))
	curve.add_point(Vector2(0.5, 0.65))
	curve.add_point(Vector2(0.75, 0.9))
	curve.add_point(Vector2(1.0, 1.0))

	return curve


func _make_default_horizontal_curve() -> Curve:
	var curve: Curve = Curve.new()

	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.5, 0.35))
	curve.add_point(Vector2(1.0, 1.0))

	return curve
