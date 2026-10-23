extends Node3D

const BOMB = preload("res://assets/bob_omb_3d.tscn")
const EXPLOSION = preload("res://assets/bob_omb_explosion.tscn")
var checks := 0
var failures := 0
var mario: LibSM64Mario
var smoke_count := 0

func smoke(_at: Vector3) -> void:
	smoke_count += 1

func _ready() -> void:
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if value:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func bomb(at: Vector3, visual := false, yaw_offset := 0.0) -> BobOmb3D:
	var node: BobOmb3D = BOMB.instantiate() if visual else BobOmb3D.new()
	node.position = at
	node.model_yaw_offset = yaw_offset
	node.coin_scene = null
	add_child(node)
	node.set_physics_process(false)
	node.mario = mario
	return node

func tick(node: BobOmb3D, count := 1) -> void:
	for i in count:
		node._physics_process(1.0 / 30.0)

func native_carry_tick(node: BobOmb3D, inputs: LibSM64MarioInputs) -> void:
	var output := LibSM64.mario_tick(mario.id, inputs)
	mario._mario_interpolator.mario_state_previous = mario._mario_interpolator.mario_state_current
	mario._mario_interpolator.mario_state_current = output[0]
	mario._update_non_lerped_members_from_mario_state()
	mario._face_angle = mario._mario_interpolator.mario_state_current.face_angle
	tick(node)

