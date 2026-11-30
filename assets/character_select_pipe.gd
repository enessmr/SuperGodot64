extends Node3D
class_name CharacterSelectPipe3D
## Character Select pipe settings follow SM64's bhvWarpPipe, bhvWarp, and
## bhvFadingWarp interaction radii.

enum DecompBehavior { WARP_PIPE, WARP, FADING_WARP }

@export var decomp_behavior: int = DecompBehavior.WARP_PIPE
## bhvWarp/bhvFadingWarp use the first behavior parameter as radius / 10.
## 0 selects the behavior's default; 255 gives the decomp's 10000-unit radius.
@export_range(0, 255, 1) var behavior_radius_param := 0
@export var enterable := true
@export var disappear_on_enter := true
@export var trigger_enabled := true

# Ported from actors/warp_pipe/collision.inc.c. NativeActor3D uses the same
# 0.01 model scale for the matching warp_pipe.json display list.
const COLLISION_DATA_PATH := "res://assets/new_game_intro/warp_pipe_collision.json"
const INNER_PROFILE := [
	Vector2(0.0, 1.02), Vector2(0.72, 0.72), Vector2(1.02, 0.0),
	Vector2(0.72, -0.71), Vector2(0.0, -1.01), Vector2(-0.71, -0.71),
	Vector2(-1.01, 0.0), Vector2(-0.71, 0.72),
]
const OPENING_MARGIN := 0.05
const COLLISION_RADIUS := 1.54
const BLACK_SURFACE_HEIGHT := 0.10
const TRIGGER_ABOVE_BLACK_METERS := 0.10
const SPAWN_ABOVE_BLACK_METERS := 0.20

var _controller: Node
var _actor: Node3D
var _collision_wall: MeshInstance3D
var character := CustomGlobals.Character.MARIO
var _was_in_interaction_range := false

const MOUTH_HEIGHT := 2.05


func configure(controller: Node, marker: Node3D, tint: Color, selected_character: int, can_enter := true) -> void:
	_controller = controller
	global_transform = marker.global_transform
	character = selected_character
	enterable = can_enter
	_actor = get_node("PipeMesh") as Node3D
	_collision_wall = get_node("PipeMesh/PipeCollisionWall") as MeshInstance3D
	for visual in _actor.find_children("*", "MeshInstance3D", true, false):
		if visual == _collision_wall:
			continue
		var mesh_instance := visual as MeshInstance3D
		# The rendered meshes must never contribute duplicate native surfaces.
		mesh_instance.remove_from_group(&"libsm64_surface_objects")
		mesh_instance.remove_from_group(&"libsm64_static_surfaces")
		for surface_index in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.mesh.surface_get_material(surface_index) as ShaderMaterial
			if material != null:
				var tinted_material := material.duplicate() as ShaderMaterial
				tinted_material.set_shader_parameter("tint_color", tint)
				mesh_instance.set_surface_override_material(surface_index, tinted_material)
	_collision_wall.remove_from_group(&"libsm64_static_surfaces")
	if enterable:
		_collision_wall.add_to_group(&"libsm64_surface_objects")
	else:
		_collision_wall.remove_from_group(&"libsm64_surface_objects")
	if not enterable:
		_actor.position.y = -1.5
		set_physics_process(false)


func _create_collision_wall() -> void:
	# Used by scripts/assets/build_character_select_pipe_scene.gd to bake the
	# editor-visible collider. Runtime instances use the mesh saved in the scene.
	# The outer wall, top rim, and inward-facing bore are one indexed mesh.
	# The room supplies the floor, so omit only the bottom cap triangles.
	var raw_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(COLLISION_DATA_PATH))
	if not raw_data is Dictionary:
		push_error("Warp pipe collision data is missing or invalid")
		return
	var collision_data: Dictionary = raw_data
	var native_vertices: Array = collision_data["vertices"]
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var vertex_indices := {}
	var triangles: Array = collision_data["triangles"]
	for triangle_index in triangles.size():
		var triangle: Array = triangles[triangle_index]
		var is_bottom_cap := true
		for source_index in triangle:
			if float(native_vertices[int(source_index)][1]) != 0.0:
				is_bottom_cap = false
				break
		if is_bottom_cap:
			continue
		# Godot's GLTF export and the libsm64 bridge reverse this mesh's face
		# winding, so store the opposite order to make both consumers outward.
		for index in [triangle[1], triangle[0], triangle[2]]:
			var source_index := int(index)
			if not vertex_indices.has(source_index):
				var point: Array = native_vertices[source_index]
				vertex_indices[source_index] = vertices.size()
				vertices.append(Vector3(float(point[0]), float(point[1]), float(point[2])) * 0.01)
			indices.append(vertex_indices[source_index])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var collision_mesh := ArrayMesh.new()
	collision_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var wall := MeshInstance3D.new()
	wall.name = "PipeCollisionWall"
	wall.mesh = collision_mesh
	wall.visible = false
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wall.set_meta("libsm64_mesh_only", true)
	# The spawn pipe begins with Mario inside it. Register its wall only after
	# he has emerged and moved clear, otherwise the wall traps him in the pipe.
	if enterable:
		wall.add_to_group(&"libsm64_surface_objects")
	_actor.add_child(wall)
	_collision_wall = wall


