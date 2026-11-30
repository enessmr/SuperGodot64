extends Node3D
## JRB's grabbable underwater shell. The ground shell rides on a collision
## surface, so it cannot supply SM64's swimming pickup behavior here.

@export var mario: LibSM64Mario

const SHELL_MODEL := preload("res://models/koopa_shell.tscn")
const SHELL_SWIM_TICKS := 240
const GRAB_RADIUS_NATIVE := 180.0 # Mario radius 100 + shell hitbox radius 80.
const SIDE_COLLISION_RADIUS := 0.57
const SIDE_COLLISION_HEIGHT := 0.3
const SIDE_COLLISION_SEGMENTS := 20

var _model: Node3D
var _held := false
var _held_ticks := 0
var _last_mario_tick := 0
var _throwing := false
var _throw_ticks := 0
var _music: LevelGlobals
var _pickup_position := Vector3.ZERO

func _ready() -> void:
	_model = SHELL_MODEL.instantiate() as Node3D
	add_child(_model)
	# Keep the scene's original collision meshes active in the LibSM64 surface
	# registry; replace its capped cylinder so contact cannot stand Mario on it.
	for child in _model.get_children():
		if child is MeshInstance3D and child.is_in_group("libsm64_surface_objects"):
			child.remove_from_group("libsm64_surface_objects")
	_add_side_collision()
	if is_instance_valid(mario):
		process_priority = mario.process_priority + 1
		_last_mario_tick = mario._visual_tick
	_pickup_position = global_position
	_music = get_tree().get_first_node_in_group("level_globals") as LevelGlobals

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(mario) or mario.id < 0:
		return
	var tick_delta := maxi(0, mario._visual_tick - _last_mario_tick)
	_last_mario_tick = mario._visual_tick
	if _held:
		if not _is_swimming():
			_release()
			return
		if not _throwing and Input.is_action_just_pressed(mario.mario_inputs_button_b):
			_throwing = true
			_throw_ticks = 0
			mario.action = LibSM64.ACT_WATER_THROW
		for _tick in tick_delta:
			if _throwing:
				_throw_ticks += 1
				if _throw_ticks >= 6:
					_release()
					return
			else:
				_held_ticks += 1
				if _held_ticks >= SHELL_SWIM_TICKS:
					mario.action = LibSM64.ACT_FLUTTER_KICK
					_release()
					return
		if not _throwing and mario.action != LibSM64.ACT_WATER_SHELL_SWIMMING:
			mario.action = LibSM64.ACT_WATER_SHELL_SWIMMING
		_update_held_pose()
	elif _is_swimming() and Input.is_action_pressed(mario.mario_inputs_button_b) and _can_grab():
		_grab()

func _process(_delta: float) -> void:
	if _held and is_instance_valid(mario):
		if not _throwing:
			var carry_anim := LibSM64.MarioAnimID.MARIO_ANIM_FLUTTERKICK_WITH_OBJ
			if mario.anim_id != carry_anim:
				mario.anim_id = carry_anim
		_update_held_pose()

func _is_swimming() -> bool:
	return (int(mario.action) & LibSM64.ACT_FLAG_SWIMMING) != 0 and \
		mario.global_position.y < mario.water_level - (80.0 / LibSM64.scale_factor) and \
		not mario.is_collecting_star()

func _can_grab() -> bool:
	var offset := _pickup_position - mario.global_position
	return offset.length() <= GRAB_RADIUS_NATIVE / LibSM64.scale_factor

func _grab() -> void:
	_held = true
	_held_ticks = 0
	_last_mario_tick = mario._visual_tick
	for child in _model.get_children():
		if child is MeshInstance3D and child.is_in_group("libsm64_surface_objects"):
			var surfaces := get_tree().current_scene.get_node_or_null("%LibSM64SurfaceObjectsHandler") as LibSM64SurfaceObjectsHandler
			if surfaces != null:
				surfaces.unload_surface_object(child)
			child.remove_from_group("libsm64_surface_objects")
	if is_instance_valid(_music):
		_music.play_shell_riding_music()
	mario.action = LibSM64.ACT_WATER_SHELL_SWIMMING
	_update_held_pose()

func _update_held_pose() -> void:
	var facing := Vector3(sin(mario.face_angle), 0.0, cos(mario.face_angle))
	var palms := mario.rendered_palm_positions()
	if palms.size() == 2:
		_model.global_position = (palms[0] + palms[1]) * 0.5 + facing * 0.12
	else:
		_model.global_position = mario.global_position + Vector3.UP * 0.85 + facing * 0.6
	_model.global_rotation = Vector3(0.0, mario.face_angle, 0.0)

func _add_side_collision() -> void:
	var vertices := PackedVector3Array()
	var half_height := SIDE_COLLISION_HEIGHT * 0.5
	for index in SIDE_COLLISION_SEGMENTS:
		var a0 := TAU * float(index) / SIDE_COLLISION_SEGMENTS
		var a1 := TAU * float(index + 1) / SIDE_COLLISION_SEGMENTS
		var bottom_a := Vector3(sin(a0) * SIDE_COLLISION_RADIUS, -half_height, cos(a0) * SIDE_COLLISION_RADIUS)
		var top_a := bottom_a + Vector3.UP * SIDE_COLLISION_HEIGHT
		var bottom_b := Vector3(sin(a1) * SIDE_COLLISION_RADIUS, -half_height, cos(a1) * SIDE_COLLISION_RADIUS)
		var top_b := bottom_b + Vector3.UP * SIDE_COLLISION_HEIGHT
		vertices.append_array([bottom_a, top_a, top_b, bottom_a, top_b, bottom_b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var side_mesh := ArrayMesh.new()
	side_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var collider := MeshInstance3D.new()
	collider.name = "UnderwaterShellSideCollision"
	collider.mesh = side_mesh
	collider.add_to_group("libsm64_surface_objects")
	_model.add_child(collider)

func _release() -> void:
	_held = false
	_restore_course_music()
	queue_free()

func _exit_tree() -> void:
	if _held and is_instance_valid(_music):
		_restore_course_music()

func _restore_course_music() -> void:
	if is_instance_valid(_music):
		_music.stop_shell_riding_music(mario)
	var scene := get_tree().current_scene
	if is_instance_valid(scene) and scene.has_method("restore_water_music_after_shell"):
		scene.call_deferred("restore_water_music_after_shell")
