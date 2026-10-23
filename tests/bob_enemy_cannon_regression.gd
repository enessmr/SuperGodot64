extends Node
const KING = preload("res://assets/bob_objects/king_bobomb.gd")
var checks := 0
var failures := 0
var level: Node3D
var mario: LibSM64Mario
var handler: LibSM64SurfaceObjectsHandler
var frames := 0
var stage := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	SaveManager.set_rom_from_picker("res://Super Mario 64 (USA).z64")
	CustomGlobals.selected_star_id = 1
	_boot.call_deferred()
func _boot() -> void:
	level = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	get_tree().root.add_child(level)
	get_tree().current_scene = level
func _physics_process(_delta: float) -> void:
	frames += 1
	if stage == 0 and frames > 15 and level != null and level.battlefield_objects != null:
		mario = level.get_node("LibSM64Mario")
		handler = level.find_child("LibSM64SurfaceObjectsHandler", true, false)
		for node in [level] + level.find_children("*", "", true, false):
			node.set_physics_process(false)
			node.set_process(false)
		var floor_mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(100, 1, 100)
		floor_mesh.mesh = box
		floor_mesh.position.y = 69.5
		level.add_child(floor_mesh)
		handler.load_surface_object(floor_mesh)
		stage = 1
		frames = 0
	elif stage == 1 and frames > 2:
		stage = 2
		_run_king()
		_run_cannons()
		_run_chomp()
		_run_actual_cannon_entry()
		print("Bob enemy/cannon regression: %d checks, %d failures" % [checks, failures])
		get_tree().quit(1 if failures else 0)
func native_tick(input: LibSM64MarioInputs) -> void:
	var output := LibSM64.mario_tick(mario.id, input)
	mario._mario_interpolator.mario_state_previous = mario._mario_interpolator.mario_state_current
	mario._mario_interpolator.mario_state_current = output[0]
	mario._update_non_lerped_members_from_mario_state()
	mario._face_angle = output[0].face_angle
