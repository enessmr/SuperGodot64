extends Node
## Attach to the mesh carrying SURFACE_LOOK_UP_WARP.
## The demo unlocks the entrance at one star instead of the original ten.
signal warp_requested

@export var destination_scene: PackedScene
@export_file("*.tscn") var destination_path := "res://assets/wing_cap_course.tscn"
@export_range(1, 120) var required_stars := 1
@export_range(0, 89) var look_up_angle_degrees := 40.0

var _mario: LibSM64Mario
var _triggered := false


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_mario):
		_mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(_mario) or _mario.id < 0:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eligible := can_trigger(_mario.stars_collected, _mario.action,
		-camera.global_basis.z, _standing_on_surface(_mario.global_position))
	if not eligible:
		_triggered = false
		return
	if _triggered:
		return
	_triggered = true
	warp_requested.emit()
	_warp()


func can_trigger(stars: int, action: int, camera_forward: Vector3, on_surface: bool) -> bool:
	return stars >= required_stars and on_surface and action in [
		LibSM64.ACT_IDLE, LibSM64.ACT_CROUCHING, LibSM64.ACT_PANTING,
		# Native C-Up switches Mario into this action while aiming the camera.
		LibSM64.ACT_FIRST_PERSON
	] and camera_forward.normalized().dot(Vector3.UP) >= sin(deg_to_rad(look_up_angle_degrees))


func _standing_on_surface(position: Vector3) -> bool:
	var surface := get_parent() as Node3D
	if surface == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 0.1,
		position - Vector3.UP * 0.15, LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(surface, query)
	return not hit.is_empty() and hit.collider == surface.get_node_or_null(
		LibSM64SurfaceHandlerBase.OBJECT_COLLISION_NAME)


func _warp() -> void:
	var destination := destination_scene
	if destination == null and not destination_path.is_empty() and ResourceLoader.exists(destination_path):
		destination = load(destination_path) as PackedScene
	if destination == null:
		# The course is still being built. Keep Mario controllable until it exists.
		push_warning("Wing Cap look-up warp unlocked: assign Destination Scene, or create " + destination_path)
		return
	CustomGlobals.remember_course_return(get_tree().current_scene.scene_file_path, _mario.global_transform)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND)
	CustomGlobals.change_scene_with_transition(destination.resource_path, "color", 30, Color.WHITE, "star", 16, Color.WHITE)
