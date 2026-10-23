extends Node3D
class AudibleTree extends SM64Tree:
	var sounds: Array[int] = []
	func _play_tree_sound(sound: int) -> void:
		sounds.append(sound)
		super._play_tree_sound(sound)

var mario: LibSM64Mario
var tree: AudibleTree
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _ready() -> void:
	_run.call_deferred()

func tick(stick := Vector2.ZERO, a := false, z := false, b := false) -> void:
	var inputs := LibSM64MarioInputs.new()
	inputs.stick = stick
	inputs.cam_look = Vector2(0, 1)
	inputs.button_a = a
	inputs.button_z = z
	inputs.button_b = b
	var previous := mario._mario_interpolator.mario_state_current
	var output := tree.tick_mario(inputs)
	mario._mario_interpolator.mario_state_previous = previous
	mario._mario_interpolator.mario_state_current = output[0]
	mario._mario_interpolator.array_mesh_triangles_current = output[1]
	if mario._reset_interpolation_next_tick:
		mario._mario_interpolator.mario_state_previous = output[0]
		mario._reset_interpolation_next_tick = false
	mario._update_non_lerped_members_from_mario_state()

func grab(speed := 0.0, height := 2.0) -> void:
	tree._grab_cooldown = 0.0
	mario.action = LibSM64.ACT_FREEFALL
	mario.teleport(Vector3(0.5, height, 0))
	mario.face_angle = 0.0
	mario.forward_velocity = speed
	mario._mario_interpolator.mario_state_current.action = LibSM64.ACT_FREEFALL
	tree._try_grab()

