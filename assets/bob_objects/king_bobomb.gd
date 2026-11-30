extends "res://assets/sm64_object.gd"
signal defeated
var population: Node3D
var health := 3
var state := 0 # Original idle/chase/thrown/return/hurt/defeated action numbers.
var timer := 0
var heading := 0.0
var home := Vector3.ZERO
var velocity := Vector3.ZERO
var held := false
var was_b := false
var animation := 5:
	set(value):
		if value != animation:
			animation = value
			animation_frame = 0.0
var animation_frame := 0.0
var _previous_animation := 5
var _previous_animation_frame := 0.0
var actor: Node3D
var talking := false
var throw_timer := -1
var grab_cooldown := 0
var mario_grabbed := false
var floor_initialized := false
var return_started := false
var return_velocity := Vector3.ZERO
var mash_count := 0
var grab_input_pending := false
var escape_input_pending := false
var was_a := false
var escape_stick_latched := false
var capture_phase := 0
var capture_timer := 0
func _ready() -> void:
	super._ready()
	home = global_position
	heading = -147.0 * PI / 180.0 - PI / 2.0
	actor = preload("res://assets/bob_objects/actor.gd").new()
	add_child(actor)
	actor.load_bob_actor("king_bobomb")
	actor.pose_animation(5, 0)
	actor.rotation.y = heading
	history.add_visual(actor)
func _input(event: InputEvent) -> void:
	if not is_instance_valid(mario) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or event.is_echo():
		return
	if mario_grabbed and event.is_action_pressed(mario.mario_inputs_button_a):
		escape_input_pending = true
	if event.is_action_pressed(mario.mario_inputs_button_b):
		grab_input_pending = true
		if state == 2 and can_grab(mario):
			grab(mario)
			was_b = true
			grab_input_pending = false
			get_viewport().set_input_as_handled()

func can_grab(holder: LibSM64Mario) -> bool:
	if state != 2 or held or talking or not is_instance_valid(holder) or holder.id < 0 or is_instance_valid(holder.external_motion_controller):
		return false
	var pose := holder._mario_interpolator.mario_state_current
	var point: Vector3 = pose.position + holder.collision_position_offset if pose else holder.global_position
	var offset := point - global_position
	var lateral := Vector3(offset.x, 0, offset.z)
	# SET_HITBOX(100,100), with Mario's 37 radius and 160 height.
	if lateral.length() >= 1.37 or offset.y <= -1.6 or offset.y >= 1.0:
		return false
	if (int(holder.action) & (LibSM64.ACT_FLAG_AIR | LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE)) != 0:
		return false
	var boss_forward := Vector3(sin(heading), 0, cos(heading))
	# check_object_grab_mario: King wins only inside his front +/-60-degree cone.
	if boss_forward.dot(lateral.normalized()) >= 0.5:
		return false
	var player_forward := Vector3(-cos(holder.face_angle), 0, sin(holder.face_angle))
	if player_forward.dot(-lateral.normalized()) < 0.5:
		return false
	var owner: Variant = holder.get_meta(BobOmb3D.OWNER_META) if holder.has_meta(BobOmb3D.OWNER_META) else null
	return not is_instance_valid(owner) or owner == self

func _can_capture_mario(offset: Vector3) -> bool:
	return Vector2(offset.x, offset.z).length() < 1.37 and offset.y > -1.6 and offset.y < 1.0 and Vector3(sin(heading), 0, cos(heading)).dot(Vector3(offset.x, 0, offset.z).normalized()) >= 0.5 and (int(mario.action) & (LibSM64.ACT_FLAG_INTANGIBLE | LibSM64.ACT_FLAG_INVULNERABLE)) == 0

func _physics_process(delta: float) -> void:
	if not floor_initialized:
		if not preload("res://assets/bob_objects/surface.gd").drop_to_floor(self):
			return
		home = global_position
		floor_initialized = true
		history.reset()
	super._physics_process(delta)
func _process(delta: float) -> void:
	super._process(delta)
	if is_instance_valid(actor):
		actor.pose_animation_between(_previous_animation, _previous_animation_frame, animation, animation_frame, History.fraction(accumulator, interpolate))
func dialog(id: int, callback: Callable) -> bool:
	if talking or get_tree().get_first_node_in_group("sm64_dialog") != null:
		return false
	talking = true
	var box := preload("res://assets/sm64_dialog.gd").new()
	add_child(box)
	if not box.show_dialog(mario, id):
		talking = false
		return false
	box.closed.connect(func(): talking = false; callback.call())
	return true
