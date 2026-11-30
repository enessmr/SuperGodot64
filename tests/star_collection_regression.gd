extends Node3D
const STAR = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn")
const RIG = preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.tscn")
var checks := 0
var failures := 0
var mario: LibSM64Mario
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func step(count := 1) -> void:
	for frame in count:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
func close_save_prompt() -> void:
	for child in get_tree().root.get_children():
		if child.get_script() == preload("res://assets/save_confirmation.gd"):
			var confirm := InputEventAction.new()
			confirm.action = &"ui_accept"
			confirm.pressed = true
			check(child.OPTIONS.size() == 4 and child.OPTIONS[3] == "SAVE & EXIT GAME", "save prompt uses the Render96ex four-option text")
			child._ticks = 0
			child._input(confirm)
			check(not child._closed, "save prompt ignores confirmation during its opening delay")
			var down := InputEventAction.new()
			down.action = &"libsm64_mario_inputs_stick_down"
			down.pressed = true
			for press in 4:
				child._input(down)
			check(child._selected == 3, "save prompt selection stops at the fourth choice")
			child._selected = 2
			child._ticks = 11
			child._input(confirm)

func star_at_player(stay := true) -> PowerStar3D:
	var star := STAR.instantiate() as PowerStar3D
	star.spawn_with_animation = false
	star.no_exit = stay
	star.position = mario.global_position
	add_child(star)
	star.set_physics_process(false)
	return star
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Use isolated XDG_DATA_HOME under /tmp for this test.")
		get_tree().quit(1)
		return
	SaveManager.select_file("a")
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native ROM initializes")
	var terrain := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	terrain.mesh = box
	terrain.position.y = -0.5
	add_child(terrain)
	terrain.add_to_group("libsm64_static_surfaces")
	var surfaces := LibSM64StaticSurfacesHandler.new()
	add_child(surfaces)
	surfaces.load_static_surfaces()
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	add_child(mario)
	mario.create()
	mario.set_process(false)
	mario.set_physics_process(false)
	var rig := RIG.instantiate()
	mario.add_child(rig)
	mario.camera = rig
	step(5)
	mario.action = LibSM64.ACT_IDLE
	var star := star_at_player()
	star._try_collect(mario)
	check(star._is_collected and mario._collecting_star, "ground pickup starts without a camera marker")
	var dialog := preload("res://assets/sm64_dialog.gd").new()
	add_child(dialog)
	check(not dialog.show_message(mario, "Interrupting dialogue"), "dialogue cannot interrupt a native star collection")
	check(mario.play_mode == LibSM64Mario.PlayMode.NORMAL, "rejected dialogue leaves Mario's simulation running")
	var eye_before_tick: Vector3 = rig._current_view.position
	step()
	var pose := mario._mario_interpolator.mario_state_current
	var to_eye := eye_before_tick - pose.position
	to_eye.y = 0.0
	var mario_front := Vector3(-cos(pose.face_angle), 0, sin(pose.face_angle))
	check(mario_front.dot(to_eye.normalized()) > 0.999, "Mario faces the camera position rather than its viewing direction")
	check(mario.action == LibSM64.ACT_STAR_DANCE_NO_EXIT and star._dance_frame == 1, "ground dance begins on first native tick")
	check(is_instance_valid(star._celebration) and is_equal_approx(star._celebration.global_position.y, 0.35), "celebration star starts 35 units above Mario")
	check(star._collection_trail.particles.size() == 1, "collection spawns its first sparkle on native dance tick one")
	var first_sparkle: SM64ParticleSystem.Particle = star._collection_trail.particles[0]
	var sparkle_start := first_sparkle.at
	var rng_calls := SM64RNG.calls
	check(rig._native_id == mario.id and rig._previous_view != rig._current_view, "native camera runs the star dance during collection")
	step()
	check(is_equal_approx(first_sparkle.at.y, sparkle_start.y - 0.15), "collection sparkle falls 15 native units per tick")
	var previous: Transform3D = star._celebration_history.previous[star._celebration]
	var current: Transform3D = star._celebration_history.current[star._celebration]
	star._celebration_history.render(0.5)
	check(star._celebration.global_transform.is_equal_approx(previous.interpolate_with(current, 0.5)), "celebration star smoothly interpolates its orbit without changing native poses")
	step(37)
	check(not star._collection_trail.particles.has(first_sparkle), "collection sparkle expires using native ticks without render frames")
	check(star._collection_trail.particles.size() == 9, "collection sparkles stop spawning after native frame 35")
	check(LibSM64.get_mario_hand_state(mario.id) != LibSM64.MARIO_HAND_PEACE_SIGN, "peace sign is not forced before frame 40")
	step()
	check(star._dance_frame == 40 and LibSM64.get_mario_hand_state(mario.id) == LibSM64.MARIO_HAND_PEACE_SIGN, "native dance gives the peace sign at frame 40")
	step(2)
	check(star._dance_frame == 42 and mario._mario_interpolator.mario_state_current.anim_id == LibSM64.MARIO_ANIM_STAR_DANCE, "voice cue frame stays in the original star dance")
	star._celebration_history.render(0.5)
	check(star._celebration.global_transform.origin.is_finite(), "celebration interpolation handles its zero-scale transition")
	step(10)
	check(star._collection_trail.particles.is_empty(), "collection particle trail fully expires after the orbit")
	check(SM64RNG.calls == rng_calls, "collection particles do not consume gameplay RNG")
	rig._process(0.0)
	star._update_celebration(52)
	var star_to_eye: Vector3 = rig.camera.global_position - star._celebration.global_position
	star_to_eye.y = 0.0
	check((-star._celebration.global_basis.y).normalized().dot(star_to_eye.normalized()) > 0.999, "celebration star presents its eyes toward the actual camera")
	var eye_normals: PackedVector3Array = star.mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var eye_front := Vector3.ZERO
	for normal in eye_normals:
		eye_front += normal
	check((star._celebration.global_basis * eye_front).normalized().dot(star_to_eye.normalized()) > 0.95, "imported eye geometry faces the camera")
	step(28)
	check(star._dance_frame == 80 and mario._collecting_star, "dance reaches frame 80 without wall-clock delays")
	close_save_prompt()
	for frame in 100:
		step()
		if not mario._collecting_star:
			break
	check(not mario._collecting_star and mario.action == LibSM64.ACT_IDLE, "no-exit star plays native return animation and releases Mario")
	await get_tree().process_frame
	mario.teleport(Vector3(0, 3, 0))
	mario.action = LibSM64.ACT_FREEFALL
	step()
	var air_star := star_at_player()
	air_star._try_collect(mario)
	step()
	check(mario.action == LibSM64.ACT_FALL_AFTER_STAR_GRAB and air_star._dance_frame == 0, "air pickup falls using native star-grab action")
	var other := star_at_player()
	other._try_collect(mario)
	check(not other._is_collected, "second star cannot interrupt collection")
	other.queue_free()
	for frame in 180:
		step()
		if air_star._dance_frame > 0:
			break
	check(mario.action == LibSM64.ACT_STAR_DANCE_NO_EXIT and air_star._dance_frame > 0, "air pickup starts the dance only after landing")
	step(180)
	close_save_prompt()
	await get_tree().process_frame
	mario.water_level = 5.0
	mario.teleport(Vector3(0, 2, 0))
	mario.action = LibSM64.ACT_WATER_IDLE
	step()
	var water_star := star_at_player()
	water_star._try_collect(mario)
	step(61)
	check(mario.action == LibSM64.ACT_STAR_DANCE_WATER and water_star._dance_frame == 61, "underwater pickup uses water star dance")
	check(LibSM64.get_mario_hand_state(mario.id) != LibSM64.MARIO_HAND_PEACE_SIGN, "water peace sign waits until frame 62")
	step()
	check(LibSM64.get_mario_hand_state(mario.id) == LibSM64.MARIO_HAND_PEACE_SIGN, "water peace sign uses native frame 62")
	step(180)
	close_save_prompt()
	check(not mario._collecting_star and mario.action == LibSM64.ACT_WATER_IDLE, "water no-exit dance returns to swimming")
	await get_tree().process_frame
	mario.water_level = -1000
	mario.teleport(Vector3.ZERO)
	mario.action = LibSM64.ACT_IDLE
	step()
	var exit_star := star_at_player(false)
	exit_star._try_collect(mario)
	step(79)
	check(exit_star._exit_layer == null and mario.action == LibSM64.ACT_STAR_DANCE_EXIT, "normal star uses exit dance and waits 80 ticks before fading")
	step()
	check(exit_star._exit_layer != null and is_zero_approx(exit_star._exit_fade.color.a), "exit transition starts at frame 80")
	step(16)
	check(is_equal_approx(exit_star._exit_fade.color.a, 0.5) and mario._collecting_star, "exit transition lasts the original 32 ticks")
	check(is_equal_approx(exit_star._exit_fade.material.get_shader_parameter("progress"), 16.0 / 31.0), "Mario-silhouette wipe follows the original 32-frame radius interpolation")
	# Course-return integration is covered by totwc_regression.tscn.
	mario.delete()
	LibSM64Global.terminate()
	print("Star collection: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
