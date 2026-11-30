extends Node3D

const RIG = preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.tscn")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: " + message)
	else:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 1.0
	add_child(environment)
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
	add_child(mario)
	var rig := RIG.instantiate()
	mario.add_child(rig)
	mario.camera = rig
	mario.create()
	check(not mario.use_luigi_visual and not mario._luigi_voice_installed, "new games start as Mario with the native Peach voice cue")
	mario.set_process(false)
	mario.set_physics_process(false)
	rig.set_process(false)
	rig.set_physics_process(false)
	var intro := NewGameIntro.new()
	add_child(intro)
	intro.play(mario)
	intro.set_process(false)
	check(intro.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF and rig.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "manual intro and camera interpolation do not receive a second Godot pass")
	check((-Basis(Vector3.UP, mario.face_angle).x).dot(intro._door_direction) > 0.999, "intro faces Mario toward the castle using local -X")
	check(mario.external_motion_controller == intro, "intro owns native tick clock")
	check((int(LibSM64.mario_intro_state(mario.id, 0)) & 0x40000000) == 0, "Mario enters decomp intro action")
	var previous_path := scene_file_path
	scene_file_path = "res://assets/peach_castle.tscn"
	CustomGlobals.new_game_intro = true
	CustomGlobals.apply_scene_entry(mario)
	check((int(LibSM64.mario_intro_state(mario.id, 0)) & 0x40000000) == 0, "deferred castle entry preserves native intro action")
	scene_file_path = previous_path
	for frame in 65:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(is_instance_valid(intro._letter), "Peach letter appears at frame 65")
	check(mario.action == LibSM64.ACT_INTRO_CUTSCENE, "letter preserves native intro action")
	check(intro._peach.global_position.distance_to(rig.camera.global_position) < 3, "Peach is placed in front of intro camera")
	var letter = intro._letter
	check(letter.frame == 1, "letter begins its timed fade")
	check(letter.view.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR, "parchment remains linearly filtered")
	check(letter.text_view.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "only pixel letter text uses nearest filtering")
	check(letter.signature_view.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR, "handwritten signature remains linearly filtered")
	var peach = intro._peach
	peach.tick_blink(96)
	check(peach.anim_state == 2, "Peach enters mostly-closed eye case on decomp blink tick")
	peach.tick_blink(98)
	check(peach.anim_state == 3 and peach.eye_materials[0].get_shader_parameter("actor_texture").resource_path.ends_with("peach_eye_closed.rgba16.png"), "Peach blink selects closed-eye texture")
	peach.tick_blink(110)
	check(peach.anim_state == 1, "Peach returns to normal mostly-open eyes")
	peach.tick_blink(65)
	var eyes_clamp := true
	for material in peach.eye_materials:
		eyes_clamp = eyes_clamp and not material.get_shader_parameter("wrap_s") and not material.get_shader_parameter("wrap_t")
	check(eyes_clamp, "Peach face UV borders clamp instead of repeating over her skin")
	var lakitu_clamps := true
	for material in intro._lakitu.materials:
		lakitu_clamps = lakitu_clamps and not material.get_shader_parameter("wrap_s") and not material.get_shader_parameter("wrap_t")
	check(lakitu_clamps, "every Lakitu surface disables texture repeat")
	check(intro._cloud_parts.all(func(part): return part.mesh is QuadMesh and (part.mesh.material as StandardMaterial3D).billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED), "cloud uses the original camera-facing mist quads")
	for frame in 50:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	if OS.get_environment("SM64_INTRO_PREVIEW") == "1":
		intro._process(0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sm64-intro-letter.png")
	for frame in 221:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(intro._letter == null, "letter closes automatically without input")
	for frame in 34:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	check(intro._camera_started and intro._camera_fly_frame == 0, "35-frame FOV reset precedes Lakitu flyover")
	var seen_jump := false
	var largest_door_orbit_step := 0.0
	for frame in 1070:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		if frame >= 1020:
			largest_door_orbit_step = maxf(largest_door_orbit_step, (intro._previous_pose.eye as Vector3).distance_to(intro._current_pose.eye))
		if frame == 200:
			var previous: Dictionary = intro._previous_pose
			var current: Dictionary = intro._current_pose
			intro.render_intro(0.5)
			check(rig.camera.global_position.distance_to((previous.eye as Vector3).lerp(current.eye, 0.5)) < 0.0001, "camera renders halfway between native tick poses")
			check(intro._lakitu.global_position.distance_to((previous.lakitu.transform as Transform3D).origin.lerp(current.lakitu.transform.origin, 0.5)) < 0.0001, "Lakitu motion interpolates with the camera")
			check(intro._cloud_parts[0].global_position.distance_to((previous.clouds[0] as Transform3D).origin.lerp(current.clouds[0].origin, 0.5)) < 0.0001, "cloud motion interpolates between native ticks")
			check((current.eye as Vector3).distance_to(previous.eye) > 0.00001, "interpolation test spans two distinct camera samples")
			intro.render_intro(1.0)
		seen_jump = seen_jump or (int(LibSM64.mario_intro_state(mario.id, 0)) & 255) == 3
	check(largest_door_orbit_step < 0.5, "final orbit reaches the rear view without a camera cut")
	check(seen_jump, "native pipe exit runs during flyover")
	check(is_instance_valid(intro._dialog), "Lakitu tutorial appears at pipe frame 250")
	check(mario.action == LibSM64.ACT_INTRO_CUTSCENE, "Lakitu dialog preserves intro action and timers")
	check(mario.play_mode == LibSM64Mario.PlayMode.DIALOG, "tutorial waits for player input while the world stays active")
	var dialog = intro._dialog
	dialog.set_process(false)
	for frame in 300:
		if not is_instance_valid(dialog):
			break
		dialog._confirm = true
		dialog._tick()
		if dialog.state == dialog.State.CLOSED:
			break
	await get_tree().process_frame
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "closing tutorial resumes Mario")
	for frame in 19:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	var door_side: Vector3 = rig.camera.global_position - mario.global_position
	door_side.y = 0.0
	check(door_side.normalized().dot(intro._door_direction) < -0.999, "Lakitu finishes behind Mario facing the castle door")
	check(is_equal_approx(door_side.length(), 3.53), "rear shot keeps Mario at a readable camera distance")
	var final_eye: Vector3 = rig.camera.global_position
	var final_basis: Basis = rig.camera.global_basis
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	check(rig.camera.global_position.distance_to(final_eye) < 0.0001 and rig.camera.global_basis.is_equal_approx(final_basis), "cutscene handoff preserves final camera transform exactly")
	check(rig._native_id == mario.id and (rig._current_view.position as Vector3).distance_to(final_eye) < 0.0001, "native camera history is seeded from the cutscene endpoint")
	rig.set_process(true)
	rig._on_mario_tick()
	rig.set_process(false)
	check((rig._current_view.position as Vector3).distance_to(final_eye) < 0.5, "first gameplay camera tick approaches smoothly instead of jumping to spawn")
	mario._tick()
	mario._update_non_lerped_members_from_mario_state()
	check(mario.external_motion_controller == null and not rig._intro_playing, "camera and Mario return to gameplay")
	check(mario.action == LibSM64.ACT_IDLE, "native intro finishes in idle")
	check(not SaveManager.file_exists("d"), "entire intro leaves slot unsaved")
	mario.delete()
	LibSM64Global.terminate()
	print("New intro: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
