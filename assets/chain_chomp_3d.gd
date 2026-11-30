class_name ChainChomp3D
extends CharacterBody3D
## chain_chomp.inc.c: tether constraints, hops, lunges, and gate release sequence.
enum State { CHAINED, RELEASE_WAIT, RELEASE_BOUNCE, BREAK_GATE, JUMP_AWAY, DONE }
signal released
signal hit_gate
@export var mario: LibSM64Mario
@export var post: PoundablePole3D
@export var gate: ChainChompGate3D
const VisualInterpolator = preload("res://assets/sm64_visual_interpolator.gd")
@export var interpolate := true
var _visual_interpolator := VisualInterpolator.new()
const STEP := 1.0 / 30.0
var state := State.CHAINED
var pivot := Vector3.ZERO
var segments: Array[Vector3] = []
var balls: Array[Node3D] = []
var chain_length := 1.5
var part_length := 1.5
var speed := 0.0
var speed_y := 0.0
var yaw := 0.0
var pitch := 0.0
var target_pitch := 0.0
var _object_attack_pending := false
var timer := 0
var lunging := false
var restricted := false
var bounces := 0
var grounded := true
var _accumulator := 0.0
var _floor_y := 0.0
var _gate_target := Vector3.ZERO
var _model: Node3D
var _anim: AnimationPlayer
var _damage_ticks := 0
var _post_body: StaticBody3D
var _setup_pending: bool = false
var _setup_query_pending: bool = false
var _floor_initialized: bool = false
var recoil_size := 0.0
var gravity := -0.04
var animation_frame := 0.0
var animation_previous := 0.0
var _freeze_animation := false
var _simulation_ticks := 0
var _home_position := Vector3.ZERO
var chain_active := true
var _gate_hit := false
var _last_wall_normal := Vector3.ZERO
var _release_cutscene: Node
var _cutscene_started := false

func _ready() -> void:
	add_to_group("chain_chomps")
	collision_layer = 0
	collision_mask = 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
	PhysicsInterpolationSetting.apply_to(self, false)
	# Native wall radius is zero while chained; hitbox size is independent of walls.
	# A solid capsule here used to stop the lunge on Mario, slopes and the post.
	var old_model := get_node_or_null("Model")
	if old_model != null:
		remove_child(old_model)
		old_model.queue_free()
	_model = preload("res://assets/bob_objects/actor.gd").new()
	_model.name = "Model"
	_model.position.y = 2.4
	add_child(_model)
	_model.load_bob_actor("chain_chomp")
	_visual_interpolator.add_visual(_model)
	_home_position = global_position
	pivot = global_position
	_floor_y = global_position.y
	for i in range(5):
		segments.append(Vector3.ZERO)
	for i in range(4):
		var ball := preload("res://assets/bob_objects/actor.gd").new()
		ball.name = "ChainBall%d" % (i + 1)
		ball.top_level = true
		add_child(ball)
		ball.load_bob_actor("chain_ball")
		ball.global_position = pivot + Vector3.UP * 0.4
		ball.reset_physics_interpolation()
		_visual_interpolator.add_visual(ball)
		balls.append(ball)
	_queue_setup()

func _queue_setup() -> void:
	if _setup_pending or not is_inside_tree():
		return
	_setup_pending = true
	_setup.call_deferred()

func _setup() -> void:
	_setup_pending = false
	if not is_inside_tree():
		return
	var scene := get_tree().current_scene
	if not is_instance_valid(mario) and scene != null:
		mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(gate):
		var nearest := INF
		for candidate in get_tree().get_nodes_in_group("chain_chomp_gates"):
			var distance: float = global_position.distance_squared_to(candidate.global_position)
			if distance < nearest:
				nearest = distance
				gate = candidate
	if not is_instance_valid(post):
		var parent := get_parent()
		if parent == null:
			return
		post = preload("res://assets/poundable_pole_3d.tscn").instantiate() as PoundablePole3D
		post.interpolate = interpolate
		parent.add_child(post)
		post.global_position = global_position
		post._home = post.global_position
		post.mario = mario
	if not post.fully_pounded.is_connected(release_from_post):
		post.fully_pounded.connect(release_from_post)
	post.reset_physics_interpolation()
	post.reset_visual_interpolation()
	reset_physics_interpolation()
	_visual_interpolator.reset()
	_setup_query_pending = true