func _tick() -> void:
	_previous_animation = animation
	_previous_animation_frame = animation_frame
	if talking or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or state == 8:
		return
	timer += 1
	animation_frame += 1
	grab_cooldown = maxi(0, grab_cooldown - 1)
	var b := Input.is_action_pressed(mario.mario_inputs_button_b)
	var a := Input.is_action_pressed(mario.mario_inputs_button_a)
	var escape_pressed := (a and not was_a) or escape_input_pending
	was_a = a
	escape_input_pending = false
	var stick := Input.get_vector(mario.mario_inputs_stick_left, mario.mario_inputs_stick_right, mario.mario_inputs_stick_up, mario.mario_inputs_stick_down).length()
	if stick < 0.375:
		escape_stick_latched = false
	if not escape_stick_latched and stick > 0.5:
		escape_stick_latched = true
		escape_pressed = true
	var pressed := (b and not was_b) or grab_input_pending
	was_b = b
	grab_input_pending = false
	if held:
		var marker := mario.find_child("HeldObjectPos", true, false) as Node3D
		global_position = marker.global_position if marker != null else mario_position() - mario.global_basis.x + Vector3.UP
		if (int(mario.action) & (LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE)) != 0:
			throw_from_holder()
			return
		animation = 1
		if (pressed or mario.action == LibSM64.ACT_HEAVY_THROW) and throw_timer < 0:
			throw_timer = 0
			mario.action = LibSM64.ACT_HEAVY_THROW
		if throw_timer >= 0:
			throw_timer += 1
			if throw_timer >= 13:
				throw_from_holder()
		return
	var toward := mario_position() - global_position
	var distance := Vector2(toward.x, toward.z).length()
	match state:
		0:
			health = 3
			global_position = home
			animation = 5
			if distance < 5.0 and absf(toward.y) < 1.0:
				dialog(17, func(): state = 2; timer = 0; LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, (4 << 8) | LibSM64.SEQ_EVENT_BOSS))
		1:
			animation = 11
			heading = rotate_toward(heading, atan2(toward.x, toward.z), 0x200 * TAU / 65536.0)
			actor.rotation.y = heading
			if home.y - mario_position().y > 12.0:
				_reset_fight()
			elif distance < 25.0:
				state = 2
		2:
			if global_position.y - mario_position().y > 12.0:
				_reset_fight()
				return
			animation = 11
			if (pressed or mario.action in [LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, LibSM64.ACT_PICKING_UP]) and grab(mario):
				return
			heading = rotate_toward(heading, atan2(toward.x, toward.z), 0x100 * TAU / 65536.0)
			actor.rotation.y = heading
			if distance > 1.8:
				var next := global_position + Vector3(sin(heading), 0, cos(heading)) * 0.03
				var query := PhysicsRayQueryParameters3D.create(next + Vector3.UP * 1.0, next - Vector3.UP * 20.0, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
				var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, query)
				if not floor_hit.is_empty():
					next.y = floor_hit.position.y
					global_position = next
			if global_position.y < home.y - 1.0:
				state = 5
				return_started = false
			if _can_capture_mario(toward) and grab_cooldown == 0:
				state = 3
				timer = 0
				mario_grabbed = true
				mash_count = 0
				capture_phase = 0
				capture_timer = 0
				animation = 0
				mario.action = LibSM64.ACT_GRABBED
			elif distance < 1.32 and absf(toward.y) < 1.0 and distance > 0.001:
				mario.push_by(Vector3(toward.x, 0, toward.z).normalized() * (1.32 - distance))
		3:
			capture_timer += 1
			if capture_phase == 0:
				animation = 0
				if capture_timer >= int(actor.data.animations[0].frames) - 1:
					capture_phase = 1
					capture_timer = 0
					animation = 1
			elif capture_phase == 1:
				animation = 1
				if escape_pressed:
					mash_count += 1
				if mash_count > 10:
					_release_captured_mario(true)
					return
				_move_capture_step()
				if capture_timer > 20:
					heading = rotate_toward(heading, -PI / 2.0, 0x400 * TAU / 65536.0)
					actor.rotation.y = heading
					if absf(angle_difference(heading, -PI / 2.0)) < 0.001:
						capture_phase = 2
						capture_timer = 0
						animation = 9
						animation_frame = 22.0
			else:
				animation = 9
				if capture_timer == 9:
					_release_captured_mario(false)
					return
			if mario_grabbed:
				var target := global_position + Vector3.UP * 1.8 + Vector3(sin(heading), 0, cos(heading))
				mario.push_by(target - mario_position())
		4:
			animation = 1
			velocity.y -= 0.04
			global_position += velocity
			var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.8, global_position - Vector3.UP * 1.0, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
			var floor_hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
			if velocity.y < 0 and not floor_hit.is_empty() and global_position.y <= floor_hit.position.y + 0.2:
				global_position.y = floor_hit.position.y
				land_after_throw()
			elif global_position.y < home.y - 15:
				state = 5
				timer = 0
		5:
			animation = 8
			if not return_started:
				return_started = true
				var duration := 50.0
				return_velocity = (home - global_position) / duration
				return_velocity.y = maxf(1.0, (home.y - global_position.y) / duration + 0.04 * duration * 0.5)
			return_velocity.y -= 0.04
			global_position += return_velocity
			if return_velocity.y < 0 and global_position.y <= home.y:
				global_position = home
				state = 9
				return_started = false
		9:
			animation = 7
			if home.y - mario_position().y > 12.0:
				state = 0
			elif distance < 5.0 and absf(toward.y) < 1.0:
				dialog(128, func(): state = 2; timer = 0)
		6:
			animation = 2 if timer < 4 * int(actor.data.animations[2].frames) else 10
			if timer > 4 * int(actor.data.animations[2].frames) + int(actor.data.animations[10].frames):
				state = 2
				grab_cooldown = 35
		7:
			animation = 2
			dialog(116, _defeat)
