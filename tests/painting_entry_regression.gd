extends Node

const AREA = preload("res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Interior_ 1F/Peach's Castle Interior 1F/area_1_bake.tscn")
const PAINTINGS = ["P0x0_Bob-omb_Battlefield/Painting0/Node0_root/Node1_scale/Mesh3", "P0x1_Cool_Cool_Mountain/Painting1/Node0_root2/Node1_scale/Mesh3", "P0x2_Whomps_Fortress/Painting2/Node0_root2/Node1_scale/Mesh3", "P0x3_Jolly_Roger_Bay/Painting3/Node0_root2/Node1_scale/Mesh3"]
var checks := 0
var failures := 0

func _ready() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "Native SM64 initializes")
	var fixture := Node3D.new()
	get_tree().root.add_child(fixture)
	# Keep this runner alive across the real star-select scene transition.
	get_tree().current_scene = fixture
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	fixture.add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	fixture.add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position.y = 0.1
	fixture.add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.create()
	check(mario.id >= 0, "Native Mario creates")
	if mario.id < 0:
		get_tree().quit(1)
		return
	for i in range(4):
		var area := AREA.instantiate()
		area.process_mode = Node.PROCESS_MODE_DISABLED
		fixture.add_child(area)
		var painting = area.get_node("Objects/" + PAINTINGS[i])
		painting.mario = mario
		mario.teleport(painting.to_global(Vector3(3, 1, -2)))
		painting._process(0.0)
		mario.teleport(painting.to_global(Vector3(3, 1, -0.5)))
		painting._process(0.0)
		check(painting.mario_stopped, "Painting %d enters from behind" % i)
		painting.reset_painting()
		mario.teleport(painting.to_global(Vector3(3, 1, 1)))
		painting._process(0.0)
		check(not painting.mario_stopped, "Painting %d does not enter at approach distance" % i)
		mario.teleport(painting.to_global(Vector3(3, 1, -1)))
		# Deliberately leave the rendered node outside; collision state must drive entry.
		mario.global_position = painting.to_global(Vector3(3, 1, 2))
		painting._process(0.0)
		check(painting.mario_stopped, "Painting %d executes actual entry handler after native crossing" % i)
		check(mario.process_mode == Node.PROCESS_MODE_DISABLED and not mario.visible, "Painting %d freezes and hides Mario" % i)
		var first_timer: float = painting.ripple_timer
		painting._process(1.0 / 30.0)
		check(painting.state == painting.PaintingState.ENTERED and painting.ripple_timer > first_timer and painting.curr_ripple_mag <= 0.8, "Painting %d retains its entry ripple through subsequent frames" % i)
		await get_tree().create_timer(0.25).timeout
		check(CustomGlobals.transition.active and CustomGlobals.transition.duration == 45 and not CustomGlobals.transition.rect.visible, "Painting %d waits the original 45 ticks before its HUD-covering white fade" % i)
		painting.restore_mario()
		check(mario.visible and mario.process_mode == Node.PROCESS_MODE_INHERIT, "Painting %d restores Mario" % i)
		# Removing the controller cancels its pending warp before the next case.
		area.free()
	var area := AREA.instantiate()
	area.process_mode = Node.PROCESS_MODE_DISABLED
	fixture.add_child(area)
	var painting = area.get_node("Objects/" + PAINTINGS[0])
	painting.mario = mario
	mario.teleport(painting.to_global(Vector3(3, 1, 1)))
	painting._process(0.0)
	mario.teleport(painting.to_global(Vector3(3, 1, -1)))
	painting._process(0.0)
	check(painting.mario_stopped, "Full warp starts")
	# Avoid leaking the native Mario handle when scene change frees the fixture.
	mario.delete()
	await get_tree().create_timer(2.6).timeout
	check(get_tree().current_scene != fixture and get_tree().current_scene.scene_file_path == "res://assets/star_select.tscn", "Entry completes real star-select scene transition")
	check(get_tree().current_scene._libsm64_was_init and get_tree().current_scene.get_node("%CourseLabel").text == "BOB-OMB BATTLEFIELD", "Star-select screen initializes after entry")
	check(CustomGlobals.course_id == 1 and CustomGlobals.course_name == "BOB-OMB BATTLEFIELD", "Warp preserves painting course metadata")
	print("Painting entry regression: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
