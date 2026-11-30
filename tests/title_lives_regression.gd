extends Node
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
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	CustomGlobals.start_game()
	var first := LibSM64Mario.new()
	add_child(first)
	check(first.lives == 4, "new session starts at four")
	first.remove_lives(1)
	first.queue_free()
	await get_tree().process_frame
	var next := LibSM64Mario.new()
	add_child(next)
	check(next.lives == 3, "new Mario retains the death decrement")
	var saved := SaveManager.active_save.duplicate(true)
	SaveManager.active_save = {"lives": 4, "stars": 0}
	SaveManager.apply_to_mario(next)
	check(next.lives == 3, "course save hydration does not restore lives to four")
	SaveManager.active_save = saved
	next.add_lives(2)
	check(CustomGlobals.session_lives == 5, "1-Ups persist in session")
	next.lives = 0
	next.remove_lives(1)
	check(next.lives == -1, "decrement itself cannot launch a scene or reset lives")
	next.queue_free()
	CustomGlobals.title_game_over = true
	var title := preload("res://assets/title_screen/title_screen.tscn").instantiate()
	add_child(title)
	title.set_physics_process(false)
	title.set_process(false)
	title.head.set_process(false)
	check(title.game_over and not CustomGlobals.title_game_over, "title consumes game-over entry once")
	check(title.head.meshes.size() == 6, "all six original Goddard meshes load")
	title._animate_head(false)
	check(title.sequence == 1 and title.animation_frame == 1.0, "game-over begins at sequence one frame one")
	for tick in 165:
		title._animate_head(false)
	check(title.sequence == 0 and title.state == 4 and title.animation_frame == 69.0, "dizzy sequence changes to regular at frame 166")
	for tick in 180:
		title._tick_background()
	check(title.background_index == -2 and title.background_tiles.count(true) == 12, "game-over tiles hold through 180 ticks")
	title._tick_background()
	check(title.background_index == -1, "tile conversion arms on frame 180")
	for tick in 24:
		title._tick_background()
	check(title.background_index == 11 and title.background_tiles.count(true) == 0, "all twelve tiles convert in original order/timing")
	title.game_over = false
	title.state = 0
	title._animate_head(false)
	check(title.state == 2 and title.nods == 5, "regular head initializes native idle state")
	title.animation_frame = 809
	title._animate_head(false)
	check(title.animation_frame == 750 and title.nods == 4, "native nod cycle rewinds to 750")
	title.state = 5
	title.animation_frame = 660
	title._animate_head(true)
	check(title.state == 7 and title.still_timer == 150, "dragging settles to native cursor-follow state")
	title._animate_head(true)
	check(title.still_timer == 300, "continued drag extends still timer")
	title.head.pose(0, 660, true)
	for mesh: MeshInstance3D in title.head.meshes.values():
		check(mesh.mesh.get_surface_count() > 0, "head mesh has drawable material surfaces")
	for sequence in 2:
		for frame in [1, 69, 90, 165]:
			title.head.pose(sequence, frame, false)
			for star: Sprite3D in title.head.stars.values():
				# Billboard AABBs are inflated for rotation. Inspect the actual
				# generated triangles to measure the visible quad and its pivot.
				var faces := star.generate_triangle_mesh().get_faces()
				var bounds := AABB(faces[0], Vector3.ZERO)
				for point in faces:
					bounds = bounds.expand(point)
				check(is_equal_approx(bounds.size.x, 1.28) and is_equal_approx(bounds.size.y, 1.28), "star quad keeps native 128-unit dimensions with replacement textures")
				check(is_zero_approx(bounds.position.y), "star quad retains the original bottom-edge pivot")
			for name: String in title.head.star_lights:
				var light: DirectionalLight3D = title.head.star_lights[name]
				var star: Sprite3D = title.head.stars[name]
				var face_origin: Vector3 = title.head.poses[title.head.MAIN].origin * 0.01
				check(light.position.is_equal_approx(star.position), "light follows its star on both animation sequences")
				check((-light.basis.z).is_equal_approx((face_origin - star.position).normalized()), "star light points toward the animated face")
				check(light.visible and light.light_energy > 0.0 and light.light_color == (Color.RED if "RED" in name else Color.WHITE), "star supplies its original diffuse color")
	# Render several times between simulation ticks. Geometry, star positions,
	# and lights must move while the animation and spring simulation stand still.
	var face: MeshInstance3D = title.head.meshes["DYNOBJ_MARIO_FACE_SHAPE"]
	title.head.pose(0, 399, false)
	title.head.reset_interpolation()
	title.head.pose(0, 400, false)
	var simulation: Dictionary = title.head.current_poses.duplicate()
	var texture_tick: int = title.head.star_tick
	var springs: Array = title.head.springs.duplicate(true)
	title.head.render(0.0)
	var previous_vertices: PackedVector3Array = face.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	title.head.render(1.0)
	var current_vertices: PackedVector3Array = face.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	title.head.render(0.5)
	var middle_vertices: PackedVector3Array = face.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var moving_vertex := -1
	for index in current_vertices.size():
		if previous_vertices[index].distance_to(current_vertices[index]) > 0.0001:
			moving_vertex = index
			break
	check(moving_vertex >= 0, "successive native frames contain moving face geometry")
	if moving_vertex >= 0:
		check(not middle_vertices[moving_vertex].is_equal_approx(previous_vertices[moving_vertex]) and not middle_vertices[moving_vertex].is_equal_approx(current_vertices[moving_vertex]), "rendering a half-frame produces an intermediate face deformation")
	for name: String in title.head.stars:
		var previous: Transform3D = title.head.previous_poses[name]
		var current: Transform3D = simulation[name]
		var expected := previous.origin.lerp(current.origin, 0.5) * 0.01
		check(title.head.stars[name].position.is_equal_approx(expected), "stars interpolate between native positions")
		var light: DirectionalLight3D = title.head.star_lights[name]
		var center: Vector3 = title.head.poses[title.head.MAIN].origin * 0.01
		check(light.position.is_equal_approx(expected) and (-light.basis.z).is_equal_approx((center - expected).normalized()), "star light follows the interpolated source and face")
	check(title.head.current_poses == simulation and title.head.star_tick == texture_tick and title.head.springs == springs, "render frames never advance animation textures, springs, or simulation poses")
	title.head.pose(0, 401, false)
	check(title.head.previous_poses == simulation, "next simulation tick starts from its completed frame rather than its rendered midpoint")
	title.head.reset_interpolation()
	title.head.render(0.0)
	check(title.head.poses == title.head.current_poses, "reset snaps both endpoints to avoid an entry-frame jump")
	for size in [Vector2(640, 480), Vector2(1920, 1080), Vector2(2560, 1080), Vector2(800, 1200)]:
		var canvas: Transform2D = title.head.menu_transform_for_size(size)
		check(is_equal_approx(canvas.x.length(), canvas.y.length()), "title glyphs and cursor retain equal X/Y scale at every aspect ratio")
		var point := Vector2(213, 97)
		check((canvas.affine_inverse() * (canvas * point)).is_equal_approx(point), "cursor hit testing reverses the display transform")
	var released: Array[int] = [0]
	title.head.face_released.connect(func() -> void: released[0] += 1)
	var camera: Camera3D = title.get_node("Camera3D")
	title._tick_title_camera(true, false, false, false)
	check(is_equal_approx(title._camera_angles.y, 4.0) and title._camera_offset.x > 0.0, "C-left orbits the title camera by four native degrees")
	title._render_title_camera(0.0)
	check(camera.position.is_equal_approx(Vector3(0, 2, 20)), "camera interpolation begins at the previous title frame")
	title._render_title_camera(1.0)
	check(camera.position.x > 0.0 and (-camera.basis.z).is_equal_approx((title.CAMERA_FOCUS - camera.position).normalized()), "title camera orbits while looking at Mario")
	title._tick_title_camera(false, true, false, false)
	check(is_zero_approx(title._camera_angles.y), "C-right reverses the title camera orbit")
	for tick in 30:
		title._tick_title_camera(false, false, true, false)
	check(is_equal_approx(title._camera_angles.x, 80.0), "C-up stops at the native pitch limit")
	title._camera_angles = Vector2.ZERO
	title._camera_offset = Vector3(0, 0, title.CAMERA_DISTANCE)
	title._previous_camera_offset = title._camera_offset
	title._render_title_camera(1.0)
	for region in title.head.GRABBERS.size():
		var pair: Array = title.head.GRABBERS[region]
		var point := camera.unproject_position(pair[0] * 0.01)
		title.head.begin_drag(point, camera)
		check(title.head.drag_joint == pair[1][0], "each region can be picked at its own grab point")
		title.head.move_drag(point + Vector2(100000, -100000))
		title.head.tick_grabbers(false)
		var displacement: Vector3 = title.head.springs[region].offset
		var bounds: Vector3 = title.head.PULL_LIMITS[region]
		check(not displacement.is_zero_approx() and (displacement / bounds).length() <= 1.00001, "extreme mouse pulls stay inside this region's ellipsoid")
		var count: int = released[0]
		title.head.end_drag()
		title.head.tick_grabbers(false)
		check(released[0] == count + 1, "releasing A without R triggers the release sound")
		title.head.tick_grabbers(false)
		check(released[0] == count + 1, "a returning spring does not repeat its release sound")
	var point := camera.unproject_position(title.head.GRABBERS[3][0] * 0.01)
	title.head.begin_drag(point, camera)
	title.head.move_drag(point + Vector2(45, 25))
	title.head.tick_grabbers(true)
	title.head.end_drag()
	var pinned: Vector3 = title.head.springs[3].offset
	var count: int = released[0]
	title.head.tick_grabbers(true)
	check(released[0] == count and title.head.springs[3].offset == pinned, "releasing A while R is held preserves the pull and defers the sound")
	title.head.tick_grabbers(false)
	check(released[0] == count + 1, "releasing R after A starts recovery and plays the deferred sound")
	title.head.begin_drag(point, camera)
	title.head.move_drag(point + Vector2(-35, 25))
	title.head.tick_grabbers(true)
	count = released[0]
	title.head.tick_grabbers(false)
	check(released[0] == count, "releasing R first while A still grabs the region does not release it")
	title.head.end_drag()
	title.head.tick_grabbers(false)
	check(released[0] == count + 1, "releasing A after R plays the release sound once")
	# Let the springs settle before visual capture.
	for tick in 120:
		title.head.tick_grabbers(false)
	if "--capture-title" in OS.get_cmdline_user_args():
		CustomGlobals.transition.active = false
		CustomGlobals.transition.rect.hide()
		title.head.pose(0, 400, false)
		for light: DirectionalLight3D in title.head.star_lights.values():
			light.hide()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/mario-head-without-star-lights.png")
		for light: DirectionalLight3D in title.head.star_lights.values():
			light.show()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/mario-head-title.png")
	title.queue_free()
	await get_tree().process_frame
	CustomGlobals.start_game()
	check(CustomGlobals.session_lives == 4, "selecting a file begins a new four-life session")
	print("TITLE/LIVES: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
