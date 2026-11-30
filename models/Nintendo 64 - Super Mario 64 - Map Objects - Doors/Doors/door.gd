@tool
extends Node3D
class_name SM64Door3D

const FULL_GAME_MESSAGE := "You will need to wait for the full game to unlock this door."

const DoorAnimationData = preload("res://assets/door_animation_data.gd")

@export var interpolate := true

@export_category("Normal Doors")
@export var cabinet_door: bool = false:
	set(value):
		cabinet_door = value
		_refresh_if_ready()
@export var castle_door: bool = true:
	set(value):
		castle_door = value
		_refresh_if_ready()
@export var metal_door: bool = false:
	set(value):
		metal_door = value
		_refresh_if_ready()
@export var spooky_door: bool = false:
	set(value):
		spooky_door = value
		_refresh_if_ready()
@export var H_M_C_door: bool = false:
	set(value):
		H_M_C_door = value
		_refresh_if_ready()
@export var wood_door: bool = false:
	set(value):
		wood_door = value
		_refresh_if_ready()

@export_category("Special Doors")
@export var castle_star_door: bool = false:
	set(value):
		castle_star_door = value
		_refresh_if_ready()

@export_category("Double Doors")
@export var double_locked_door: bool = false:
	set(value):
		double_locked_door = value
		_refresh_if_ready()
@export var double_star_door: bool = false:
	set(value):
		double_star_door = value
		_refresh_if_ready()


func _ready() -> void:
	_update_door_visibility()
	if not Engine.is_editor_hint():
		_queue_setup()


func _update_door_visibility() -> void:
	# Normal doors
	_set_visibility("Parent to All Rotations/Cabinet Doors", cabinet_door)
	_set_visibility("Parent to All Rotations/Cabinet Doors/Node0_trans/Node1_scale/Node2_part/Node5_LOD", false)
	_set_visibility("Parent to All Rotations/Castle Doors", castle_door)
	_set_visibility("Parent to All Rotations/Metal Doors", metal_door)
	_set_visibility("Parent to All Rotations/Spooky Door", spooky_door)
	_set_visibility("Parent to All Rotations/HMC Door", H_M_C_door)
	_set_visibility("Parent to All Rotations/Wood Door", wood_door)

	# Special doors
	_set_visibility("Parent to All Rotations/Castle Star Doors", castle_star_door)

	# Double doors
	_set_visibility("Parent To All Rotations (Double Doors)/Locked Door", double_locked_door)
	_set_visibility("Parent To All Rotations (Double Doors)/Star Door (yes, this is one part)", double_star_door)

	# Hide the normal rotation parent if all normal doors are disabled
	var any_normal_door := (
		cabinet_door
		or castle_door
		or metal_door
		or spooky_door
		or H_M_C_door
		or wood_door
		or castle_star_door
	)

	var rotation_parent := get_node_or_null("Parent to All Rotations") as Node3D

	if rotation_parent:
		rotation_parent.visible = any_normal_door

	# Hide the double-door container if no double door is selected
	var any_double_door := (
		double_locked_door
		or double_star_door
	)

	var double_rotation_parent := get_node_or_null("Parent To All Rotations (Double Doors)") as Node3D

	if double_rotation_parent:
		double_rotation_parent.visible = any_double_door


func _set_visibility(node_path: String, enabled: bool) -> void:
	var node := get_node_or_null(node_path) as Node3D

	if node:
		node.visible = enabled


@export_category("Interaction")
@export var interaction_enabled := true
@export var full_game_required := true
@export var required_stars := 0
@export var requires_key := false
@export_enum("Basement:1", "Upstairs:2") var key_id := 1
@export_file("*.tscn") var destination_scene := ""
## Which side of this door an arriving player should stand on; zero uses the scene spawn.
@export_range(-1, 1, 1) var arrival_side := 0
signal opened
signal closed
signal locked
signal warp_started
signal sound_played(sound_id: int, tick: int)

