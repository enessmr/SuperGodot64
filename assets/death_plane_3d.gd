@icon("res://models/DeathPlane_ICON.svg")
class_name DeathPlane3D
extends MeshInstance3D
## Falling below this mesh's top surface triggers a course exit.
## Assign a PlaneMesh/BoxMesh to set the footprint, or enable Infinite Plane.

@export_category("Death Plane")
@export var secret_course := false
@export var infinite_plane := false
# Render96ex triggers death warps immediately on SURFACE_DEATH_PLANE contact;
# the exit animation owns the timing, so no extra trigger delay by default.
@export_range(0.0, 5.0, 0.05) var exit_delay := 0.0

@export_category("Scene Warp")
## Empty uses the scene remembered when entering the course.
@export_file("*.tscn") var destination_scene := ""
## Optional marker in the destination; otherwise use the remembered entry pose.
@export var spawn_marker_name := ""
@export var interpolate := true

var _used := false
var _mario: LibSM64Mario

func _init() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(20, 20)
	mesh = plane

func _enter_tree() -> void:
	add_to_group("sm64_death_planes")

func _ready() -> void:
	hide()
	PhysicsInterpolationSetting.apply_to(self, interpolate)
	# Run before Mario can hit a native death surface at the same height.
	process_physics_priority = -100

func native_fall_floor_faces() -> PackedVector3Array:
	if mesh == null and not infinite_plane:
		return PackedVector3Array()
	var bounds := mesh.get_aabb() if mesh != null else AABB()
	var corners := PackedVector3Array()
	for point in [Vector3(bounds.position.x, bounds.end.y, bounds.position.z), Vector3(bounds.end.x, bounds.end.y, bounds.position.z), Vector3(bounds.end.x, bounds.end.y, bounds.end.z), Vector3(bounds.position.x, bounds.end.y, bounds.end.z)]:
		corners.append(to_global(point))
	var low := corners[0]
	var high := corners[0]
	for point in corners:
		low = low.min(point)
		high = high.max(point)
	var floor_y := low.y - 1.0
	if infinite_plane:
		# Inside SM64's fixed collision-grid limit of +/-8192 native units.
		var limit := 8191.0 / LibSM64.scale_factor
		low.x = -limit
		low.z = -limit
		high.x = limit
		high.z = limit
	var a := Vector3(low.x, floor_y, low.z)
	var b := Vector3(high.x, floor_y, low.z)
	var c := Vector3(high.x, floor_y, high.z)
	var d := Vector3(low.x, floor_y, high.z)
	# Match Godot's clockwise mesh winding; the wrapper swaps vertices
	# when converting to SM64's counterclockwise collision winding.
	return PackedVector3Array([a, b, c, a, c, d])

func contains_fall(world_position: Vector3) -> bool:
	var local := to_local(world_position)
	var bounds := mesh.get_aabb() if mesh != null else AABB()
	if local.y > bounds.end.y:
		return false
	return infinite_plane or (mesh != null and local.x >= bounds.position.x and local.x <= bounds.end.x and local.z >= bounds.position.z and local.z <= bounds.end.z)

func _find_mario() -> LibSM64Mario:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	if scene is LibSM64Mario:
		return scene as LibSM64Mario
	for node in scene.find_children("*", "LibSM64Mario", true, false):
		return node as LibSM64Mario
	return null

func _physics_process(_delta: float) -> void:
	if _used:
		return
	if not is_instance_valid(_mario):
		_mario = _find_mario()
	if is_instance_valid(_mario) and _mario.id >= 0 and contains_fall(_mario.global_position):
		_die()

func _die() -> void:
	if _used or not is_instance_valid(_mario) or _mario.id < 0:
		return
	# Another overlapping death plane may already own this Mario's exit.
	if _mario.process_mode == Node.PROCESS_MODE_DISABLED:
		return
	var target := destination_scene if not destination_scene.is_empty() else CustomGlobals.course_return_scene
	if target.is_empty() or not ResourceLoader.exists(target):
		push_warning("DeathPlane3D: enter through a course entrance or assign Destination Scene.")
		return
	target = CustomGlobals.canonical_scene_path(target)
	_used = true
	CustomGlobals.begin_course_exit(_mario, _mario.health < 0x100, target,
		spawn_marker_name, secret_course, 0 if is_zero_approx(exit_delay) else -1)