func _run_king() -> void:
	var king: Node3D = level.battlefield_objects.king
	king.global_position = Vector3(-8, 70, 0)
	king.home = king.global_position
	king.heading = 0
	king.state = 2
	king.talking = false
	king.floor_initialized = true
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	mario.teleport(king.global_position + Vector3(0, 0, -1.2))
	mario.action = LibSM64.ACT_IDLE
	mario.face_angle = PI / 2
	check(king.can_grab(mario), "King can be grabbed from behind at the original 137-unit combined radius")
	mario.face_angle = -PI / 2
	check(not king.can_grab(mario), "Pickup requires Mario to face King")
	mario.face_angle = PI / 2
	mario.teleport(king.global_position + Vector3(0, 1.01, -1.2))
	check(not king.can_grab(mario), "Pickup rejects Mario above the 100-unit boss cylinder")
	mario.teleport(king.global_position + Vector3(0, 0, -1.38))
	check(not king.can_grab(mario), "Pickup rejects Mario beyond the hitbox")
	mario.teleport(king.global_position + Vector3(1.2, 0, 0))
	mario.face_angle = 0
	check(king.can_grab(mario), "Side pickup outside King's front cone works")
	check(not king._can_capture_mario(mario.global_position - king.global_position), "King cannot capture Mario from his side")
	mario.teleport(king.global_position + Vector3(0, 0, 1.2))
	check(not king.can_grab(mario) and king._can_capture_mario(mario.global_position - king.global_position), "King wins the grab only in his front cone")
	mario.teleport(king.global_position + Vector3(0, 0, -1.2))
	mario.face_angle = PI / 2
	var event := InputEventAction.new()
	event.action = mario.mario_inputs_button_b
	event.pressed = true
	king._input(event)
	check(king.held and mario.action == LibSM64.ACT_HOLD_HEAVY_IDLE, "Actual B input grabs King before native punch processing")
	check(mario.has_meta(BobOmb3D.OWNER_META), "King claims Mario's single carry slot")
	var input := LibSM64MarioInputs.new()
	input.stick = Vector2(0, -0.8)
	input.cam_look = Vector2(0, -1)
	for tick in 5:
		native_tick(input)
		king._physics_process(1.0 / 30.0)
	check(king.held and mario.action in [LibSM64.ACT_HOLD_HEAVY_IDLE, LibSM64.ACT_HOLD_HEAVY_WALKING], "Native heavy carry remains active while moving")
	input.stick = Vector2.ZERO
	input.button_b = true
	native_tick(input)
	input.button_b = false
	for tick in 12:
		king._physics_process(1.0 / 30.0)
		native_tick(input)
	check(king.held, "Heavy throw keeps King attached through frame twelve")
	king._physics_process(1.0 / 30.0)
	check(not king.held and king.state == 4 and not mario.has_meta(BobOmb3D.OWNER_META), "Heavy throw releases on frame thirteen and clears carry ownership")
	check(is_equal_approx(king.velocity.y, 0.5), "King uses native 50-unit upward throw speed")
	var hp: int = king.health
	king.global_position = king.home
	king.land_after_throw()
	check(king.health == hp - 1, "A summit landing removes one boss health point")
	king.state = 4
	king.global_position.y = king.home.y - 1.1
	king.land_after_throw()
	check(king.health == hp - 1 and king.state == 5, "Throwing King off the hill returns him without damage")
	mario.action = LibSM64.ACT_IDLE
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	# Native grab escape accepts A presses and fresh stick deflections, not B.
	king.global_position = king.home
	king.state = 3
	king.mario_grabbed = true
	king.capture_phase = 1
	king.capture_timer = 0
	king.mash_count = 0
	king.heading = PI / 2.0
	Input.action_press(mario.mario_inputs_button_b)
	king._tick()
	Input.action_release(mario.mario_inputs_button_b)
	check(king.mash_count == 0, "B does not count as a native grab-escape input")
	for i in 11:
		Input.action_press(mario.mario_inputs_button_a)
		king._tick()
		Input.action_release(mario.mario_inputs_button_a)
		if king.mario_grabbed:
			king._tick()
	check(not king.mario_grabbed and king.state == 2 and king.grab_cooldown == 35, "Eleven A taps escape King's hold with the original cooldown")
	check(is_equal_approx(mario.forward_velocity, 3.0) and is_equal_approx(mario.velocity.y, 3.0), "Escaping uses original 10/10 launch velocity")
	king.state = 3
	king.mario_grabbed = true
	king.capture_phase = 1
	king.capture_timer = 0
	king.mash_count = 0
	king.heading = PI / 2.0
	for i in 11:
		Input.action_press(mario.mario_inputs_stick_right)
		king._tick()
		Input.action_release(mario.mario_inputs_stick_right)
		if king.mario_grabbed:
			king._tick()
	check(not king.mario_grabbed and king.mash_count == 11, "Fresh stick deflections also escape King's hold")
	king.global_position = king.home
	king.state = 3
	king.mario_grabbed = true
	king.capture_phase = 0
	king.capture_timer = 0
	king.mash_count = 0
	king.heading = -PI / 2.0
	king.animation = 0
	mario.action = LibSM64.ACT_GRABBED
	for i in 200:
		king._tick()
		if not king.mario_grabbed:
			break
	check(not king.mario_grabbed and king.state == 1, "King completes his grab/carry/throw sequence and waits after releasing Mario")
	check(mario.action == LibSM64.ACT_THROWN_FORWARD and is_equal_approx(mario.forward_velocity, 15.0) and is_equal_approx(mario.velocity.y, 15.0), "King throws Mario with native 50/50 speeds and the thrown action")
	king.state = 2
	king.health = 1
	mario.teleport(king.home - Vector3.UP * 13.0)
	king._tick()
	check(king.state == 0 and king.health == 3 and king.global_position == king.home, "Leaving the summit resets King's encounter and health")
	mario.action = LibSM64.ACT_IDLE

