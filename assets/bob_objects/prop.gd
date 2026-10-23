extends "res://assets/sm64_object.gd"
enum Kind { SIGN, HEART, LIFE, SECRET, LIFE_TRIGGER, POLE_LIFE }
@export var kind := Kind.SIGN
var population: Node3D
var dialog_id := 0
var used := false
var was_b := false
var was_a := false
var floor_initialized := false
var collider: MeshInstance3D
var handler: LibSM64SurfaceObjectsHandler
var spin_velocity := 400
var total_spin := 0
var touching := false
var visual: Node3D
var age := 0
var launched := false
var velocity_y := 0.0
var hidden_life := false
var life_heading := -PI / 2.0
var life_pitch := -PI / 2.0
var life_fade := 0
var home := Vector3.ZERO
var pole_spawned := false
var pole_trigger_bits := 0

func _ready() -> void:
	super._ready()
	if kind == Kind.SIGN:
		process_physics_priority = -10
	home = global_position
	if kind == Kind.SIGN or kind == Kind.HEART:
		visual = preload("res://assets/bob_objects/actor.gd").new()
		add_child(visual)
		visual.load_bob_actor("wooden_signpost" if kind == Kind.SIGN else "heart")
	elif kind in [Kind.LIFE, Kind.POLE_LIFE]:
		visual = Node3D.new()
		add_child(visual)
		_mushroom()
		if hidden_life or kind == Kind.POLE_LIFE:
			visual.hide()
	if is_instance_valid(visual):
		history.add_visual(visual)

func _mushroom() -> void:
	var actor := preload("res://assets/bob_objects/actor.gd").new()
	visual.add_child(actor)
	actor.load_bob_actor("mushroom_1up")
	actor.position.y = 0.3

func _physics_process(delta: float) -> void:
	if kind == Kind.SIGN and not floor_initialized:
		if not preload("res://assets/bob_objects/surface.gd").drop_to_floor(self):
			return
		floor_initialized = true
		home = global_position
		collider = preload("res://assets/bob_objects/surface.gd").collider(self, "sign")
		handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
		if is_instance_valid(handler) and LibSM64Global.mario_texture != null:
			handler.load_surface_object(collider)
		history.reset()
	super._physics_process(delta)

func _input(event: InputEvent) -> void:
	if kind != Kind.SIGN or not floor_initialized or not is_instance_valid(mario) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or event.is_echo():
		return
	if (event.is_action_pressed(mario.mario_inputs_button_a) or event.is_action_pressed(mario.mario_inputs_button_b)) and can_read_sign():
		if read_sign():
			get_viewport().set_input_as_handled()

func can_read_sign() -> bool:
	var offset := mario_position() - global_position
	if Vector2(offset.x, offset.z).length() >= 1.87 or offset.y < -1.6 or offset.y > 0.8:
		return false
	var front := global_basis.z.normalized()
	var lateral := Vector3(offset.x, 0, offset.z).normalized()
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	return front.dot(lateral) >= 0.0 and forward.dot(-front) >= 0.0 and mario.action in [LibSM64.ACT_IDLE, LibSM64.ACT_WALKING, LibSM64.ACT_DECELERATING, LibSM64.ACT_BRAKING, LibSM64.ACT_PANTING]

func contact(radius: float, height := 1.8) -> bool:
	var offset := mario_position() - global_position
	return (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) == 0 and Vector2(offset.x, offset.z).length() < radius and offset.y > -1.6 and offset.y < height