func _initialize_floor_from_physics() -> bool:
	if _floor_initialized:
		return true
	if not is_instance_valid(post):
		return false
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.0, global_position + Vector3.DOWN * 20.0, collision_mask)
	query.exclude = _floor_exclusions()
	var floor_hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not floor_hit.is_empty():
		_floor_y = floor_hit.position.y
		global_position.y = _floor_y
		pivot = global_position
		_home_position = global_position
		post.global_position.y = _floor_y
		post._home = post.global_position
	post.reset_physics_interpolation()
	post.reset_visual_interpolation()
	reset_physics_interpolation()
	_visual_interpolator.reset()
	_floor_initialized = true
	return true

func _physics_process(delta: float) -> void:
	if _setup_query_pending and is_instance_valid(PhysicsSpaceQuery3D.state_for(self)):
		if not is_instance_valid(post):
			_queue_setup()
		else:
			_setup_query_pending = not _initialize_floor_from_physics()
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		_tick()

func _mario_position() -> Vector3:
	if is_instance_valid(mario):
		if mario._mario_interpolator.mario_state_current != null:
			return mario._mario_interpolator.mario_state_current.position + mario.collision_position_offset
		return mario.global_position
	return global_position + Vector3.FORWARD * 5.0

func receive_object_attack() -> void:
	if state != State.DONE:
		_object_attack_pending = true

func _apply_object_attack() -> void:
	# chain_chomp_act_move applies obj_check_attacks after movement and tethering.
	_object_attack_pending = false
	lunging = true
	chain_length = 900.0 / 5.0 / LibSM64.scale_factor
	speed = 0.0
	speed_y = 300.0 / LibSM64.scale_factor
	target_pitch = -TAU * 0x3000 / 65536.0
	gravity = -0.04

func release_from_post() -> void:
	if state != State.CHAINED:
		return
	state = State.RELEASE_WAIT
	timer = 0
	speed = 0.0
	speed_y = 0.0
	released.emit()
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound_global(LibSM64.SOUND_GENERAL2_RIGHT_ANSWER)

func _process(_delta: float) -> void:
	var alpha := VisualInterpolator.fraction(_accumulator, interpolate)
	_visual_interpolator.render(alpha)
	if _model != null:
		_model.pose_between(animation_previous, animation_frame, alpha)

func _tick() -> void:
	_visual_interpolator.begin_tick()
	_simulate_tick()
	_visual_interpolator.end_tick()
	if is_instance_valid(_release_cutscene):
		_release_cutscene.advance_tick()

