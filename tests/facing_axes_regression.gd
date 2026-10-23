extends Node3D
const BOMB = preload("res://assets/bob_omb_3d.tscn")
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native ROM initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.camera = self
	add_child(mario)
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	var marker := Marker3D.new()
	marker.name = "ExitMarker"
	marker.position.y = 3.0
	add_child(marker)
	for yaw in [0.0, PI / 2.0, -PI / 2.0]:
		marker.rotation.y = yaw
		CustomGlobals.pending_course_exit = {
			"scene": scene_file_path, "marker": "ExitMarker", "use_entry_pose": false,
			"lives": 4, "secret": true, "success": true, "falling_exit": true,
		}
		CustomGlobals.apply_course_exit(mario)
		for tick in 100:
			mario._tick()
			mario._update_non_lerped_members_from_mario_state()
			if mario.action == LibSM64.ACT_IDLE:
				break
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		var pose := mario._mario_interpolator.mario_state_current
		var forward := Vector3(-cos(pose.face_angle), 0, sin(pose.face_angle))
		check(mario.action == LibSM64.ACT_IDLE and forward.dot(-marker.global_basis.z) > 0.999, "landed exit converts marker -Z to Mario -X at each marker yaw")
		var geometry := mario._mario_interpolator.array_mesh_triangles_current
		var eyes := Vector3.ZERO
		for index in geometry[Mesh.ARRAY_NORMAL].size():
			if roundi(geometry[Mesh.ARRAY_TEX_UV][index].x * 11.0) in [5, 6, 7, 8]:
				eyes += geometry[Mesh.ARRAY_NORMAL][index]
		eyes.y = 0
		check(eyes.normalized().dot(-marker.global_basis.z) > 0.95, "rendered Mario eyes face marker forward after star exit")
	var hop := Marker3D.new()
	hop.name = "HeldObjectPos"
	hop.position = Vector3(-0.65, 0.8, 0)
	mario.add_child(hop)
	var bomb: BobOmb3D = BOMB.instantiate()
	bomb.model_yaw_offset = 90
	bomb.mario = mario
	add_child(bomb)
	bomb.set_physics_process(false)
	check(bomb.grab(mario), "Bob-omb can be carried")
	for yaw in [0.0, PI / 2.0, -PI / 2.0]:
		mario.face_angle = yaw
		hop.rotation = Vector3(0.1, 0.3, -0.2)
		bomb._held_loop()
		bomb._render_visual(1.0)
		check(bomb.model.global_position.is_equal_approx(hop.global_position), "facing correction preserves rendered hand position")
		check((-bomb.model.global_basis.x).normalized().dot((-hop.global_basis.x).normalized()) > 0.999, "carried model forward follows hand -X for each Mario yaw")
		var held_basis := bomb.global_basis.orthonormalized()
		check(held_basis.z.dot((-bomb._hand_pose().basis.x).normalized()) > 0.999, "simulation carry basis points along hand forward")
	bomb.throw_from_holder()
	var direction := -bomb._hand_pose().basis.x
	direction.y = 0
	check(Vector3(sin(bomb.move_yaw), 0, cos(bomb.move_yaw)).dot(direction.normalized()) > 0.999, "carry correction preserves throw direction")
	mario.delete()
	LibSM64Global.terminate()
	print("Facing axes: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