func _run() -> void:
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native SM64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(200, 1, 200)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	collider.shape = shape
	body.add_child(collider)
	body.position.y = -0.5
	add_child(body)
	await get_tree().physics_frame
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position.y = 2.0
	add_child(mario)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	check(mario.id >= 0, "native Mario creates")
	tree = AudibleTree.new()
	add_child(tree)
	tree.set_physics_process(false)
	tree._mario = mario
	mario.action = LibSM64.ACT_IDLE
	mario._mario_interpolator.mario_state_current.action = LibSM64.ACT_IDLE
	mario.teleport(Vector3(0.5, 0, 0))
	tree._try_grab()
	check(not tree._latched, "walking or standing does not grab a tree")
	grab()
	check(tree._latched and mario.external_motion_controller == tree, "airborne contact acquires exclusive tree control")
	check(tree.sounds.count(LibSM64.SOUND_MARIO_WHOA) == 1, "each attachment requests the grab sound")
	check(is_equal_approx(tree._held_height, 2.0) and mario.global_position.is_equal_approx(Vector3(0, 2, 0)), "grab preserves height and centers Mario on trunk")
	for frame in 14:
		tick()
	check(tree._state == SM64Tree.State.HOLD, "short grab finishes into holding")
	check(mario.anim_id == LibSM64.MarioAnimID.MARIO_ANIM_IDLE_ON_POLE, "native geometry uses actual idle-on-pole animation")
	check(mario.global_position.is_equal_approx(Vector3(0, 2, 0)), "native ticks do not apply gravity while attached")
	check(not mario._mario_interpolator.array_mesh_triangles_current[0].is_empty(), "native tick still produces Mario geometry")
	var y := tree._held_height
	tree._leaf_timer = 3
	var climb_sounds := tree.sounds.count(LibSM64.SOUND_ACTION_CLIMB_UP_TREE)
	tick(Vector2(0, -1))
	tick(Vector2(0, -1))
	check(is_equal_approx(tree._held_height - y, 0.08), "full-stick climb moves eight SM64 units per tick")
	check(mario.anim_id == LibSM64.MarioAnimID.MARIO_ANIM_CLIMB_UP_POLE, "climb uses native climbing animation")
	check(tree.sounds.count(LibSM64.SOUND_ACTION_CLIMB_UP_TREE) == climb_sounds + 1, "climbing starts its sound regardless of the leaf timer phase")
	for frame in 30:
		tick(Vector2(0, -1))
	check(is_equal_approx(tree._held_height, 4.0), "tree top is hitbox height minus 100 SM64 units")
	for frame in 25:
		tick(Vector2(0, -1))
	check(tree._state == SM64Tree.State.TOP and mario.anim_id == LibSM64.MarioAnimID.MARIO_ANIM_HANDSTAND_IDLE, "strong up input transitions to handstand at top")
	check(is_equal_approx(mario.global_position.y, 5.74), "handstand applies original 174-unit animation translation")
	tick(Vector2(1, 0), true)
	check(not tree._latched and mario.external_motion_controller == null, "top jump releases tree control")
	check(mario.action == LibSM64.ACT_TOP_OF_POLE_JUMP and mario.velocity.y > 0, "top jump resumes native airborne behavior")
	var leap_pose := mario._mario_interpolator.mario_state_current
	check(absf(leap_pose.velocity.x) > 0.1, "stick steers the top leap on its first airborne tick")
	check(is_equal_approx(leap_pose.velocity.y, 58.0 / LibSM64.scale_factor / SM64Tree.STEP), "holding A preserves full top-leap ascent on release tick")
	var held_input := LibSM64MarioInputs.new()
	held_input.cam_look = Vector2(0, 1)
	held_input.stick = Vector2(0, -1)
	held_input.button_a = true
	var held_pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, held_input)[0]
	check(Vector2(held_pose.velocity.x - leap_pose.velocity.x, held_pose.velocity.z - leap_pose.velocity.z).length() > 0.5 and held_pose.velocity.y > 10.0, "native airborne controls allow steering while A stays held")
	held_input.button_a = false
	var released_pose: LibSM64MarioState = LibSM64.mario_tick(mario.id, held_input)[0]
	check(released_pose.velocity.y < held_pose.velocity.y * 0.5, "releasing A early cuts the top-leap height")
	grab(6.0, 4.0)
	check(tree._state == SM64Tree.State.GRAB_FAST, "fast approach selects spinning grab")
	for frame in 26:
		tick()
	check(tree._state == SM64Tree.State.HOLD, "fast grab decays yaw and settles into holding")
	var yaw := tree._yaw
	y = tree._held_height
	var slide_sounds := tree.sounds.count(LibSM64.SOUND_MOVING_SLIDE_DOWN_TREE)
	tick(Vector2(0, 1))
	check(is_equal_approx(y - tree._held_height, 0.005) and tree._yaw > yaw, "down input accelerates original spiral slide")
	for frame in 31:
		tick(Vector2(0, 1))
	check(tree.sounds.count(LibSM64.SOUND_MOVING_SLIDE_DOWN_TREE) == slide_sounds + 32, "slide sound is refreshed on every sliding tick")
	check(tree._yaw_velocity == 4096.0, "spiral slide reaches original yaw velocity cap")
	tick(Vector2.ZERO, false, true)
	check(not tree._latched and mario.action == LibSM64.ACT_SOFT_BONK, "Z drops off the trunk")
	grab()
	for frame in 14:
		tick()
	yaw = tree._yaw
	tick(Vector2.ZERO, true)
	check(not tree._latched and absf(angle_difference(yaw + PI, mario.face_angle)) < 0.02, "side jump turns away from the tree")
	check(mario.action == LibSM64.ACT_WALL_KICK_AIR, "side jump uses native wall-kick action")
	grab()
	for frame in 14:
		tick()
	tick(Vector2.ZERO, false, false, true)
	check(tree._latched, "B does not release the tree, matching decomp controls")
	var other := SM64Tree.new()
	add_child(other)
	other.set_physics_process(false)
	other._mario = mario
	other._try_grab()
	check(not other._latched and mario.external_motion_controller == tree, "overlapping trees cannot take an attached Mario")
	other.queue_free()
	tree._state = SM64Tree.State.CLIMB
	Input.action_press(mario.mario_inputs_stick_up)
	var old_pose := mario._mario_interpolator.mario_state_current
	mario._physics_time_since_last_tick = 0.0
	y = tree._held_height
	mario._physics_process(1.0 / 60.0)
	check(is_equal_approx(tree._held_height, y), "60 Hz physics waits for the native 30 Hz tick")
	mario._physics_process(1.0 / 60.0)
	check(is_equal_approx(tree._held_height, y + 0.08), "Mario tick delegates movement to the tree exactly once")
	check(mario._mario_interpolator.mario_state_previous == old_pose, "tree movement preserves the previous native pose for interpolation")
	var smooth := mario._mario_interpolator.interpolate_mario_state(0.5)
	check(is_equal_approx(smooth.position.y, y + 0.04), "Mario interpolation samples halfway between tree poses")
	Input.action_release(mario.mario_inputs_stick_up)
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	y = tree._held_height
	mario._physics_process(1.0 / 30.0)
	check(is_equal_approx(tree._held_height, y), "pausing Mario also pauses tree climbing")
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	tree._release(LibSM64.ACT_FREEFALL)
	grab(0.0, 4.0)
	for frame in 45:
		tick(Vector2(0, -1))
	check(tree._state == SM64Tree.State.TOP, "top remains stable with up held")
	for frame in 20:
		tick(Vector2(0, 1))
	check(tree._state == SM64Tree.State.HOLD and mario.anim_id == LibSM64.MarioAnimID.MARIO_ANIM_IDLE_ON_POLE, "down reverses the handstand transition back to holding")
	tree._release(LibSM64.ACT_FREEFALL)
	grab(0.0, 0.1)
	for frame in 14:
		tick()
	for frame in 10:
		if tree._latched:
			tick(Vector2(0, 1))
	check(not tree._latched and mario.action == LibSM64.ACT_IDLE, "sliding to the ground releases into native standing")
	grab()
	for frame in 14:
		tick()
	var ceiling := StaticBody3D.new()
	var ceiling_shape := CollisionShape3D.new()
	var ceiling_box := BoxShape3D.new()
	ceiling_box.size = Vector3(4, 0.2, 4)
	ceiling_shape.shape = ceiling_box
	ceiling.add_child(ceiling_shape)
	ceiling.position.y = 4.0
	add_child(ceiling)
	await get_tree().physics_frame
	tree._held_height = 3.0
	tick()
	check(tree._latched and is_equal_approx(mario.global_position.y, 2.3), "ceiling collision preserves original 160-unit head clearance")
	ceiling.queue_free()
	await get_tree().physics_frame
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(0.2, 5, 4)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	wall.position = Vector3(0.35, 2.5, 0)
	add_child(wall)
	await get_tree().physics_frame
	tick()
	check(not tree._latched and mario.action == LibSM64.ACT_SOFT_BONK, "wall collision releases Mario instead of pinning him inside geometry")
	wall.queue_free()
	await get_tree().physics_frame
	grab()
	for frame in 14:
		tick()
	var position := mario.global_position
	var controller := tree
	tree.queue_free()
	await get_tree().process_frame
	check(mario.external_motion_controller == null, "removing a tree releases its Mario controller")
	check(mario.action == LibSM64.ACT_FREEFALL and mario.global_position.is_equal_approx(position), "tree removal safely returns Mario to native falling")
	check(not is_instance_valid(controller), "tree is removed without retaining its controller")
	mario.delete()
	print("TREE REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
