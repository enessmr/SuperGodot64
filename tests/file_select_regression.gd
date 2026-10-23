extends SceneTree

var checks := 0
var failures := 0
var selected: Array[String] = []

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func settle(frames: int = 4) -> void:
	for frame in frames:
		await physics_frame
		await process_frame

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Run file_select_regression with XDG_DATA_HOME set to an isolated /tmp directory.")
		quit(1)
		return
	# Run with an isolated XDG_DATA_HOME so real player saves are untouched.
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	var saves := root.get_node("SaveManager")
	saves.delete_file("a")
	saves.delete_file("c")
	saves.delete_file("d")
	check(saves.save_file("b", {"empty": false, "stars": 7, "coins": 12, "lives": 9, "course_stars": {1: [1, 2]}}), "test save written")
	var menu = load("res://assets/file_select/file_select.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	menu.file_selected.connect(func(slot: String): selected.append(slot))
	await settle()
	check(menu.mouse_shape.disabled, "mouse shape starts disabled")
	var camera: Camera3D = menu.get_node("Camera3D")
	for slot in ["A", "B", "C", "D"]:
		var area: Area3D = menu.get_node("ButtonFile" + slot + "/FileInteraction")
		var screen := camera.unproject_position(area.global_position)
		menu._pointer_position = screen
		await settle()
		check(menu.mouse_shape.disabled and selected.is_empty(), "hovering file " + slot + " does not select")
		var sphere_query := PhysicsShapeQueryParameters3D.new()
		sphere_query.shape = menu.mouse_shape.shape
		sphere_query.transform = menu.mouse_collision.global_transform
		sphere_query.collision_mask = menu.BUTTON_LAYER
		sphere_query.collide_with_areas = true
		sphere_query.collide_with_bodies = false
		var hits: Array = PhysicsSpaceQuery3D.intersect_shape(camera, sphere_query)
		check(hits.size() == 1 and hits[0].collider == area, "cursor projection overlaps exactly file " + slot)
	var blank_event := InputEventMouseButton.new()
	blank_event.button_index = MOUSE_BUTTON_LEFT
	blank_event.pressed = true
	blank_event.position = Vector2(5, 5)
	menu._input(blank_event)
	await settle(2)
	check(not menu.mouse_shape.disabled and selected.is_empty(), "LMB enables the collision shape without selecting empty space")
	blank_event.pressed = false
	menu._input(blank_event)
	await settle()
	check(menu.mouse_shape.disabled, "release disables the mouse shape")
	# Keyboard/controller action uses the same collider at the pointed file.
	var b_area: Area3D = menu.get_node("ButtonFileB/FileInteraction")
	menu._pointer_position = camera.unproject_position(b_area.global_position)
	var confirm := InputEventAction.new()
	confirm.action = &"libsm64_mario_inputs_button_a"
	confirm.pressed = true
	menu._input(confirm)
	while not menu._loading:
		await settle(1)
	while menu._selection_frame < 8:
		await settle(1)
	menu.set_physics_process(false)
	var original_scale: Vector3 = menu._selection_origin.basis.get_scale()
	var grown_scale: Vector3 = menu._selected_button.basis.get_scale()
	check(grown_scale.x > original_scale.x * 1.1 and grown_scale.y > original_scale.y * 1.1, "chosen file grows on both axes during its flip")
	if "--capture-file-selection" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/file-selection-midpoint.png")
	while menu._selection_frame < 16:
		menu._tick_selection()
	var projected := Rect2()
	var found := false
	for mesh: MeshInstance3D in menu._selected_button.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var bounds := mesh.mesh.get_aabb()
		for corner in 8:
			var point := bounds.position + Vector3(bounds.size.x if corner & 1 else 0.0, bounds.size.y if corner & 2 else 0.0, bounds.size.z if corner & 4 else 0.0)
			var screen := camera.unproject_position(mesh.to_global(point))
			projected = projected.expand(screen) if found else Rect2(screen, Vector2.ZERO)
			found = true
	var view := root.get_visible_rect()
	check(found and projected.size.x >= view.size.x * 0.99 and projected.size.y >= view.size.y * 0.99, "chosen file reaches fullscreen size before the white fade")
	check(is_equal_approx(menu._selected_button.basis.get_scale().x / original_scale.x, menu._selection_full_stretch.x) and is_equal_approx(menu._selected_button.basis.get_scale().y / original_scale.y, menu._selection_full_stretch.y), "selection ends at the calculated aspect-aware scale")
	menu.set_physics_process(true)
	await settle(80)
	check(selected == ["b"], "A input selects file B once")
	check(saves.active_slot == "b" and saves.active_save.stars == 7, "selected save becomes active")
	check(current_scene != null and current_scene.scene_file_path == "res://assets/peach_castle.tscn", "selection loads castle exterior")
	if current_scene != null and current_scene.has_node("LibSM64Mario"):
		var mario: LibSM64Mario = current_scene.get_node("LibSM64Mario")
		check(mario.id >= 0, "castle creates native Mario")
		check(mario.lives == 4 and mario.stars_collected == 7 and mario.coin_count == 12, "castle applies saved progress and starts the session with four lives")
		check(mario.global_position.distance_to(Vector3(-11.830746, -10.412609, 69.338745)) < 5.0, "Mario spawns at exterior start")
	check(saves.select_file("c") and not saves.active_save.empty, "empty slot starts a new game")
	check(saves.active_save.stars == 0 and saves.active_save.lives == 4, "new game has default progress")
	# Return to the menu and exercise real LMB selection of an empty file.
	var exterior := current_scene
	exterior.queue_free()
	current_scene = null
	await process_frame
	menu = load("res://assets/file_select/file_select.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	menu.file_selected.connect(func(slot: String): selected.append(slot))
	await settle()
	camera = menu.get_node("Camera3D")
	var d_area: Area3D = menu.get_node("ButtonFileD/FileInteraction")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(d_area.global_position)
	menu._input(click)
	await settle(80)
	check(selected == ["b", "d"], "LMB selects the pointed file exactly once")
	check(current_scene.scene_file_path == "res://assets/peach_castle.tscn" and saves.active_slot == "d", "LMB also enters castle with selected slot")
	check(not saves.active_save.empty and saves.active_save.stars == 0, "clicking an empty file creates a new save")
	print("File select: %d checks, %d failures" % [checks, failures])
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	quit(1 if failures else 0)
