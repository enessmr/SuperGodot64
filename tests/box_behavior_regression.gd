extends Node3D
const BOX = preload("res://assets/EBox.gd")
const STAR = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn")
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
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = floor_box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var static_handler := LibSM64StaticSurfacesHandler.new()
	add_child(static_handler)
	static_handler.load_static_surfaces()
	var handler := LibSM64SurfaceObjectsHandler.new()
	handler.name = "LibSM64SurfaceObjectsHandler"
	add_child(handler)
	var mario := LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.create()
	var star = STAR.instantiate()
	star.star_id = 4
	add_child(star)
	var box = BOX.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.8, 0.6, 0.8)
	box.mesh = mesh
	box.position = Vector3(0, 2, 0)
	box.YellowBoxStar = star
	var contents := ExclamationBoxSpawnableObjects.new()
	contents.object_type = "Star"
	box.object_spawnable = contents
	add_child(box)
	box.set_physics_process(false)
	box.set_process(false)
	box._physics_process(0.0)
	check(box._handler == handler and handler.get_surface_object_id(box) >= 0, "box registers removable native collision")
	check(not star.visible and not star.is_physics_processing(), "box star is dormant before the box breaks")
	mario.teleport(Vector3.ZERO)
	mario.action = LibSM64.ACT_IDLE
	for frame in 10:
		box._tick()
	check(not box._used, "standing near a box does not open it")
	mario.teleport(Vector3(0, 0.15, 0))
	mario.velocity = Vector3.UP * 2.0
	check(box._is_attacking_box() and is_zero_approx(mario.velocity.y), "upward head hit breaks box and cancels upward motion")
	mario.teleport(Vector3(0.6, 1.5, 0))
	mario.velocity = Vector3.ZERO
	mario.action = LibSM64.ACT_PUNCHING
	mario._mario_interpolator.mario_state_current.flags |= LibSM64.MARIO_PUNCHING
	mario.face_angle = 0.0
	check(box._is_attacking_box(), "active punch facing the box is an attack")
	mario.face_angle = PI
	check(not box._is_attacking_box(), "punching away from the box does not break it")
	mario.teleport(Vector3(0, 2.3, 0))
	mario.action = LibSM64.ACT_GROUND_POUND_LAND
	box._tick()
	check(box._state == 3 and box._timer == 0, "ground pound enters original bounce action at timer zero")
	check(handler.get_surface_object_id(box) < 0, "hit box becomes intangible")
	for frame in 8:
		box._tick()
		check(star.get_children().filter(func(node): return node.get_script() == box.STAR_MOTION).is_empty(), "contents wait through squash tick %d" % frame)
	check(box._state == 4, "eight squash ticks precede the spawn action")
	box._tick()
	check(not box.visible and box._state == 6, "yellow box disappears after spawning once")
	var motion = star.get_children().filter(func(node): return node.get_script() == box.STAR_MOTION)[0]
	motion.set_physics_process(false)
	motion.set_process(false)
	check(star.star_id == 4 and star.global_position.is_equal_approx(Vector3(0, 2.4, 0)), "star retains ID and spawns at logical box position after 40-unit bump")
	check(mario.play_mode == LibSM64Mario.PlayMode.PAUSED and not star._spawned, "star flight freezes Mario and disables collection")
	motion._tick()
	check(is_equal_approx(motion.position_sim.y, 2.86) and is_equal_approx(motion.velocity_y, 46.0), "first star tick uses velocity 50 and gravity minus four")
	for frame in 24:
		motion._tick()
	check(motion.phase == 0 and motion.position_sim.y < motion.home_y, "first arc crosses home after twenty-five movement ticks")
	motion._tick()
	check(motion.phase == 1 and motion.velocity_y == 19.0 and motion.gravity == -1.0, "second arc starts with velocity twenty and gravity minus one")
	var ticks := 0
	while motion.phase < 3 and ticks < 100:
		motion._tick()
		ticks += 1
	check(motion.phase == 3 and star._spawned, "star becomes collectible only after both arcs settle")
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "adapted star cutscene releases Mario")
	check(is_zero_approx(motion.position_sim.x) and is_zero_approx(motion.position_sim.z), "box star never flies to Mario or an unrelated marker")
	motion._tick()
	check(motion.spin == 0x7c0, "settled star slows rotation by native step")
	box.queue_free()
	star.queue_free()
	var cap_box = preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/WCBox.gd").new()
	cap_box.force_cap_enabled = true
	cap_box.mesh = mesh
	cap_box.position = Vector3(5, 2, 0)
	add_child(cap_box)
	cap_box.set_physics_process(false)
	cap_box.set_process(false)
	var spawned: Array = []
	cap_box.contents_spawned.connect(func(node): spawned.append(node))
	cap_box._spawn_obj()
	# Direct calls occur outside the state dispatcher; timer zero is next tick.
	cap_box._timer = 0
	for frame in 9:
		cap_box._tick()
	check(spawned.size() == 1 and spawned[0].cap == LibSM64.MARIO_WING_CAP, "cap box releases physical loot instead of granting a cap immediately")
	if not spawned.is_empty():
		spawned[0].set_physics_process(false)
		check(spawned[0]._timer == 0 and (int(mario.flags) & LibSM64.MARIO_WING_CAP) == 0, "breaking a cap box does not equip its contents")
		spawned[0].queue_free()
	for frame in 301:
		cap_box._tick()
	check(not cap_box.visible, "cap box remains hidden through native wait timer 300")
	cap_box._tick()
	check(not cap_box.visible and cap_box._state == 2, "wait action schedules restoration after timer exceeds 300")
	cap_box._tick()
	check(cap_box.visible and not cap_box._used, "cap box restores on action two timer zero")
	cap_box.queue_free()
	var original_save := SaveManager.active_save.duplicate(true)
	SaveManager.active_save = {"cap_switches": 0}
	var cap_scripts := [preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/WCBox.gd"), preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/MCBox.gd"), preload("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/VCBox.gd")]
	for kind in 3:
		var locked = cap_scripts[kind].new()
		locked.mesh = mesh
		locked.position = Vector3(10 + kind * 3, 2, 0)
		var detached := Node3D.new()
		add_child(detached)
		locked.cap_block_visual = detached
		add_child(locked)
		locked.set_physics_process(false)
		locked.set_process(false)
		check(locked.visible and not detached.visible and locked._state == 1, "locked box owns its display and hides the obsolete sibling")
		check(locked._empty_visual._branches[kind].visible and locked._empty_visual._branches.filter(func(branch): return branch.visible).size() == 1, "outline selects the cap color rather than yellow")
		check(handler.get_surface_object_id(locked) < 0 and not locked.is_in_group("libsm64_surface_objects"), "locked box has no native collision")
		var mark: Node3D = locked._empty_visual.get_node("Mesh0")
		var yaw: float = mark.rotation.y
		locked._tick()
		check(is_equal_approx(mark.rotation.y - yaw, TAU * 0x800 / 65536.0), "locked mark advances by original 0x800 per tick")
		if "--capture-caps" in OS.get_cmdline_user_args():
			var camera := Camera3D.new()
			add_child(camera)
			camera.global_position = locked.global_position + Vector3(1.1, 0.6, 1.8)
			camera.look_at(locked.global_position)
			camera.current = true
			var light := DirectionalLight3D.new()
			light.rotation_degrees = Vector3(-30, -20, 0)
			add_child(light)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/locked-cap-%d.png" % kind)
			camera.queue_free()
			light.queue_free()
		locked._cap_switch_changed(kind)
		check(locked.mesh == mesh and locked._empty_visual == null and handler.get_surface_object_id(locked) >= 0, "matching switch replaces outline with a solid collidable box")
		locked.queue_free()
		detached.queue_free()
	SaveManager.active_save = original_save
	await get_tree().process_frame
	mario.delete()
	mario.queue_free()
	print("Boxes: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