func _simulate_tick() -> void:
	if state == State.DONE or (is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL and not (is_instance_valid(_release_cutscene) and _release_cutscene.active)):
		return
	if not is_instance_valid(mario):
		var scene := get_tree().current_scene
		if scene != null:
			mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	var distance := global_position.distance_to(_mario_position())
	if state == State.CHAINED:
		if chain_active and distance > 40.0:
			chain_active = false
			visible = false
			for ball in balls: ball.visible = false
			speed = 0
			speed_y = 0
			return
		if not chain_active:
			if _home_position.distance_to(_mario_position()) >= 30.0:
				return
			chain_active = true
			global_position = _home_position
			pivot = _home_position
			segments.fill(Vector3.ZERO)
			chain_length = 1.5
			part_length = 1.5
			lunging = false
			timer = 0
			visible = true
			for ball in balls: ball.visible = true
	var toward := _mario_position() - global_position
	var target_yaw := atan2(toward.x, toward.z)
	animation_previous = animation_frame
	_freeze_animation = false
	_simulation_ticks += 1
	timer += 1
	if state == State.CHAINED:
		if not lunging:
			gravity = -0.04
			chain_length = move_toward(chain_length, 1.5, 0.04)
			part_length = chain_length
			pitch = move_toward(pitch, 0.0, TAU * 0x100 / 65536.0)
			if grounded:
				yaw = rotate_toward(yaw, target_yaw, TAU * 0x400 / 65536.0)
				if absf(wrapf(yaw - target_yaw, -PI, PI)) < TAU * 0x800 / 65536.0:
					if timer > 30:
						if is_zero_approx(animation_frame):
							_freeze_animation = true
							if timer > 40:
								lunging = true
								chain_length = 1.8
								speed = 1.4
								speed_y = 0.2
								gravity = 0
								target_pitch = -atan2(speed_y, speed)
								_sound(LibSM64.SOUND_GENERAL_CHAIN_CHOMP2)
						else:
							timer -= 1
					else:
						speed = 0
				else:
					speed = 0.1
					speed_y = 0.2
					_sound(LibSM64.SOUND_GENERAL_CHAIN_CHOMP1)
			else:
				yaw = rotate_toward(yaw, target_yaw, TAU * 400 / 65536.0)
				timer = 0
		else:
			pitch = move_toward(pitch, target_pitch, TAU * 0x400 / 65536.0)
			if not is_zero_approx(speed):
				if restricted:
					speed = 0
					speed_y = 0
					recoil_size = 0.3
				part_length = minf(9.0 - global_position.distance_to(pivot), 2.2) / 2.2 * chain_length
				timer = 0
			else:
				# Preserve the native offset-angle convention and signed chain shake.
				var offset: Vector3 = segments[0]
				yaw = rotate_toward(yaw, atan2(offset.x, offset.z), TAU * 0x1000 / 65536.0)
				if recoil_size != 0:
					recoil_size = move_toward(recoil_size, 0.0, 0.008)
				else:
					lunging = false
				part_length = recoil_size * (-1.0 if (_simulation_ticks & 1) != 0 else 1.0)
			if timer < 30:
				_freeze_animation = true
	elif state == State.RELEASE_WAIT:
		if not _cutscene_started and grounded and is_instance_valid(mario) and mario.id >= 0:
			if not is_instance_valid(_release_cutscene):
				_release_cutscene = preload("res://assets/chain_chomp_cutscene.gd").new()
				add_child(_release_cutscene)
			_cutscene_started = _release_cutscene.begin(self,mario)
			if _cutscene_started: timer = 0
		if not _cutscene_started and is_instance_valid(mario) and mario.id >= 0:
			gravity = -0.04
			speed = 0
			timer = 0
			_move_native()
			_update_chain()
			return
		gravity = -0.04
		speed = 0
		yaw = rotate_toward(yaw, target_yaw, TAU * 800 / 65536.0)
		# Native s16 yaw wraps every turn. rotate_toward can instead retain
		# whole revolutions, so compare directions before resetting the wait.
		if not is_zero_approx(wrapf(yaw - target_yaw, -PI, PI)):
			timer = 0
		else:
			yaw = target_yaw
		if grounded and timer > 60:
			state = State.RELEASE_BOUNCE
			bounces = 0
			timer = 0
	elif state == State.RELEASE_BOUNCE:
		chain_length = move_toward(chain_length, 1.5, 0.04)
		part_length = chain_length
		if grounded:
			if bounces < 5:
				bounces += 1
				yaw = target_yaw + (PI / 4.0 if (SM64RNG.random_u16() & 1) != 0 else -PI / 4.0)
				speed = 0.3
				speed_y = 0.5
				_sound(LibSM64.SOUND_GENERAL_CHAIN_CHOMP1)
			else:
				state = State.BREAK_GATE
				_gate_target = gate.global_position + Vector3(-1.16, 0, -0.06) if is_instance_valid(gate) else Vector3(-5.62, _floor_y, 14.5)
				yaw = atan2(_gate_target.x - global_position.x, _gate_target.z - global_position.z)
				speed = Vector2(_gate_target.x - global_position.x, _gate_target.z - global_position.z).length() / 8.0
				speed_y = 0.5
				timer = 0
	elif state == State.BREAK_GATE and _gate_hit and grounded:
		state = State.JUMP_AWAY
		timer = 0
		# (3288, -1770) -> (1770, 3288), not the opposite corner of the map.
		var escape := Vector3(17.7, _floor_y, 32.88)
		yaw = atan2(escape.x - global_position.x, escape.z - global_position.z)
		speed = Vector2(escape.x - global_position.x, escape.z - global_position.z).length() / 50.0
		speed_y = 1.2
	elif state == State.JUMP_AWAY and grounded and timer > 1:
		state = State.DONE
		if is_instance_valid(_release_cutscene):
			_release_cutscene.finish_tracking()
		visible = false
		for ball in balls: ball.queue_free()
		return
	_move_native()
	if state == State.BREAK_GATE and not _gate_hit and not _last_wall_normal.is_zero_approx():
		_break_gate()
	_update_chain()
	global_rotation = Vector3(0, yaw, 0)
	if _model != null:
		_model.rotation = Vector3(pitch, 0, 0)
	if _object_attack_pending or _mario_attacks():
		_apply_object_attack()
	_damage_ticks = maxi(0, _damage_ticks - 1)
	if state == State.CHAINED and is_instance_valid(mario) and mario.id >= 0 and _damage_ticks == 0:
		var offset := _mario_position() - global_position
		# obj_set_hitbox multiplies radius/height by bhvChainChomp's scale 2.
		if Vector2(offset.x, offset.z).length() < 1.6 and offset.y > -1.6 and offset.y < 1.6 and (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) == 0:
			mario.take_damage(3, 0, global_position)
			_damage_ticks = 30
	if not _freeze_animation:
		animation_frame = fposmod(animation_frame + 1, 20)