func activate_spawn_collision(handler: LibSM64SurfaceObjectsHandler) -> void:
	if enterable or not is_instance_valid(_collision_wall) or handler.get_surface_object_id(_collision_wall) >= 0:
		return
	_collision_wall.add_to_group(&"libsm64_surface_objects")
	handler.load_surface_object(_collision_wall)
	enterable = true
	set_physics_process(true)
	enable_trigger_after_exit()


func show_at_surface() -> void:
	_actor.position.y = 0.0


func is_clear_of_collision(mario: LibSM64Mario) -> bool:
	var offset := to_local(mario.global_position)
	return Vector2(offset.x, offset.z).length() > COLLISION_RADIUS + 0.6 / global_transform.basis.get_scale().x


func enable_trigger_after_exit() -> void:
	# Require one observed frame outside this opening before accepting entry.
	# This also covers rearming between Mario's native tick and this node's
	# physics tick, when the occupancy cached below may be one frame behind.
	_was_in_interaction_range = true
	trigger_enabled = true


func _physics_process(_delta: float) -> void:
	if not enterable or not is_instance_valid(_controller):
		return
	var mario := _controller.get("lib_sm_64_mario") as LibSM64Mario
	if mario == null or mario.id < 0:
		return
	# The imported scene scales the whole pipe. Compare in pipe-local units so
	# the trigger matches the rendered opening instead of extending past its wall.
	var offset := to_local(mario.global_position)
	# Trigger only when Mario reaches ten world-space centimeters above the
	# black surface, rather than as soon as he crosses the opening at the rim.
	var local_trigger_height := BLACK_SURFACE_HEIGHT \
			+ TRIGGER_ABOVE_BLACK_METERS / global_transform.basis.y.length()
	var in_range := offset.y >= -0.25 and offset.y <= local_trigger_height \
			and _inside_opening(Vector2(offset.x, offset.z))
	if not trigger_enabled:
		# Remember occupancy while disabled. If Mario is still in the opening
		# when interactions resume, that is not a new entry.
		_was_in_interaction_range = in_range
		return
	if in_range and not _was_in_interaction_range \
			and mario.action != LibSM64.ACT_EMERGE_FROM_PIPE:
		_controller.call("enter_character_pipe", self, mario)
	_was_in_interaction_range = in_range


func _inside_opening(point: Vector2) -> bool:
	for segment in INNER_PROFILE.size():
		var edge: Vector2 = INNER_PROFILE[(segment + 1) % INNER_PROFILE.size()] - INNER_PROFILE[segment]
		if edge.cross(point - INNER_PROFILE[segment]) > -OPENING_MARGIN * edge.length():
			return false
	return true


func _hitbox_radius() -> float:
	if decomp_behavior == DecompBehavior.WARP_PIPE:
		return 0.7 # bhvWarpPipe hitbox radius 70
	if behavior_radius_param == 255:
		return 100.0 # decomp's 10000-unit maximum
	if behavior_radius_param != 0:
		return float(behavior_radius_param) * 0.1
	return 0.85 if decomp_behavior == DecompBehavior.FADING_WARP else 0.5


func emergence_position() -> Vector3:
	if not enterable:
		# Launch from inside the blue pipe, twenty centimeters above its black
		# surface. Native ACT_EMERGE_FROM_PIPE supplies the upward velocity.
		var local_y := BLACK_SURFACE_HEIGHT \
				+ SPAWN_ABOVE_BLACK_METERS / global_transform.basis.y.length()
		return to_global(Vector3(0.0, local_y, 0.0))
	# Character exits begin at the mouth. Use the full transform so the
	# destination remains centered when the imported marker is scaled.
	return to_global(Vector3(0.0, MOUTH_HEIGHT, 0.0))


func emergence_angle() -> float:
	return PI * 0.5 if enterable else -PI * 0.5


func rise_from_below(ticks := 16) -> void:
	_actor.position.y = -1.5
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_actor, "position:y", 0.0, float(ticks) * LibSM64.tick_delta_time)
	await tween.finished
