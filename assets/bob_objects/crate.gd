extends "res://assets/sm64_object.gd"
## breakable_box / breakable_box_small: solid 200-unit crates and 0.4-scale cork boxes.
signal broken
const SURFACE = preload("res://assets/bob_objects/surface.gd")
const OWNER_META := BobOmb3D.OWNER_META
const MASK := 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
var coin_count := 0
var small := false
var destroyed := false
var held := false
var thrown := false
var was_b := false
var velocity := Vector3.ZERO # metres per 30 Hz tick
var hold_timer := 0
var throwing := false
var released := false
var released_ticks := 0
var floor_initialized := false
var visual: Node3D
var collider: MeshInstance3D
var handler: LibSM64SurfaceObjectsHandler
var home := Vector3.ZERO

func _ready() -> void:
	super._ready()
	add_to_group("bob_crates")
	home = global_position
	visual = preload("res://assets/bob_objects/actor.gd").new()
	add_child(visual)
	visual.load_bob_actor("breakable_box")
	if small:
		visual.scale *= 0.4
		coin_count = 3
		collider = SURFACE.collider(self, "box", true)
		collider.scale = Vector3.ONE * 0.4
		handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
		_bind.call_deferred()
	else:
		collider = SURFACE.collider(self, "box", true)
		handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
		_bind.call_deferred()
	history.add_visual(visual)

func _bind() -> void:
	if is_instance_valid(handler) and LibSM64Global.mario_texture != null and not destroyed:
		handler.load_surface_object(collider)

func _set_solid(enabled: bool) -> void:
	if not is_instance_valid(collider) or not is_instance_valid(handler) or LibSM64Global.mario_texture == null:
		return
	if enabled:
		handler.load_surface_object(collider)
	else:
		handler.delete_surface_object(collider)

func _physics_process(delta: float) -> void:
	if small and not floor_initialized:
		if not SURFACE.drop_to_floor(self):
			return
		floor_initialized = true
		home = global_position
		history.reset()
	super._physics_process(delta)

func _process(delta: float) -> void:
	if held and is_instance_valid(mario):
		# Attach to the rendered hand pose without another interpolation delay.
		visual.global_transform = Transform3D(global_basis.scaled(Vector3.ONE * 0.4), _hand_position(true))
	else:
		super._process(delta)

func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var b := Input.is_action_pressed(mario.mario_inputs_button_b)
	var pressed := b and not was_b
	was_b = b
	if destroyed:
		if small and mario_position().distance_to(home) > 30.0:
			_respawn()
		return
	if held:
		_tick_held(pressed)
		return
	if small:
		_move_small()
		if destroyed:
			return
		if released:
			released_ticks += 1
			visual.visible = released_ticks <= 810 or (released_ticks & 1) == 0
			if released_ticks > 900:
				_deactivate()
				return
		var offset := mario_position() - global_position
		if Vector2(offset.x, offset.z).length() < 0.97 and offset.y > -1.68 and offset.y < 0.92:
			var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
			var to_box := Vector3(-offset.x, 0, -offset.z).normalized()
			var action := int(mario.action)
			if forward.dot(to_box) >= 0.5 and (pressed or action in [LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, LibSM64.ACT_DIVE, LibSM64.ACT_DIVE_SLIDE, LibSM64.ACT_PICKING_UP, LibSM64.ACT_DIVE_PICKING_UP]):
				grab()
	elif _is_attacked():
		break_box()

func _is_attacked() -> bool:
	var offset := mario_position() - global_position
	if absf(offset.x) > 1.37 or absf(offset.z) > 1.37 or offset.y < -1.8 or offset.y > 2.3:
		return false
	var action := int(mario.action)
	if mario.is_spin_punch_active():
		return true
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	var to_box := Vector3(-offset.x, 0, -offset.z).normalized()
	if action in [LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, LibSM64.ACT_JUMP_KICK]:
		var flags := int(mario.flags)
		return ((flags & (LibSM64.MARIO_PUNCHING | LibSM64.MARIO_KICKING)) != 0 and forward.dot(to_box) >= 0.5) or ((flags & LibSM64.MARIO_TRIPPING) != 0 and forward.dot(to_box) >= 0)
	if action in [LibSM64.ACT_GROUND_POUND, LibSM64.ACT_GROUND_POUND_LAND]:
		return offset.y > 1.5 and mario.velocity.y <= 0
	if action in [LibSM64.ACT_SLIDE_KICK, LibSM64.ACT_SLIDE_KICK_SLIDE] or (action & LibSM64.ACT_FLAG_RIDING_SHELL) != 0:
		return true
	return (action & LibSM64.ACT_FLAG_ATTACKING) != 0 and absf(mario.forward_velocity) >= 7.8