func _run() -> void:
	var globals := LevelGlobals.new()
	globals.no_music = true
	add_child(globals)
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64"), "ROM loads")
	check(LibSM64Global.init(), "libsm64 initializes")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(100, 1, 100)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	await get_tree().physics_frame
	await get_tree().physics_frame
	mario = LibSM64Mario.new()
	mario.name = "LibSM64Mario"
	mario.position = Vector3(0, 0, 3)
	add_child(mario)
	var hop := Marker3D.new()
	hop.name = "HeldObjectPos"
	hop.position = Vector3(-0.6528268, 0.807003, -0.06167984)
	mario.add_child(hop)
	mario.set_physics_process(false)
	mario.set_process(false)
	mario.create()
	check(mario.id >= 0, "native Mario creates")
	mario.action = LibSM64.ACT_IDLE
	var node := bomb(Vector3.ZERO, true)
	await get_tree().physics_frame
	check(node.animation_player.has_animation(BobOmb3D.WALK_ANIMATION) and node.animation_player.has_animation(BobOmb3D.HELD_ANIMATION), "scene retains walking/struggling clips")
	check(node.animation_player.current_animation == BobOmb3D.WALK_ANIMATION, "walking initializes")
	var eye_mesh := node.model.get_node("ArmatureObj/Skeleton3D/skinned") as MeshInstance3D
	check(eye_mesh.get_active_material(4).albedo_texture == BobOmb3D.OPEN_EYES, "Surface 5 starts with open eyes")
	var other_bomb := bomb(Vector3(40, 0, 0), true, 90.0)
	check(is_zero_approx(other_bomb.move_yaw) and is_equal_approx(other_bomb.model.rotation.y, PI / 2), "90-degree visual offset does not change initial movement heading")
	other_bomb._forward_speed = 5.0
	var offset_start := other_bomb.position
	other_bomb._object_step()
	check(is_equal_approx(other_bomb.position.x, offset_start.x) and other_bomb.position.z > offset_start.z, "visual correction preserves forward patrol movement")
	var other_eye_mesh := other_bomb.model.get_node("ArmatureObj/Skeleton3D/skinned") as MeshInstance3D
	var feet_material := eye_mesh.get_active_material(3)
	node._set_blink(true)
	check(eye_mesh.get_active_material(4).albedo_texture == BobOmb3D.CLOSED_EYES, "blink changes Surface 5 Albedo to the decomp blink texture")
	check(other_eye_mesh.get_active_material(4).albedo_texture == BobOmb3D.OPEN_EYES and other_eye_mesh.get_active_material(4) != eye_mesh.get_active_material(4), "Bob-ombs blink independently")
	check(eye_mesh.get_active_material(3) == feet_material and eye_mesh.get_surface_override_material(3) == null, "blinking preserves Surface 4 feet material")
	node._blink_timer = 1
	var blink_sequence_matches := true
	for frame in range(2, 17):
		node._blink()
		var closed := frame <= 5 or (frame >= 11 and frame <= 15)
		blink_sequence_matches = blink_sequence_matches and eye_mesh.get_active_material(4).albedo_texture == (BobOmb3D.CLOSED_EYES if closed else BobOmb3D.OPEN_EYES)
	check(blink_sequence_matches, "decomp blink sequence closes at 1-5 and 11-15 and opens at 6-10 and 16")
	check(node._blink_timer == 0, "double blink completes at frame 16")
	other_bomb.queue_free()
	var shape: CylinderShape3D = node.get_node("CollisionShape3D").shape
	check(is_equal_approx(shape.radius, 65.0 / LibSM64.scale_factor) and is_equal_approx(shape.height, 113.0 / LibSM64.scale_factor), "hitbox uses decomp 65/113 and binding scale")
	tick(node)
	check(node.state == BobOmb3D.BobOmbState.CHASE and node.fuse_timer == 1, "home gate + facing lights persistent fuse")
	check(is_equal_approx(node.global_position.z, 4.0 / LibSM64.scale_factor), "object_step applies 0.8 floor friction before patrol movement")
	mario.teleport(Vector3(3, 0, 0))
	var yaw_before := node.move_yaw
	var chase_start := node.global_position
	tick(node)
	check(is_equal_approx(node.global_position.distance_to(chase_start), 16.0 / LibSM64.scale_factor), "grounded chase applies original 20 * 0.8 step")
	check(is_equal_approx(node.move_yaw - yaw_before, TAU * 0x800 / 65536.0), "chase turns by 0x800 instead of snapping")
	check(node.state == BobOmb3D.BobOmbState.CHASE, "being near home does not cancel chase")

	# Rendering must interpolate the 30 Hz chase even at a faster physics rate.
	var collision_pose := node.global_transform
	var animation_midpoint := (node._animation_previous_time + node._animation_current_time) * 0.5
	node._render_visual(0.0)
	check(node.model.global_transform.is_equal_approx(node._visual_previous), "chase rendering starts at previous behavior pose")
	node._render_visual(0.5)
	check(node.model.global_position.is_equal_approx(node._visual_previous.origin.lerp(node._visual_current.origin, 0.5)), "chase renders a position between behavior ticks")
	check(node.model.global_basis.get_rotation_quaternion().is_equal_approx(node._visual_previous.basis.get_rotation_quaternion().slerp(node._visual_current.basis.get_rotation_quaternion(), 0.5)), "chase heading interpolates through turns")
	check(is_equal_approx(node.animation_player.current_animation_position, animation_midpoint), "walking animation renders between behavior poses")
	check(node.global_transform.is_equal_approx(collision_pose), "render interpolation leaves collision pose unchanged")
	node.interpolate = false
	node._process(0.0)
	check(node.model.global_transform.is_equal_approx(node._visual_current), "interpolation toggle renders current simulation pose")
	node.interpolate = true
	node._restore_visual_simulation()
	check(node.model.transform.is_equal_approx(node._model_simulation_transform) and is_equal_approx(node.animation_player.current_animation_position, node._animation_current_time), "next behavior tick restores authoritative model and animation")

	var clip := node.animation_player.get_animation(BobOmb3D.WALK_ANIMATION)
	var saved_previous := node._animation_previous_time
	var saved_current := node._animation_current_time
	node._animation_previous_time = clip.length - 0.02
	node._animation_current_time = 0.02
	node._render_visual(0.5)
	check(is_zero_approx(node.animation_player.current_animation_position), "looping walking pose interpolates across animation seam")
	node._animation_previous_time = saved_previous
	node._animation_current_time = saved_current
	node._restore_visual_simulation()
	node.fuse_timer = 150
	tick(node)
	check(node.state == BobOmb3D.BobOmbState.CHASE and node.fuse_timer == 151, "fuse checks before increment, including frame 150")
	tick(node)
	check(node.state == BobOmb3D.BobOmbState.EXPLODE and node._action_timer == 0, "frame 151 enters explosion without skipping growth")
	var original_scale := node._base_model_scale
	for frame in 5:
		tick(node)
		check(node.model.scale.is_equal_approx(original_scale * (1.0 + frame / 5.0)), "growth preserves model scale, frame %d" % frame)
	check(not node._waiting_respawn, "growth lasts all five frames")
	tick(node)
	check(node._waiting_respawn and not node.visible, "sixth explosion action frame deactivates")
	mario.teleport(node.home_position + Vector3(0, 0, 29))
	tick(node)
	check(node._waiting_respawn, "respawner waits inside 3000-unit radius")
	mario.teleport(node.home_position + Vector3(0, 0, 30))
	tick(node)
	check(not node._waiting_respawn and node.global_position.is_equal_approx(node.home_position) and not node.fuse_lit and node.model.scale == original_scale, "respawn at boundary resets fuse/pose/home")
	node.queue_free()
	await get_tree().physics_frame

	# Home distance, not local distance, gates patrol aggro.
	mario.teleport(Vector3(15, 0, 0))
	var patrol := bomb(Vector3(13, 0, 0))
	patrol._drop_to_floor()
	patrol.home_position = Vector3.ZERO
	patrol.move_yaw = PI / 2
	tick(patrol)
	check(patrol.state == BobOmb3D.BobOmbState.PATROL and not patrol.fuse_lit, "nearby Mario outside home radius does not aggro")
	check(absf(patrol.move_yaw - PI / 2) <= TAU * 320.0 / 65536.0 + 0.00001, "safe home return uses 320-unit turn")
	patrol.fuse_lit = true
	patrol.fuse_timer = 50
	mario.teleport(Vector3(100, 0, 0))
	var frozen := patrol.global_position
	tick(patrol, 30)
	check(patrol.fuse_timer == 50 and patrol.global_position == frozen, "outside 4000-unit radius freezes fuse and movement")
	patrol.queue_free()
	await get_tree().physics_frame

	mario.teleport(Vector3(20, 0, 0))
	var stationary := bomb(Vector3(20, 0, 2))
	stationary.stationary = true
	var stationary_at := stationary.global_position
	tick(stationary, 10)
	check(stationary.global_position == stationary_at and not stationary.fuse_lit, "stationary subtype does not patrol or chase")
	check(stationary.grab(mario), "stationary Bob-omb can be grabbed")
	check(stationary._hand_anchor == hop, "HeldObjectPos resolves as the hand and throw marker")
	var second := bomb(Vector3(22, 0, 2))
	check(not second.grab(mario), "one Mario cannot own two held Bob-ombs")
	mario.face_angle = PI / 2
	mario.action = LibSM64.ACT_IDLE
	stationary.fuse_timer = 80
	tick(stationary)
	check(stationary.held_state == BobOmb3D.HeldState.HELD and stationary.fuse_timer == 81, "holding persists during normal native actions without refreshing fuse")
	check(stationary.global_position.is_equal_approx(hop.global_position), "held placement stays exactly at the hand marker after Mario turns")
	stationary.throw_from_holder()
	var marker_forward := Basis(Vector3.UP, mario.face_angle) * -hop.basis.x
	check(is_equal_approx(sin(stationary.move_yaw), marker_forward.x) and is_equal_approx(cos(stationary.move_yaw), marker_forward.z), "direct throw follows marker local -X instead of Mario facing")
	tick(stationary)
	check(stationary.state == BobOmb3D.BobOmbState.LAUNCHED and stationary._forward_speed == 25 and stationary._vertical_speed == 20, "throw uses 25 forward/20 up")
	check(not mario.has_meta(BobOmb3D.OWNER_META), "throw releases ownership")
	stationary.global_position = Vector3(20, 3, 3)
	stationary._vertical_speed = -20
	for i in 120:
		tick(stationary)
		if stationary.state == BobOmb3D.BobOmbState.EXPLODE:
			break
	check(stationary.state == BobOmb3D.BobOmbState.EXPLODE, "launched Bob-omb explodes on libsm64-only floor")
	stationary.queue_free()
	second.queue_free()
	await get_tree().physics_frame

	var dropped := bomb(Vector3(25, 0, 2))
	check(dropped.grab(mario), "new grab after throw succeeds")
	dropped.fuse_timer = 149
	dropped.drop_from_holder()
	tick(dropped)
	check(dropped.state == BobOmb3D.BobOmbState.PATROL and dropped.fuse_timer == 150 and dropped.fuse_lit, "dropping returns to patrol and preserves lit fuse")
	dropped.kick(0.7)
	check(dropped.state == BobOmb3D.BobOmbState.LAUNCHED and dropped._forward_speed == 25 and dropped._vertical_speed == 30, "kick uses 25 forward/30 up")
	dropped.queue_free()
	await get_tree().physics_frame

	var timed := bomb(Vector3(25, 0, 5))
	timed.stationary = true
	timed.fuse_lit = true
	for rate in [30, 60, 120]:
		timed.fuse_timer = 0
		timed._accumulator = 0
		for i in rate * 2:
			timed._physics_process(1.0 / rate)
		check(timed.fuse_timer == 60, "two seconds gives 60 fuse frames at %d Hz" % rate)
	timed.fuse_smoke_requested.connect(smoke)
	for frame in [120, 121, 122, 123, 124]:
		timed.fuse_timer = frame
		tick(timed)
	check(smoke_count == 3, "smoke emits every eight frames through 120, then every two")
	timed.queue_free()
	await get_tree().physics_frame

	# Mario's terrain-layer rigid-body proxy cannot block a chasing Bob-omb.
	var contact_proxy := RigidBody3D.new()
	contact_proxy.name = "MarioRB"
	contact_proxy.freeze = true
	var contact_proxy_shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.37
	capsule.height = 1.6
	contact_proxy_shape.shape = capsule
	contact_proxy_shape.position.y = 0.8
	contact_proxy.add_child(contact_proxy_shape)
	mario.add_child(contact_proxy)
	mario.teleport(Vector3(20, 0, 20))
	mario.action = LibSM64.ACT_WALKING
	mario.flags = LibSM64.MARIO_NORMAL_CAP
	var pursuer := bomb(Vector3(20, 0, 19.3))
	pursuer.state = BobOmb3D.BobOmbState.CHASE
	pursuer.move_yaw = 0.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	var before_push := mario._mario_interpolator.mario_state_current.position
	var previous_state := LibSM64MarioState.new()
	previous_state.position = before_push
	mario._mario_interpolator.mario_state_previous = previous_state
	mario._reset_interpolation_next_tick = false
	var bomb_before := pursuer.global_position
	tick(pursuer)
	check(is_equal_approx(pursuer.global_position.z - bomb_before.z, 16.0 / LibSM64.scale_factor), "chasing Bob-omb moves through Mario proxy without being blocked")
	check(is_zero_approx(pursuer.move_yaw) and pursuer.state == BobOmb3D.BobOmbState.CHASE, "Mario contact does not deflect chase heading or change state")
	var pushed_feet: Vector3 = mario._mario_interpolator.mario_state_current.position
	check(pushed_feet.z > before_push.z and pushed_feet.distance_to(pursuer.global_position) >= 102.0 / LibSM64.scale_factor, "chasing Bob-omb pushes Mario fully outside its contact radius")
	check(previous_state.position.is_equal_approx(before_push) and not mario._reset_interpolation_next_tick, "contact push preserves Mario interpolation history")
	var floor_hit := pursuer._ray(Vector3(20, 2, 20), Vector3(20, -2, 20))
	check(not floor_hit.is_empty() and absf(floor_hit.position.y) < 0.01, "Bob-omb floor probes ignore Mario proxy")
	var unchanged := pursuer.global_transform
	mario.teleport(pursuer.global_position)
	pursuer._check_mario_interaction()
	check(pursuer.global_transform.is_equal_approx(unchanged) and mario._mario_interpolator.mario_state_current.position.z > pursuer.global_position.z + 1.02, "coincident contact pushes Mario forward without moving Bob-omb")
	pursuer.state = BobOmb3D.BobOmbState.PATROL
	mario.teleport(pursuer.global_position + Vector3.RIGHT * 0.5)
	pursuer._check_mario_interaction()
	check(pursuer.global_transform.is_equal_approx(unchanged) and mario._mario_interpolator.mario_state_current.position.x > pursuer.global_position.x + 1.02, "patrol contact also moves only Mario")
	pursuer.queue_free()
	contact_proxy.queue_free()
	await get_tree().physics_frame

	# Exercise actual native carry actions, rather than only assigning action ids.
	mario.teleport(Vector3(0, 0, -20))
	mario.action = LibSM64.ACT_IDLE
	mario.flags = LibSM64.MARIO_NORMAL_CAP
	mario.forward_velocity = 0.0
	var carried := bomb(Vector3(0, 0, -19), true, 90.0)
	check(carried.grab(mario) and mario.action == LibSM64.ACT_HOLD_IDLE, "grabbing selects native carrying idle action")
	var carry_inputs := LibSM64MarioInputs.new()
	carry_inputs.cam_look = Vector2(0, 1)
	for i in 10:
		native_carry_tick(carried, carry_inputs)
	check(mario.action == LibSM64.ACT_HOLD_IDLE and mario.anim_id == LibSM64.MARIO_ANIM_IDLE_WITH_LIGHT_OBJ, "native carry idle persists and animates with a light object")
	carry_inputs.stick = Vector2(0, -1)
	for i in 10:
		native_carry_tick(carried, carry_inputs)
	check(mario.action == LibSM64.ACT_HOLD_WALKING and carried.held_state == BobOmb3D.HeldState.HELD, "native walking keeps Bob-omb carried")
	carry_inputs.button_a = true
	native_carry_tick(carried, carry_inputs)
	carry_inputs.button_a = false
	check(mario.action == LibSM64.ACT_HOLD_JUMP and carried.held_state == BobOmb3D.HeldState.HELD, "native jump keeps carrying action and ownership")
	carried._render_visual(0.1)
	var rendered_hand := hop.global_position
	check(carried.model.global_position.is_equal_approx(rendered_hand), "held model follows rendered Mario hands without interpolation lag")
	hop.position += Vector3(0.2, 0.1, -0.3)
	hop.rotation = Vector3(0.1, 0.3, -0.2)
	carried._render_visual(0.9)
	check(carried.model.global_position.is_equal_approx(hop.global_position), "editing HOP moves the held Bob-omb immediately")
	var orbit_basis := hop.global_basis
	check(carried.model.global_basis.get_rotation_quaternion().is_equal_approx(orbit_basis.get_rotation_quaternion()), "held Bob-omb converts HOP -X forward while retaining its model correction")
	tick(carried)
	check(carried.global_position.is_equal_approx(carried._hand_pose().origin), "held simulation uses HOP pose independently of render interpolation")
	mario.teleport(Vector3(0, 0, -20))
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0.0
	mario.action = LibSM64.ACT_HOLD_IDLE
	carry_inputs.stick = Vector2.ZERO
	carry_inputs.button_b = true
	native_carry_tick(carried, carry_inputs)
	carry_inputs.button_b = false
	check(int(mario.action) == BobOmb3D.ACT_THROWING and carried.held_state == BobOmb3D.HeldState.HELD, "throw button begins native animation while Bob-omb stays in hands")
	for i in 5:
		native_carry_tick(carried, carry_inputs)
	check(carried.held_state == BobOmb3D.HeldState.HELD, "Bob-omb stays in hands until throw release frame")
	native_carry_tick(carried, carry_inputs)
	check(carried.held_state == BobOmb3D.HeldState.THROWN, "throw animation releases Bob-omb at frame seven")
	var ground_forward := Basis(Vector3.UP, mario.face_angle) * -hop.basis.x
	ground_forward.y = 0.0
	ground_forward = ground_forward.normalized()
	check(Vector3(sin(carried.move_yaw), 0, cos(carried.move_yaw)).is_equal_approx(ground_forward), "native ground throw follows rotated HOP despite visual offset")
	tick(carried)
	check(not mario.has_meta(BobOmb3D.OWNER_META) and carried.state == BobOmb3D.BobOmbState.LAUNCHED, "native throw clears carrying ownership and launches Bob-omb")
	var ground_release := carried.global_position
	tick(carried)
	var throw_motion := carried.global_position - ground_release
	throw_motion.y = 0.0
	check(throw_motion.normalized().is_equal_approx(ground_forward), "released Bob-omb actually moves along marker direction")
	carried.queue_free()
	await get_tree().physics_frame
	mario.teleport(Vector3(0, 3, -25))
	mario.velocity = Vector3.ZERO
	mario.forward_velocity = 0.0
	mario.action = LibSM64.ACT_FREEFALL
	var air_carried := bomb(Vector3(0, 3, -24), true)
	check(air_carried.grab(mario) and mario.action == LibSM64.ACT_HOLD_FREEFALL, "airborne grab selects carrying freefall")
	carry_inputs.button_b = true
	native_carry_tick(air_carried, carry_inputs)
	carry_inputs.button_b = false
	check(int(mario.action) == BobOmb3D.ACT_AIR_THROW and air_carried.held_state == BobOmb3D.HeldState.HELD, "native airborne throw works with externally held Bob-omb")
	for i in 2:
		native_carry_tick(air_carried, carry_inputs)
	check(air_carried.held_state == BobOmb3D.HeldState.HELD, "airborne throw keeps Bob-omb until frame four")
	native_carry_tick(air_carried, carry_inputs)
	check(air_carried.held_state == BobOmb3D.HeldState.THROWN, "airborne throw releases at frame four")
	var air_forward := Basis(Vector3.UP, mario.face_angle) * -hop.basis.x
	air_forward.y = 0.0
	check(Vector3(sin(air_carried.move_yaw), 0, cos(air_carried.move_yaw)).is_equal_approx(air_forward.normalized()), "native air throw follows HOP forward")
	tick(air_carried)
	air_carried.queue_free()
	await get_tree().physics_frame
	mario.action = LibSM64.ACT_IDLE

	# Real kick and pickup detection, rather than only public helper calls.
	var target := bomb(Vector3(15, 0, 15))
	mario.teleport(Vector3(15, 0, 14.5))
	mario.face_angle = 0
	mario.action = LibSM64.ACT_PUNCHING
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_KICKING
	target._check_mario_interaction()
	check(target.state == BobOmb3D.BobOmbState.LAUNCHED and target._vertical_speed == 30, "real Mario kicking flag dispatches launch")
	target.state = BobOmb3D.BobOmbState.PATROL
	mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_PUNCHING
	target._check_mario_interaction()
	check(target.held_state == BobOmb3D.HeldState.HELD, "punch interaction grabs instead of exploding")
	target.fuse_timer = 151
	tick(target)
	check(target.held_state == BobOmb3D.HeldState.DROPPED and target.state == BobOmb3D.BobOmbState.EXPLODE and not target._waiting_respawn, "held fuse expiry requests drop before explosion executes")
	target.queue_free()
	await get_tree().physics_frame

	mario.teleport(Vector3(0, 0, 20))
	var reward_bomb := bomb(Vector3(0, 0, 10))
	reward_bomb.coin_scene = preload("res://assets/coin.tscn")
	reward_bomb.start_explosion()
	tick(reward_bomb, 6)
	var reward: Coin3D
	for child in get_children():
		if child is Coin3D:
			reward = child
	check(reward != null and reward.coin_amount == 1 and reward.yellow_coin and reward.moving_coin, "explosion produces one moving yellow coin")
	if reward:
		reward.set_physics_process(false)
		reward.queue_free()
	reward_bomb._respawn()
	reward_bomb.start_explosion()
	tick(reward_bomb, 6)
	check(get_children().filter(func(child): return child is Coin3D and not child.is_queued_for_deletion()).is_empty(), "respawn remembers coin already awarded")
	reward_bomb.queue_free()
	await get_tree().physics_frame

	var effect := EXPLOSION.instantiate()
	effect.position = Vector3(0, 1, 20)
	add_child(effect)
	effect.set_physics_process(false)
	effect.mario = mario
	mario.action = LibSM64.ACT_IDLE
	mario.health = 0x880
	effect._physics_process(1.0 / 30.0)
	var inputs := LibSM64MarioInputs.new()
	inputs.cam_look = Vector2(0, 1)
	var native: LibSM64MarioState = LibSM64.mario_tick(mario.id, inputs)[0]
	check(native.health < 0x880 and effect._damaged, "explosion damages native Mario")
	for i in 9:
		effect._physics_process(1.0 / 30.0)
	check(effect.is_queued_for_deletion(), "explosion expires after ten frames")
	await get_tree().physics_frame

	# Collision and death behavior on the same hidden surface bridge as Mario.
	mario.teleport(Vector3(30, 0, 10))
	var wall := MeshInstance3D.new()
	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(10, 5, 1)
	wall.mesh = wall_mesh
	wall.position = Vector3(30, 2.5, 12)
	add_child(wall)
	LibSM64SurfaceHandlerBase.register_object_collision(wall, wall_mesh.get_faces(), wall.global_transform)
	await get_tree().physics_frame
	var walker := bomb(Vector3(30, 0, 10.75))
	walker.stationary = true
	walker._forward_speed = 25
	walker._vertical_speed = 0
	walker.move_yaw = 0
	walker._object_step()
	check(cos(walker.move_yaw) < -0.9, "object_step reflects heading off libsm64-only walls")
	walker.queue_free()
	wall.queue_free()
	await get_tree().physics_frame

	var hazard := bomb(Vector3(30, 0, 15))
	var proxy := floor_mesh.get_node(LibSM64SurfaceHandlerBase.OBJECT_COLLISION_NAME)
	proxy.set_meta("sm64_surface_type", 1)
	hazard._grounded = true
	hazard._check_floor_death()
	check(hazard.state == BobOmb3D.BobOmbState.LAVA_DEATH, "burning surface enters decomp lava action")
	tick(hazard, 32)
	check(hazard._waiting_respawn and not hazard._coin_dropped, "lava death respawns without awarding a coin")
	proxy.remove_meta("sm64_surface_type")
	hazard.queue_free()
	await get_tree().physics_frame

	# Run a serialized battlefield Bob-omb on the actual decomp triangle terrain.
	var battlefield: Node3D = load("res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn").instantiate()
	check(battlefield.get_node("LibSM64Mario/HeldObjectPos") is Marker3D, "battlefield uses the supported HeldObjectPos marker name")
	var level_bomb: BobOmb3D = battlefield.get_node("Objects/0xBC_Bob-omb/BobOmb3D")
	var spawn_pose: Transform3D = level_bomb.transform
	var ancestor := level_bomb.get_parent() as Node3D
	while ancestor:
		spawn_pose = ancestor.transform * spawn_pose
		ancestor = ancestor.get_parent() as Node3D
	level_bomb.get_parent().remove_child(level_bomb)
	battlefield.free()
	floor_mesh.queue_free()
	await get_tree().physics_frame
	var terrain_script = load("res://libsm64_godot_demo/levels/bob_omb_battlefield/bob_omb_battlefield_surfaces.gd")
	var terrain := MeshInstance3D.new()
	terrain.mesh = terrain_script.generate_godot_mesh()
	add_child(terrain)
	LibSM64SurfaceHandlerBase.register_object_collision(terrain, terrain.mesh.get_faces(), Transform3D.IDENTITY)
	terrain_script.load_static_surfaces()
	await get_tree().physics_frame
	await get_tree().physics_frame
	level_bomb.transform = spawn_pose
	level_bomb.coin_scene = null
	add_child(level_bomb)
	level_bomb.set_physics_process(false)
	level_bomb.mario = mario
	await get_tree().physics_frame
	await get_tree().physics_frame
	mario.teleport(level_bomb.home_position + Vector3(0, 0, 10))
	for i in 300:
		await get_tree().physics_frame
		tick(level_bomb)
	check(level_bomb._grounded and level_bomb.global_position.distance_to(level_bomb.home_position) < 4.0 and not level_bomb.fuse_lit, "battlefield Bob-omb patrols actual terrain near its home")
	level_bomb.queue_free()
	await get_tree().physics_frame

	# Existing scene tests remain executable alongside this behavior regression.
	for path in ["res://tests/test_bob_omb_behavior.gd", "res://tests/test_bob_omb_scene.gd"]:
		var suite: Node = load(path).new()
		add_child(suite)
		for method in suite.get_method_list():
			if str(method.name).begins_with("test_"):
				await suite.call(method.name)
		suite.queue_free()
	await get_tree().physics_frame
	mario.delete()
	mario.queue_free()
	LibSM64Global.terminate()
	print("BOB-OMB REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