var _mario: LibSM64Mario
var _handler: LibSM64SurfaceObjectsHandler
var _collision: MeshInstance3D
var _bounds := AABB()
var _meshes: Dictionary = {}
var _selected_model: Node3D
var _model_rest_transform := Transform3D.IDENTITY
var _model_bounds := AABB()
var _panel_bounds: Dictionary = {}
var _hinge_pivot := Vector3.ZERO
var _frame := -1
var _cooldown := 0.0
var _side := 1.0
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _aligned_yaw := 0.0
var _through := Vector3.ZERO
var _warp_started := false
var _arriving := false
var _door_text_shown := false
var _locked_dialog: CanvasLayer
var _warp_overlay: ColorRect
var _accumulator := 0.0
var _setup_pending := false
var _pose_previous: Dictionary = {}
var _pose_current: Dictionary = {}

func _refresh_if_ready() -> void:
	if is_node_ready():
		_update_door_visibility()
		if not Engine.is_editor_hint():
			_queue_setup()

func _queue_setup() -> void:
	if not _setup_pending:
		_setup_pending = true
		_setup.call_deferred()

func _setup() -> void:
	_setup_pending = false
	if _frame >= 0:
		return
	if _collision != null:
		if is_instance_valid(_handler):
			_handler.delete_surface_object(_collision)
		_collision.queue_free()
		_collision = null
	_meshes.clear()
	_pose_previous.clear()
	_pose_current.clear()
	_panel_bounds.clear()
	_selected_model = null
	var paths := [
		"Parent To All Rotations (Double Doors)/Star Door (yes, this is one part)",
		"Parent To All Rotations (Double Doors)/Locked Door",
		"Parent to All Rotations/Castle Star Doors",
		"Parent to All Rotations/Cabinet Doors",
		"Parent to All Rotations/Castle Doors",
		"Parent to All Rotations/Metal Doors",
		"Parent to All Rotations/Spooky Door",
		"Parent to All Rotations/HMC Door",
		"Parent to All Rotations/Wood Door"]
	for path in paths:
		var model := get_node_or_null(path) as Node3D
		if model != null and model.is_visible_in_tree():
			_selected_model = model
			break
	if _selected_model == null:
		return
	_model_rest_transform = _selected_model.transform
	var found := false
	for mesh in _selected_model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var bounds: AABB = global_transform.affine_inverse() * mesh.global_transform * mesh.mesh.get_aabb()
		_bounds = _bounds.merge(bounds) if found else bounds
		var model_bounds: AABB = _selected_model.global_transform.affine_inverse() * mesh.global_transform * mesh.mesh.get_aabb()
		_model_bounds = _model_bounds.merge(model_bounds) if found else model_bounds
		var right: bool = mesh.transform.basis.x.x < 0.0
		_panel_bounds[right] = _panel_bounds[right].merge(model_bounds) if _panel_bounds.has(right) else model_bounds
		found = true
		_meshes[mesh] = mesh.transform
	if not found:
		return
	# Mirror the original model-origin hinge across the panel's width.
	_hinge_pivot = Vector3(_model_bounds.position.x + _model_bounds.end.x, 0, 0)
	_collision = MeshInstance3D.new()
	_collision.name = "DoorCollision"
	var box := BoxMesh.new()
	box.size = Vector3(maxf(_bounds.size.x, 0.1), maxf(_bounds.size.y, 0.1), maxf(_bounds.size.z, 0.15))
	_collision.mesh = box
	_collision.visible = false
	add_child(_collision)
	_collision.position = _bounds.get_center()
	_handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler if get_tree().current_scene != null else null
	if _handler == null:
		_handler = LibSM64SurfaceObjectsHandler.new()
		add_child(_handler)
	if LibSM64Global.mario_texture != null:
		_handler.load_surface_object(_collision)
	# Render interpolation follows the native 30 Hz clock, not Godot's physics rate.
	PhysicsInterpolationSetting.apply_to(self, false)
	for node in (_meshes.keys() if double_star_door or double_locked_door else [_selected_model]):
		PhysicsInterpolationSetting.apply_to(node, false)
		_pose_current[node] = node.transform
	_pose_previous = _pose_current.duplicate()

func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _frame < 0:
		return
	var fraction := 1.0
	if interpolate:
		if is_instance_valid(_mario) and _mario.external_motion_controller == self:
			fraction = _mario._calculate_lerp_t()
		else:
			fraction = (_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) * 30.0
	_render_pose(clampf(fraction, 0.0, 1.0))

