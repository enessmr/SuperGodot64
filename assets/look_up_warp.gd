extends Node
## Attach to the mesh carrying SURFACE_LOOK_UP_WARP.
## The demo unlocks the entrance at one star instead of the original ten.
signal warp_requested

@export var destination_scene: PackedScene
@export_file("*.tscn") var destination_path := "res://assets/wing_cap_course.tscn"
const STAR_SELECT_SCENE := "res://assets/star_select.tscn"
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
	var target := destination_scene.resource_path if destination_scene != null else destination_path
	if target.is_empty() or not ResourceLoader.exists(target, "PackedScene"):
		push_warning("Wing Cap look-up warp: assign an existing Destination Path.")
		return
	if destination_scene != null: CustomGlobals.scene_loader.remember(destination_scene)
	target = CustomGlobals.canonical_scene_path(target)
	CustomGlobals.remember_course_return(get_tree().current_scene.scene_file_path, _mario.global_transform)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND)
	if SaveManager.purple_switch_enabled():
		CustomGlobals.set_meta("wing_cap_selection_previous", {
			"course_number": CustomGlobals.course_number,
			"course_name": CustomGlobals.course_name,
			"scene": CustomGlobals.scene,
			"star_amount": CustomGlobals.star_amount,
			"star_ids": CustomGlobals.star_ids,
			"star_names": CustomGlobals.star_names,
		})
		CustomGlobals.course_number = 21
		CustomGlobals.course_name = "TOWER OF THE WING CAP"
		CustomGlobals.scene = target
		CustomGlobals.star_amount = 2
		CustomGlobals.star_ids = [1, 2]
		CustomGlobals.star_names = ["Tower of the Wing Cap", "Purple Coins in the Wing Cap Course"]
		CustomGlobals.change_scene_with_transition(STAR_SELECT_SCENE, "color", 30, Color.WHITE, "star", 16, Color.WHITE)
	else:
		CustomGlobals.selected_star_id = 1
		CustomGlobals.change_scene_with_transition(target, "color", 30, Color.WHITE, "star", 16, Color.WHITE)