func _move_capture_step() -> void:
	var next := global_position + Vector3(sin(heading), 0, cos(heading)) * 0.03
	var query := PhysicsRayQueryParameters3D.create(next + Vector3.UP, next - Vector3.UP * 20.0, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not floor_hit.is_empty():
		next.y = floor_hit.position.y
		global_position = next

func _release_captured_mario(escaped: bool) -> void:
	mario_grabbed = false
	mario.face_angle = heading + PI / 2.0
	mario.action = LibSM64.ACT_THROWN_FORWARD
	var speed := (10.0 if escaped else 50.0) / (LibSM64.scale_factor * STEP)
	mario.forward_velocity = speed
	mario.velocity = Vector3(sin(heading) * speed, speed, cos(heading) * speed)
	state = 2 if escaped else 1
	grab_cooldown = 35 if escaped else 0
	timer = 0

func _reset_fight() -> void:
	state = 0
	timer = 0
	health = 3
	global_position = home
	velocity = Vector3.ZERO
	animation = 5
	history.reset()
	LibSM64.stop_background_music((4 << 8) | LibSM64.SEQ_EVENT_BOSS)

func grab(holder: LibSM64Mario) -> bool:
	if not can_grab(holder):
		return false
	mario = holder
	mario.set_meta(BobOmb3D.OWNER_META, self)
	held = true
	throw_timer = -1
	mario.action = LibSM64.ACT_HOLD_HEAVY_IDLE
	return true
func throw_from_holder() -> void:
	if not held:
		return
	held = false
	_release_owner()
	state = 4
	timer = 0
	velocity = -mario.global_basis.x * 0.2 + Vector3.UP * 0.5
func land_after_throw() -> void:
	if global_position.y < home.y - 1.0:
		state = 5
		return_started = false
	else:
		health -= 1
		sound(LibSM64.SOUND_OBJ_KING_BOBOMB)
		state = 7 if health <= 0 else 6
	timer = 0
func _defeat() -> void:
	state = 8
	actor.hide()
	LibSM64.stop_background_music((4 << 8) | LibSM64.SEQ_EVENT_BOSS)
	population.spawn_star(1, Vector3(2000, 4500, -4500), true, global_position)
	defeated.emit()
func _release_owner() -> void:
	if is_instance_valid(mario) and mario.has_meta(BobOmb3D.OWNER_META) and mario.get_meta(BobOmb3D.OWNER_META) == self:
		mario.remove_meta(BobOmb3D.OWNER_META)
func _exit_tree() -> void:
	_release_owner()
	if mario_grabbed and is_instance_valid(mario) and mario.id >= 0:
		mario.action = LibSM64.ACT_FREEFALL