func _render_pose(fraction: float) -> void:
	for node: Node3D in _pose_current:
		var previous: Transform3D = _pose_previous[node]
		node.transform = preload("res://assets/sm64_visual_interpolator.gd").interpolate_pose(previous, _pose_current[node], fraction)

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not interaction_enabled:
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _frame >= 0:
		# Mario's native 30 Hz tick owns the shared clock while he is in the door.
		if is_instance_valid(_mario) and _mario.external_motion_controller == self:
			return
		_accumulator += delta
		while _accumulator >= 1.0 / 30.0:
			_accumulator -= 1.0 / 30.0
			_advance_door_tick()
			if _frame < 0:
				break
		return
	if _cooldown > 0.0 or _selected_model == null:
		return
	if not is_instance_valid(_mario):
		var scene := get_tree().current_scene
		if scene != null:
			_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(_mario) or _mario.id < 0 or is_instance_valid(_mario.external_motion_controller):
		return
	var local := to_local(_mario._mario_interpolator.mario_state_current.position)
	var center := _bounds.get_center()
	if local.y < _bounds.position.y - 0.2 or local.y > _bounds.end.y or absf(local.x - center.x) > _bounds.size.x * 0.5 + 0.3:
		_door_text_shown = false
		return
	var dz := local.z - center.z
	if absf(dz) > _bounds.size.z * 0.5 + 0.9:
		_door_text_shown = false
		return
	var toward := global_basis.z.normalized() * (-1.0 if dz > 0.0 else 1.0)
	var facing := -_mario.global_basis.x.normalized()
	var grounded := (int(_mario.action) & (LibSM64.ACT_FLAG_AIR | LibSM64.ACT_FLAG_SWIMMING)) == 0
	var walking_into_door := facing.dot(toward) * _mario.forward_velocity > 0.0
	if not full_game_required and required_stars == 70 and _door_text_shown and _mario.action == LibSM64.ACT_IDLE:
		try_open(_mario)
		return
	if grounded and not _mario.is_collecting_star() and (int(_mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) == 0 and walking_into_door:
		try_open(_mario)

func try_open(mario: LibSM64Mario) -> bool:
	if _frame >= 0 or _cooldown > 0 or _selected_model == null or not is_instance_valid(mario) or mario.id < 0:
		return false
	if is_instance_valid(mario.external_motion_controller) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or get_tree().get_first_node_in_group("sm64_dialog") != null:
		return false
	# Water actions have no AIR flag, but cannot start a door interaction.
	if (int(mario.action) & LibSM64.ACT_FLAG_SWIMMING) != 0:
		return false
	var missing_key := (requires_key or double_locked_door) and not _has_key(key_id)
	var missing_stars := mario.stars_collected < required_stars and not (required_stars == 70 and _door_text_shown)
	if full_game_required or missing_key or missing_stars:
		_mario = mario
		if not _door_text_shown:
			var id := 22 if full_game_required else ((23 if _has_key(3 - key_id) else 22) if missing_key else star_requirement_dialog(required_stars))
			var options := {"variable": required_stars - mario.stars_collected}
			if full_game_required:
				options.merge({"text": FULL_GAME_MESSAGE, "preformatted": false, "left": 30, "lines": 4})
			_locked_dialog = preload("res://assets/sm64_dialog.gd").new()
			add_child(_locked_dialog)
			if _locked_dialog.show_dialog(mario, id, options):
				_door_text_shown = true
				locked.emit()
		return false
	_mario = mario
	_start = mario._mario_interpolator.mario_state_current.position
	var local_start := to_local(_start)
	_side = 1.0 if local_start.z >= _bounds.get_center().z else -1.0
	# Center the entire root-motion path on the doorway. Keep Mario's floor
	# height and approach distance, including for rotated or scaled doors.
	local_start.x = _bounds.get_center().x
	var aligned_start := to_global(local_start)
	aligned_start.y = _start.y
	_start = aligned_start
	mario.teleport(_start)
	# Align local -X to the door normal, rather than mirroring the approach yaw.
	var through := -global_basis.z * _side
	through.y = 0.0
	through = through.normalized()
	_aligned_yaw = _signed_alignment_yaw(through, mario.face_angle)
	mario.face_angle = _aligned_yaw
	_through = through
	_warp_started = false
	_arriving = false
	_end = _door_mario_position(DoorAnimationData.PULL_FRAMES if _side > 0 else DoorAnimationData.PUSH_FRAMES)
	# Start the door pose without blending unrelated animation geometry.
	mario.reset_interpolation()
	_frame = 0
	_accumulator = 0.0
	_handler.delete_surface_object(_collision)
	mario.external_motion_controller = self
	mario.action = LibSM64.ACT_READING_AUTOMATIC_DIALOG
	if not double_star_door:
		_play_door_sound(LibSM64.SOUND_GENERAL_OPEN_IRON_DOOR if metal_door or H_M_C_door else LibSM64.SOUND_GENERAL_OPEN_WOOD_DOOR)
	opened.emit()
	return true

func _has_key(which: int) -> bool:
	return bool(SaveManager.active_save.get("castle_key_%d" % which, SaveManager.active_save.get("castle_key", false)))

static func star_requirement_dialog(stars: int) -> int:
	# interaction.c: interact_door selects these exact automatic dialogs.
	return {1: 24, 3: 25, 8: 26, 30: 27, 50: 28, 70: 29}.get(stars, 22)

func _signed_alignment_yaw(forward: Vector3, previous_yaw: float) -> float:
	# A yaw of zero points Mario's local -X toward world -X.
	var target := atan2(forward.z, -forward.x)
	# Equivalent turns preserve the incoming sign without reversing the facing.
	if previous_yaw < 0.0 and target > 0.0:
		target -= TAU
	elif previous_yaw > 0.0 and target < 0.0:
		target += TAU
	return target

func _correct_push_pose_geometry(triangles: Array, origin: Vector3) -> void:
	# anim_60's root joint contains a half-turn relative to anim_5F.
	# Correct the visible pose, leaving the aligned gameplay yaw untouched.
	var correction := Basis(Vector3.UP, PI)
	var vertices: PackedVector3Array = triangles[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = triangles[Mesh.ARRAY_NORMAL]
	for i in vertices.size():
		vertices[i] = origin + correction * (vertices[i] - origin)
	for i in normals.size():
		normals[i] = correction * normals[i]
	triangles[Mesh.ARRAY_VERTEX] = vertices
	triangles[Mesh.ARRAY_NORMAL] = normals

func _animate_door() -> void:
	if double_star_door:
		var steps := mini(_frame, DoorAnimationData.STAR_OPEN_TICKS)
		if _frame >= DoorAnimationData.STAR_CLOSE_START:
			steps = maxi(0, DoorAnimationData.STAR_OPEN_TICKS - (_frame - DoorAnimationData.STAR_CLOSE_START + 1))
		var amount := float(steps) / DoorAnimationData.STAR_OPEN_TICKS
		if _frame == 1:
			_play_door_sound(LibSM64.SOUND_GENERAL_STAR_DOOR_OPEN)
		for mesh: MeshInstance3D in _meshes:
			var base: Transform3D = _meshes[mesh]
			var mesh_center: Vector3 = (global_transform.affine_inverse() * mesh.global_transform * mesh.mesh.get_aabb()).get_center()
			var direction := -1.0 if mesh_center.x < _bounds.get_center().x else 1.0
			mesh.transform = base
			mesh.position.x += direction * amount * 136.0 / LibSM64.scale_factor
	else:
		var curve: Array = DoorAnimationData.PULL_YAW if _side > 0 else DoorAnimationData.PUSH_YAW
		var angle: float = curve[clampi(_frame, 0, 79)]
		if double_locked_door:
			for mesh: MeshInstance3D in _meshes:
				var base: Transform3D = _meshes[mesh]
				var right := base.basis.x.x < 0.0
				var panel: AABB = _panel_bounds[right]
				var pivot := Vector3(panel.position.x if right else panel.end.x, 0, 0)
				var basis := Basis(Vector3.UP, -angle if right else angle)
				mesh.transform = Transform3D(basis, pivot - basis * pivot) * base
		else:
			var basis := Basis(Vector3.UP, angle)
			_selected_model.transform = _model_rest_transform * Transform3D(basis, _hinge_pivot - basis * _hinge_pivot)
	if _frame == (DoorAnimationData.STAR_CLOSE_START if double_star_door else 70):
		_play_door_sound(LibSM64.SOUND_GENERAL_STAR_DOOR_CLOSE if double_star_door else (LibSM64.SOUND_GENERAL_CLOSE_IRON_DOOR if metal_door or H_M_C_door else LibSM64.SOUND_GENERAL_CLOSE_WOOD_DOOR))

func _play_door_sound(sound_id: int) -> void:
	LibSM64.play_sound_global(sound_id)
	sound_played.emit(sound_id, _frame)

func _door_mario_position(frame: int) -> Vector3:
	if double_star_door:
		# act_entering_star_door: timer is incremented before the phase tests.
		if frame < 14:
			return _start
		if frame < 34:
			return _start + _through * (float(frame - 13) * 1.5 / 20.0)
		return _start + _through * (1.5 + float(mini(frame, 47) - 33) * 12.0 / LibSM64.scale_factor)
	var x_curve: Array = DoorAnimationData.PULL_ROOT_X if _side > 0 else DoorAnimationData.PUSH_ROOT_X
	var z_curve: Array = DoorAnimationData.PULL_ROOT_Z if _side > 0 else DoorAnimationData.PUSH_ROOT_Z
	var index := clampi(frame, 0, z_curve.size() - 1)
	var direction := 1.0 if _side > 0 else -1.0
	var forward_offset: float = (z_curve[index] - z_curve[0]) * direction / LibSM64.scale_factor
	var lateral_offset: float = (x_curve[index] - x_curve[0]) * direction / LibSM64.scale_factor
	return _start + _through * forward_offset + Vector3.UP.cross(_through) * lateral_offset

func _release_mario() -> void:
	if is_instance_valid(_mario) and _mario.external_motion_controller == self:
		_mario.external_motion_controller = null
		_mario.action = LibSM64.ACT_IDLE
		_accumulator = 0.0

func _advance_door_tick() -> void:
	if _frame >= (DoorAnimationData.STAR_RETURN_TICK if double_star_door else DoorAnimationData.DOOR_RETURN_TICK):
		_finish()
		return
	# Restore the simulation pose before calculating the next native frame.
	_render_pose(1.0)
	_pose_previous = _pose_current.duplicate()
	_animate_door()
	for node: Node3D in _pose_current:
		_pose_current[node] = node.transform
	_update_warp()
	_frame += 1

func _update_warp() -> void:
	if _arriving or destination_scene.is_empty() or double_star_door:
		return
	if _frame == DoorAnimationData.WARP_TRIGGER_TICK:
		_warp_started = true
		_begin_warp_fade()
		warp_started.emit()
	if _warp_started:
		var progress := clampf(float(_frame - DoorAnimationData.WARP_TRIGGER_TICK) / DoorAnimationData.WARP_DELAY_TICKS, 0, 1)
		if _warp_overlay != null:
			(_warp_overlay.material as ShaderMaterial).set_shader_parameter("progress", progress)
		if _frame == DoorAnimationData.WARP_TRIGGER_TICK + DoorAnimationData.WARP_DELAY_TICKS:
			_change_destination()

func _begin_warp_fade() -> void:
	CustomGlobals.prepare_scene(destination_scene)
	CustomGlobals.transition.start("circle", DoorAnimationData.WARP_DELAY_TICKS, Color.BLACK)
	_warp_overlay = CustomGlobals.transition.rect

func _change_destination() -> void:
	CustomGlobals.pending_door_entry = true
	CustomGlobals.pending_door_origin = get_tree().current_scene.scene_file_path
	CustomGlobals.pending_door_second_panel = str(name).ends_with("2") or str(get_parent().name).ends_with("2")
	CustomGlobals.pending_reveal = {"shape": "circle", "ticks": 16, "color": Color.BLACK}
	CustomGlobals.change_scene_async(destination_scene)

func tick_mario(_inputs: LibSM64MarioInputs) -> Array:
	var frame := _frame
	var scripted_position := _start if _arriving else _door_mario_position(frame)
	var departing_warp := not _arriving and not double_star_door and not destination_scene.is_empty()
	LibSM64.set_mario_position(_mario.id, _start if departing_warp else scripted_position)
	var animation := LibSM64.MARIO_ANIM_PULL_DOOR_WALK_IN if _side > 0 else LibSM64.MARIO_ANIM_PUSH_DOOR_WALK_IN
	var animation_frame := frame
	if _arriving:
		animation = LibSM64.MARIO_ANIM_FIRST_PERSON
		animation_frame = 0
	if double_star_door:
		animation = LibSM64.MARIO_ANIM_FIRST_PERSON if frame < 14 else LibSM64.MARIO_ANIM_WALKING
		animation_frame = 0 if frame < 14 else int(float(frame - 14) * 2.5) % 90
	_mario.anim_id = animation
	# Native rendering advances the frame once; supply its previous frame.
	_mario.anim_frame = animation_frame - 1
	var output := LibSM64.mario_tick(_mario.id, LibSM64MarioInputs.new())
	if int(output[0].action) != LibSM64.ACT_READING_AUTOMATIC_DIALOG:
		_finish(true)
		return output
	if departing_warp:
		var offset: Vector3 = scripted_position - output[0].position
		var vertices: PackedVector3Array = output[1][Mesh.ARRAY_VERTEX]
		for vertex_index in vertices.size():
			vertices[vertex_index] += offset
		output[1][Mesh.ARRAY_VERTEX] = vertices
		output[0].position = scripted_position
		LibSM64.set_mario_position(_mario.id, scripted_position)
	if _side < 0.0 and not double_star_door and not _arriving:
		_correct_push_pose_geometry(output[1], output[0].position)
	output[0].face_angle = _aligned_yaw
	output[0].velocity = Vector3.ZERO
	output[0].forward_velocity = 0.0
	output[0].action = LibSM64.ACT_ENTERING_STAR_DOOR if double_star_door else (LibSM64.ACT_PULLING_DOOR if _side > 0 else LibSM64.ACT_PUSHING_DOOR)
	if _arriving:
		output[0].action = LibSM64.ACT_WARP_DOOR_SPAWN
	var last_mario_tick := 47 if double_star_door else (DoorAnimationData.PULL_FRAMES if _side > 0 else DoorAnimationData.PUSH_FRAMES)
	if not _arriving and not _warp_started and (double_star_door or destination_scene.is_empty()) and frame >= last_mario_tick:
		_release_mario()
		output[0].action = LibSM64.ACT_IDLE
	_advance_door_tick()
	return output

func arrive_from_warp(mario: LibSM64Mario) -> void:
	if _selected_model == null:
		return
	_mario = mario
	var local := to_local(mario.global_position)
	_side = float(arrival_side) if arrival_side != 0 else (1.0 if local.z >= _bounds.get_center().z else -1.0)
	var at := to_global(Vector3(_bounds.get_center().x, _bounds.position.y, _bounds.get_center().z))
	at += global_basis.z.normalized() * _side * 300.0 / LibSM64.scale_factor
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at - Vector3.UP * 200.0, LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not hit.is_empty():
		at.y = hit.position.y
	_start = at
	_aligned_yaw = _signed_alignment_yaw(global_basis.z.normalized() * _side, mario.face_angle)
	mario.teleport(at)
	mario.face_angle = _aligned_yaw
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0.0
	mario.action = LibSM64.ACT_READING_AUTOMATIC_DIALOG
	mario.external_motion_controller = self
	_arriving = true
	_warp_started = false
	_frame = 0
	_accumulator = 0.0
	_handler.delete_surface_object(_collision)
	_play_door_sound(LibSM64.SOUND_GENERAL_OPEN_IRON_DOOR if metal_door or H_M_C_door else LibSM64.SOUND_GENERAL_OPEN_WOOD_DOOR)

func _finish(preserve_action := false) -> void:
	_frame = -1
	_cooldown = 0.8
	for mesh: MeshInstance3D in _meshes:
		mesh.transform = _meshes[mesh]
	_selected_model.transform = _model_rest_transform
	for node: Node3D in _pose_current:
		_pose_current[node] = node.transform
	_pose_previous = _pose_current.duplicate()
	if is_instance_valid(_mario) and _mario.external_motion_controller == self:
		_mario.external_motion_controller = null
		if not preserve_action:
			_mario.action = LibSM64.ACT_IDLE
	if LibSM64Global.mario_texture != null:
		_handler.load_surface_object(_collision)
	closed.emit()
	if not preserve_action and double_star_door and not destination_scene.is_empty():
		_change_destination()

func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	if is_instance_valid(_mario) and _mario.external_motion_controller == self:
		_mario.external_motion_controller = null
		if _mario.id >= 0:
			_mario.action = LibSM64.ACT_IDLE