func _floor_exclusions() -> Array[RID]:
	var exclusions: Array[RID] = [get_rid()]
	if is_instance_valid(post) and is_instance_valid(post.collider):
		var rid := LibSM64SurfaceHandlerBase.object_collision_rid(post.collider)
		if rid.is_valid(): exclusions.append(rid)
	return exclusions

func _move_native() -> void:
	_last_wall_normal = Vector3.ZERO
	var horizontal := Vector3(sin(yaw), 0, cos(yaw)) * speed
	var next := global_position + horizontal
	# Native oWallHitboxRadius is 0 before release, then 200 after the initial wait.
	if state in [State.RELEASE_BOUNCE, State.BREAK_GATE, State.JUMP_AWAY] and PhysicsSpaceQuery3D.state_for(self) != null:
		for index in 8:
			var radial := Vector3(sin(index * TAU / 8), 0, cos(index * TAU / 8)) * 2.0
			var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.6, next + Vector3.UP * 0.6 + radial, collision_mask)
			ray.exclude = _floor_exclusions()
			var wall := PhysicsSpaceQuery3D.intersect_ray(self, ray)
			if not wall.is_empty() and absf(wall.normal.y) < 0.5:
				_last_wall_normal = wall.normal
				var away: float = (next - wall.position).dot(wall.normal)
				if away < 2.0:
					next += wall.normal * (2.0 - away)
				break
	speed_y = maxf(-0.78, speed_y + gravity)
	next.y += speed_y
	var ray := PhysicsRayQueryParameters3D.create(Vector3(next.x, maxf(global_position.y, next.y) + 1.0, next.z), Vector3(next.x, -110, next.z), collision_mask)
	ray.exclude = _floor_exclusions()
	var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, ray)
	var floor_height := _floor_y if floor_hit.is_empty() else float(floor_hit.position.y)
	grounded = next.y <= floor_height
	if grounded:
		next.y = floor_height
		if speed_y < 0: speed_y *= -0.5
	global_position = next

func _mario_attacks() -> bool:
	if state != State.CHAINED or not is_instance_valid(mario) or mario.id < 0:
		return false
	if mario.spin_attack_reaches(global_position + Vector3.UP * 1.6, 1.6):
		if mario.claim_spin_hit(self):
			_damage_ticks = 30
			return true
		return false
	var offset := _mario_position() - global_position
	if Vector2(offset.x, offset.z).length() >= 1.97 or offset.y <= -1.6 or offset.y >= 3.2:
		return false
	var action := int(mario.action)
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	var toward := Vector3(-offset.x, 0, -offset.z).normalized()
	var flags := int(mario.flags)
	if action in [LibSM64.ACT_PUNCHING, LibSM64.ACT_MOVE_PUNCHING, LibSM64.ACT_JUMP_KICK]:
		return ((flags & (LibSM64.MARIO_PUNCHING | LibSM64.MARIO_KICKING)) != 0 and forward.dot(toward) >= 0.5) or ((flags & LibSM64.MARIO_TRIPPING) != 0 and forward.dot(toward) >= 0)
	return action in [LibSM64.ACT_GROUND_POUND, LibSM64.ACT_GROUND_POUND_LAND, LibSM64.ACT_SLIDE_KICK, LibSM64.ACT_SLIDE_KICK_SLIDE] or ((action & LibSM64.ACT_FLAG_RIDING_SHELL) != 0)

func _break_gate() -> void:
	if state != State.BREAK_GATE or _gate_hit:
		return
	_gate_hit = true
	if is_instance_valid(gate): gate.break_gate()
	hit_gate.emit()
	var reflected := Vector3(sin(yaw), 0, cos(yaw)).bounce(_last_wall_normal)
	yaw = atan2(reflected.x, reflected.z)
	speed *= 0.4

func _update_chain() -> void:
	var offset := global_position - pivot
	restricted = offset.length() > chain_length * 5.0
	if restricted:
		offset = offset.normalized() * chain_length * 5.0
		if state == State.CHAINED:
			global_position = pivot + offset
		else:
			pivot = global_position - offset
	segments[0] = offset
	for i in range(1, 5):
		var segment := segments[i]
		segment.y = maxf(0.0, segment.y + (speed_y if speed_y < 0 else -0.2))
		var delta := segment - segments[i - 1]
		if delta.length() > absf(part_length):
			delta = delta.normalized() * part_length
		segment = segments[i - 1] + delta
		var limit := chain_length * (5 - i)
		if segment.length() > limit:
			segment = segment.normalized() * limit
		segments[i] = segment
		balls[i - 1].global_position = pivot + segment + Vector3.UP * 0.4

func _sound(sound: int) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(sound, global_position, 1.0, get_instance_id())