func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	age += 1
	var b := Input.is_action_pressed(mario.mario_inputs_button_b)
	var a := Input.is_action_pressed(mario.mario_inputs_button_a)
	var pressed := (b and not was_b) or (a and not was_a)
	was_b = b
	was_a = a
	match kind:
		Kind.SIGN:
			if pressed and floor_initialized and can_read_sign():
				read_sign()
		Kind.HEART:
			var inside := contact(0.87, 0.5)
			if inside:
				if not touching:
					sound(LibSM64.SOUND_GENERAL_HEART_SPIN)
				spin_velocity = int(200.0 * mario.forward_velocity * LibSM64.scale_factor * STEP) + 1000
			else:
				spin_velocity -= 50
				if spin_velocity < 400:
					spin_velocity = 400
					total_spin = 0
			touching = inside
			total_spin += spin_velocity
			if total_spin >= 65536:
				total_spin -= 65536
				LibSM64.mario_heal(mario.id, 4)
			visual.rotate_y(spin_velocity * TAU / 65536.0)
		Kind.SECRET:
			if not used and contact(1.37, 1.0):
				used = true
				population.collect_secret(self)
		Kind.LIFE_TRIGGER:
			if not used and contact(1.37, 1.0):
				used = true
				population.collect_life_trigger(self)
		Kind.LIFE, Kind.POLE_LIFE:
			if kind == Kind.POLE_LIFE and not launched:
				population.check_pole_life(self)
			if (not hidden_life and kind != Kind.POLE_LIFE) or launched:
				_tick_life()

func _tick_life() -> void:
	if not launched:
		visual.visible = global_position.distance_to(mario_position()) < 30.0
		if contact(0.67, 0.3):
			collect_life()
		return
	var forward_speed := 0.0
	if age <= 38:
		if age <= 5:
			velocity_y = 0.4
		else:
			life_pitch -= PI / 8.0
			velocity_y = cos(life_pitch) * 0.3 + 0.02
			forward_speed = -sin(life_pitch) * 0.3
	elif kind == Kind.POLE_LIFE:
		var toward := mario_position() + Vector3.UP * 1.2 - global_position
		life_heading = rotate_toward(life_heading, atan2(toward.x, toward.z), PI / 8.0)
		life_pitch = rotate_toward(life_pitch, atan2(toward.y, Vector2(toward.x, toward.z).length()), PI / 8.0)
		velocity_y = sin(life_pitch) * 0.3
		forward_speed = cos(life_pitch) * 0.3
	else:
		var away := global_position - mario_position()
		life_heading = atan2(away.x, away.z)
		forward_speed = 0.08
		velocity_y = maxf(-0.75, velocity_y - 0.03)
	var move := Vector3(sin(life_heading), 0, cos(life_heading)) * forward_speed
	var next := global_position + move + Vector3.UP * velocity_y
	if age > 38 and kind != Kind.POLE_LIFE and life_fade == 0:
		var wall_query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3, next + Vector3.UP * 0.3, 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
		var wall := PhysicsSpaceQuery3D.intersect_ray(self, wall_query)
		if not wall.is_empty() and absf(wall.normal.y) < 0.5:
			next.x = global_position.x
			next.z = global_position.z
			life_fade = 1
	var query := PhysicsRayQueryParameters3D.create(next + Vector3.UP * 0.37, Vector3(next.x, -110, next.z), 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not floor_hit.is_empty() and next.y < floor_hit.position.y:
		next.y = floor_hit.position.y
		velocity_y = 0
	global_position = next
	if age > 38 and contact(0.67, 0.3):
		collect_life()
	if kind != Kind.POLE_LIFE and age > 38 and life_fade == 0 and global_position.distance_to(mario_position()) > 30:
		life_fade += 1
	if life_fade > 0:
		life_fade += 1
		visual.visible = (life_fade & 1) == 0
		if life_fade > 30:
			queue_free()
	elif kind != Kind.POLE_LIFE:
		visual.visible = global_position.distance_to(mario_position()) < 30.0

func read_sign() -> bool:
	if get_tree().get_first_node_in_group("sm64_dialog") != null:
		return false
	var dialog := preload("res://assets/sm64_dialog.gd").new()
	add_child(dialog)
	return dialog.show_dialog(mario, dialog_id)

func reveal_life() -> void:
	if launched:
		return
	launched = true
	age = 0
	velocity_y = 0.4
	visual.show()
	sound(LibSM64.SOUND_GENERAL2_1UP_APPEAR)

func collect_life() -> void:
	if used:
		return
	used = true
	mario.add_lives(1)
	sound(LibSM64.SOUND_GENERAL_COLLECT_1UP)
	queue_free()