func grab(holder: LibSM64Mario = null) -> bool:
	if holder != null:
		mario = holder
	if held or destroyed or not small or not is_instance_valid(mario) or is_instance_valid(mario.external_motion_controller):
		return false
	var owner: Variant = mario.get_meta(OWNER_META) if mario.has_meta(OWNER_META) else null
	if is_instance_valid(owner) and owner != self:
		return false
	mario.set_meta(OWNER_META, self)
	held = true
	_set_solid(false)
	thrown = false
	throwing = false
	hold_timer = 0
	velocity = Vector3.ZERO
	mario.action = LibSM64.ACT_HOLD_FREEFALL if (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 else LibSM64.ACT_HOLD_IDLE
	global_position = _hand_position()
	return true

func _hand_position(rendered := false) -> Vector3:
	var holder_pose := mario.global_transform
	if not rendered and mario._mario_interpolator.mario_state_current:
		var state := mario._mario_interpolator.mario_state_current
		holder_pose = Transform3D(Basis(Vector3.UP, state.face_angle).scaled(mario.global_basis.get_scale()), state.position + mario.collision_position_offset)
	var marker := mario.get_node_or_null("HeldObjectPos") as Node3D
	var local_position := mario.to_local(marker.global_position) if marker != null else Vector3(-1, 0.6, 0)
	return holder_pose * local_position

func _tick_held(pressed: bool) -> void:
	var action := int(mario.action)
	global_position = _hand_position()
	if (action & (LibSM64.ACT_FLAG_INVULNERABLE | LibSM64.ACT_FLAG_INTANGIBLE | LibSM64.ACT_FLAG_SWIMMING)) != 0:
		drop_from_holder()
		return
	if pressed and action not in [LibSM64.ACT_THROWING, LibSM64.ACT_AIR_THROW, LibSM64.ACT_AIR_THROW_LAND]:
		mario.action = LibSM64.ACT_AIR_THROW if (action & LibSM64.ACT_FLAG_AIR) != 0 else LibSM64.ACT_THROWING
		action = int(mario.action)
	if action in [LibSM64.ACT_THROWING, LibSM64.ACT_AIR_THROW, LibSM64.ACT_AIR_THROW_LAND]:
		throwing = true
		hold_timer += 1
		if hold_timer >= (4 if action in [LibSM64.ACT_AIR_THROW, LibSM64.ACT_AIR_THROW_LAND] else 7):
			throw_from_holder()
		return
	match action:
		LibSM64.ACT_IDLE: mario.action = LibSM64.ACT_HOLD_IDLE
		LibSM64.ACT_WALKING: mario.action = LibSM64.ACT_HOLD_WALKING
		LibSM64.ACT_DECELERATING: mario.action = LibSM64.ACT_HOLD_DECELERATING
		LibSM64.ACT_JUMP: mario.action = LibSM64.ACT_HOLD_JUMP
		LibSM64.ACT_FREEFALL: mario.action = LibSM64.ACT_HOLD_FREEFALL
		_:
			if not mario.action_name.begins_with("ACT_HOLD_"):
				drop_from_holder()

func throw_from_holder() -> void:
	if not held:
		return
	global_position = _hand_position()
	velocity = Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle)) * 0.4 + Vector3.UP * 0.2
	_release()
	thrown = true

func drop_from_holder() -> void:
	if not held:
		return
	velocity = Vector3.ZERO
	_release()

func _release() -> void:
	held = false
	throwing = false
	released = true
	released_ticks = 0
	_release_owner()
	visual.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.4), Vector3.ZERO)
	history.reset()
	_set_solid(true)

func _release_owner() -> void:
	if is_instance_valid(mario) and mario.has_meta(OWNER_META) and mario.get_meta(OWNER_META) == self:
		mario.remove_meta(OWNER_META)
		if mario.action_name.begins_with("ACT_HOLD_"):
			mario.action = LibSM64.ACT_FREEFALL if (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0 else LibSM64.ACT_IDLE

func _move_small() -> void:
	if PhysicsSpaceQuery3D.state_for(self) == null:
		return
	velocity.y = maxf(-0.75, velocity.y - 0.025)
	var next := global_position + velocity
	if Vector2(velocity.x, velocity.z).length() > 0.001:
		for height in [0.1, 0.4, 0.7]:
			var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * height, Vector3(next.x, global_position.y + height, next.z), MASK)
			var wall := PhysicsSpaceQuery3D.intersect_ray(self, query)
			if not wall.is_empty() and absf(wall.normal.y) < 0.5:
				break_box()
				return
	var query := PhysicsRayQueryParameters3D.create(Vector3(next.x, maxf(global_position.y, next.y) + 0.37, next.z), Vector3(next.x, -110, next.z), MASK)
	var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not floor_hit.is_empty() and floor_hit.normal.y > 0 and next.y <= floor_hit.position.y:
		next.y = floor_hit.position.y
		if velocity.y < -0.175:
			sound(LibSM64.SOUND_GENERAL_BOX_LANDING_2)
			velocity.y *= -0.5
		else:
			velocity.y = 0
		velocity.x *= 0.99
		velocity.z *= 0.99
		thrown = false
	global_position = next
	if global_position.y < -100:
		_deactivate()
	if released and Vector2(velocity.x, velocity.z).length() > 0.05:
		for group in ["bob_ombs", "chain_chomps"]:
			for enemy in get_tree().get_nodes_in_group(group):
				if enemy is Node3D and enemy.global_position.distance_to(global_position) < 1.4 and enemy.has_method("receive_object_attack"):
					enemy.receive_object_attack()
					break_box()
					return

func receive_object_attack(_source: Node = null) -> void:
	break_box()

func break_box() -> void:
	if destroyed:
		return
	_deactivate()
	sound(LibSM64.SOUND_GENERAL_BREAK_BOX)
	for i in coin_count:
		var coin := preload("res://assets/coin.tscn").instantiate() as Coin3D
		coin.moving_coin = true
		coin.spawn_base_velocity = 20
		coin.position = global_position + Vector3.UP * 0.4
		get_tree().current_scene.add_child(coin)
	broken.emit()

func _deactivate() -> void:
	destroyed = true
	held = false
	thrown = false
	_release_owner()
	_set_solid(false)
	visual.hide()

func _respawn() -> void:
	global_position = home
	velocity = Vector3.ZERO
	destroyed = false
	released = false
	released_ticks = 0
	visual.show()
	_set_solid(true)
	history.reset()

func _exit_tree() -> void:
	_release_owner()