func _run_cannons() -> void:
	for parameter in [0, 64, 128, 192]:
		var cannon := Cannon3D.new()
		cannon.always_open = true
		cannon.yaw_parameter = parameter
		cannon.mario = mario
		cannon.position = Vector3(parameter * 0.05, 74, 0)
		# Reproduce the existing upside-down authored roots.
		cannon.rotation = Vector3(PI, 0.7, 0)
		level.add_child(cannon)
		cannon.set_physics_process(false)
		cannon.set_process(false)
		cannon.pitch = 0
		cannon._update_visuals()
		check(cannon.base.global_basis.y.dot(Vector3.UP) > 0.999 and cannon.barrel.global_basis.y.dot(Vector3.UP) > 0.999, "Cannon model stays upright under a flipped parent")
		var angle: float = parameter * TAU / 256.0
		var forward := Vector3(-cos(angle), 0, sin(angle))
		check(cannon.launch_direction().dot(forward) > 0.999, "Cannon parameter yaw matches native launch direction")
		check(cannon.base.global_position.is_equal_approx(cannon.home - Vector3.UP * 3.4), "Idle cannon is recessed 340 units beneath the lid")
		check(not cannon.can_enter(cannon.home), "Cannon cannot grab Mario walking above the hole")
		check(not cannon.can_enter(cannon.home - Vector3.UP * 1.89), "Mario must descend into the actual cannon hitbox")
		check(cannon.can_enter(cannon.home - Vector3.UP * 1.91), "Mario enters when his feet overlap the recessed cylinder")
		check(not cannon.can_enter(cannon.home - Vector3.UP * 5.01), "Cannon does not grab Mario from below its hitbox")
		check(cannon.can_enter(cannon.home - Vector3.UP * 3.0 + Vector3.RIGHT * 1.86) and not cannon.can_enter(cannon.home - Vector3.UP * 3.0 + Vector3.RIGHT * 1.88), "Cannon entry uses the 150+37-unit radial boundary")
		cannon.pitch = PI / 4
		cannon._update_visuals()
		var expected_barrel := forward * sin(cannon.pitch) + Vector3.UP * cos(cannon.pitch)
		check(cannon.barrel.global_basis.y.dot(expected_barrel) > 0.999, "Source barrel tilts toward the firing direction")
		cannon.queue_free()
	var covered := Cannon3D.new()
	covered.course = 24
	covered.mario = mario
	covered.position = Vector3(0, 74, 10)
	level.add_child(covered)
	covered.set_physics_process(false)
	covered._bind_lid()
	check(covered.lid.mesh.get_faces().size() == 6 and is_zero_approx(covered.lid.mesh.get_aabb().size.y), "Cannon lid uses the original flat two-triangle collision")
	check(handler.get_surface_object_id(covered.lid) >= 0, "Closed lid registers native collision")
	covered.state = Cannon3D.State.OPENING
	covered.timer = 30
	var before := covered.lid.global_position
	covered._tick()
	check(covered.lid.global_position.is_equal_approx(before + Vector3(0, 0, 0.04)), "Lid slides along native world X after coordinate conversion")
	var water := WaterBombCannon3D.new()
	water.mario = mario
	water.rotation = Vector3(PI, 0.7, 0)
	water.position = Vector3(0, 70, -10)
	level.add_child(water)
	water.set_physics_process(false)
	water.set_process(false)
	mario.teleport(water.global_position + Vector3.RIGHT)
	water._physics_process(1.0 / 30.0)
	check(water.base.global_basis.y.dot(Vector3.UP) > 0.999, "Water cannon base is upright despite legacy flipped root")
	check(is_equal_approx(mario._mario_interpolator.mario_state_current.position.x, water.global_position.x + 1 + 1.2 / 2.2), "Water cannon uses native partial cylinder push without teleport jitter")
	var expected := Vector3(sin(water.yaw) * sin(water.pitch), cos(water.pitch), cos(water.yaw) * sin(water.pitch))
	check(water.barrel.global_basis.y.dot(expected) > 0.999, "Water cannon muzzle axis matches source pitch and yaw")
	mario.teleport(water.global_position + Vector3(1, 3.01, 0))
	var previous := mario.global_position
	water._physics_process(1.0 / 30.0)
	check(mario.global_position.is_equal_approx(previous), "Water cannon does not push outside its 300-unit vertical extent")

func _run_chomp() -> void:
	var chomp: ChainChomp3D = level.get_node("Objects/0x66_Chain_Chomp/ChainChomp3D")
	chomp.global_position = Vector3(25, 70, 0)
	chomp.pivot = chomp.global_position
	chomp._home_position = chomp.global_position
	chomp._floor_y = 70
	chomp.state = ChainChomp3D.State.CHAINED
	chomp.chain_active = true
	chomp.grounded = true
	chomp.speed = 0
	chomp.speed_y = 0
	chomp.yaw = 0
	chomp.timer = 0
	chomp.animation_frame = 0
	chomp.segments.fill(Vector3.ZERO)
	mario.teleport(chomp.global_position + Vector3(0, 0, 8))
	mario.action = LibSM64.ACT_IDLE
	for i in 40: chomp._tick()
	check(not chomp.lunging and chomp.timer == 30 and is_zero_approx(chomp.animation_frame), "Chomp waits for jaw frame zero before the final lunge delay")
	for i in 10: chomp._tick()
	check(not chomp.lunging, "Chomp does not lunge before the native forty-tick timer gate")
	chomp._tick()
	check(chomp.lunging and is_equal_approx(chomp.speed, 1.4) and is_equal_approx(chomp.speed_y, 0.2) and is_zero_approx(chomp.gravity), "Native lunge starts at 140/20 with zero gravity")
	for i in 12:
		chomp._tick()
		if chomp.recoil_size > 0: break
	check(is_zero_approx(chomp.speed) and chomp.recoil_size > 0, "Only a stretched tether stops the forward lunge")
	chomp._tick()
	var sign_before: float = signf(chomp.part_length)
	chomp._tick()
	check(sign_before * signf(chomp.part_length) < 0 and chomp.lunging, "Tether recoil alternates its signed segment lengths")
	check(is_zero_approx(chomp.gravity), "Normal lunge retains its native zero gravity through recoil")
	chomp.lunging = false
	chomp.speed = 0
	chomp.speed_y = 0
	chomp.grounded = true
	chomp.global_position = Vector3(25, 70, 0)
	chomp.pivot = chomp.global_position
	chomp.yaw = PI
	chomp._tick()
	check(is_equal_approx(chomp.speed, 0.1) and is_equal_approx(chomp.global_position.y, 70.16), "Turn hop uses 10/20 velocity and four units of gravity")
	var yaw_before: float = chomp.yaw
	chomp._tick()
	check(is_equal_approx(absf(wrapf(chomp.yaw - yaw_before, -PI, PI)), 400.0 * TAU / 65536.0) and chomp.timer == 0, "Airborne Chomp turns at 400 units and resets its wait timer")
	chomp.global_position = Vector3(25, 70, 0)
	mario.teleport(chomp.global_position + Vector3(1.9, 0, 0))
	mario.face_angle = 0
	mario.action = LibSM64.ACT_PUNCHING
	mario._flags |= LibSM64.MARIO_PUNCHING
	check(chomp._mario_attacks(), "Chomp's 2x-scaled hitbox recognizes contact beyond the old 80-unit radius")
	mario.teleport(chomp.global_position + Vector3(2.0, 0, 0))
	check(not chomp._mario_attacks(), "Chomp hitbox ends at 160+37 native units")
	check(is_equal_approx(chomp.get_node("Model").data.scale, 0.5), "Chomp display lists combine GEO_SCALE 0.25 with behavior scale two")
	check(chomp.balls[0].data.billboard_scale == 2, "Chain links use native doubled billboard size")

func _run_actual_cannon_entry() -> void:
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	var input := LibSM64MarioInputs.new()
	input.cam_look = Vector2(0, 1)
	for cannon in level.get_node("Objects").get_children():
		if not cannon is Cannon3D or not cannon.act_enabled:
			continue
		cannon._set_state(Cannon3D.State.IDLE)
		cannon._update_visuals()
		mario.teleport(cannon.home + Vector3.UP)
		mario.forward_velocity = 0
		mario.velocity = Vector3.ZERO
		mario.action = LibSM64.ACT_FREEFALL
		check(not cannon.can_enter(mario._mario_interpolator.mario_state_current.position), "Real cannon does not capture Mario before he falls into its opening")
		for frame in 120:
			native_tick(input)
			cannon._physics_process(1.0 / 30.0)
			if cannon.state != Cannon3D.State.IDLE:
				break
		check(cannon.state == Cannon3D.State.RISE, "Native Mario can actually fall into battlefield cannon %s (state=%d, offset=%s, action=%s, mode=%d)" % [cannon.name, cannon.state, str(mario._mario_interpolator.mario_state_current.position - cannon.home), mario.action_name, mario.play_mode])
		cannon._restore_player()
		cannon._set_state(Cannon3D.State.IDLE)
