class_name Cannon3D
extends "res://assets/sm64_object.gd"
## cannon.inc.c / cannon_door.inc.c; aiming feeds native ACT_SHOT_FROM_CANNON.
enum State { CLOSED, ZOOM, OPENING, IDLE, RISE, ROTATE_YAW, ROTATE_PITCH, AIM, RESET }
@export var course := 1
@export_range(0, 255) var yaw_parameter := 0
@export var always_open := false
var state := State.CLOSED
var timer := 0
var pitch := 0.0
var aim_offset := 0.0
var yaw := 0.0
var base: Node3D
var barrel: Node3D
var lid: MeshInstance3D
var lid_visual: Node3D
var surface_handler: LibSM64SurfaceObjectsHandler
var rise_jitter := Vector3.ZERO
var aim_camera: Camera3D
var previous_camera: Camera3D
var previous_mode: int
var previous_process := true
var reticle: CanvasLayer
var home := Vector3.ZERO
var was_a := false

func _ready() -> void:
	super._ready()
	if not act_enabled:
		return
	home = global_position
	yaw = TAU * yaw_parameter / 256.0 - PI / 2.0
	base = preload("res://assets/bob_objects/actor.gd").new()
	add_child(base)
	base.load_bob_actor("cannon_base")
	barrel = preload("res://assets/bob_objects/actor.gd").new()
	add_child(barrel)
	barrel.load_bob_actor("cannon_barrel")
	lid = preload("res://assets/bob_objects/surface.gd").collider(self, "cannon_lid")
	# Older scene roots include upside-down rotations from imported models.
	# Physics and source display lists use an upright world transform.
	var placed_yaw := atan2(-global_basis.x.z, global_basis.x.x)
	lid.global_transform = Transform3D(Basis(Vector3.UP, placed_yaw), home)
	lid_visual = preload("res://assets/bob_objects/actor.gd").new()
	add_child(lid_visual)
	lid_visual.load_bob_actor("cannon_lid")
	_find_surface_handler()
	history.add_visual(base)
	history.add_visual(barrel)
	history.add_visual(lid_visual)
	_bind_lid.call_deferred()
	if always_open or SaveManager.is_cannon_unlocked(course):
		_set_state(State.IDLE)
	_update_visuals()

func _set_state(value: State) -> void:
	state = value
	timer = -1

func _tick() -> void:
	match state:
		State.CLOSED:
			if SaveManager.is_cannon_unlocked(course):
				_set_state(State.ZOOM)
		State.ZOOM:
			if timer == 60:
				_set_state(State.OPENING)
		State.OPENING:
			if timer == 0:
				sound(LibSM64.SOUND_GENERAL_CANNON_UP)
			if timer < 30:
				lid.global_position.y -= 0.5 / LibSM64.scale_factor
			elif timer < 80:
				lid.global_position.z += 4.0 / LibSM64.scale_factor
			else:
				_set_state(State.IDLE)
		State.IDLE:
			if can_enter(mario_position()):
				enter(mario)
		State.RISE:
			var shake := (float((timer / 2) & 1) - 0.5) * 0.02
			rise_jitter += Vector3(-shake, 0, shake)
			if timer == 0:
				sound(LibSM64.SOUND_OBJ_CANNON1)
			if timer > 67:
				_set_state(State.ROTATE_YAW)
		State.ROTATE_YAW:
			if timer == 0:
				sound(LibSM64.SOUND_OBJ_CANNON2)
			if timer >= 6 and timer < 22:
				yaw = TAU * yaw_parameter / 256.0 - PI / 2.0 + sin((timer - 5) * TAU * 0x400 / 65536.0) * PI / 2.0
			if timer >= 26:
				_set_state(State.ROTATE_PITCH)
		State.ROTATE_PITCH:
			if timer == 0:
				sound(LibSM64.SOUND_OBJ_CANNON3)
			if timer >= 4 and timer < 20:
				pitch = sin((timer - 3) * TAU * 0x400 / 65536.0) * PI / 4.0
			if timer >= 25:
				yaw = TAU * yaw_parameter / 256.0 - PI / 2.0
				pitch = PI / 4.0
				_set_state(State.AIM)
				_begin_aim()
		State.AIM:
			var stick := Input.get_vector(mario.mario_inputs_stick_left, mario.mario_inputs_stick_right, mario.mario_inputs_stick_up, mario.mario_inputs_stick_down)
			aim(stick)
			var a := Input.is_action_pressed(mario.mario_inputs_button_a)
			if a and not was_a:
				fire()
			was_a = a
		State.RESET:
			if timer > 3:
				_set_state(State.IDLE)
	_update_visuals()
	timer += 1

func _find_surface_handler() -> void:
	if is_instance_valid(surface_handler):
		return
	# Packed scene children enter before current_scene points at the new level.
	var context: Node = get_parent()
	while context != null:
		var candidate := context.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
		if candidate != null:
			surface_handler = candidate
			return
		context = context.get_parent()

func _bind_lid() -> void:
	_find_surface_handler()
	if state in [State.CLOSED, State.ZOOM, State.OPENING] and is_instance_valid(surface_handler) and LibSM64Global.mario_texture != null:
		surface_handler.load_surface_object(lid)

func can_enter(point: Vector3) -> bool:
	if state != State.IDLE or not is_instance_valid(mario) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) != 0:
		return false
	# bhvCannon subtracts 340 before SET_HOME, then SET_HITBOX(150,150).
	# The 160-unit Mario cylinder must overlap that underground cylinder.
	var offset := point - (home - Vector3.UP * 3.4)
	return Vector2(offset.x, offset.z).length() < 1.87 and offset.y > -1.6 and offset.y < 1.5

func enter(player: LibSM64Mario) -> void:
	if state != State.IDLE or player.id < 0 or player.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	mario = player
	if mario.has_meta(BobOmb3D.OWNER_META):
		var held_object: Variant = mario.get_meta(BobOmb3D.OWNER_META)
		if is_instance_valid(held_object) and held_object.has_method("drop_from_holder"):
			held_object.drop_from_holder()
	previous_mode = mario.play_mode
	previous_process = mario.is_processing()
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	mario.set_process(false)
	mario._mesh_instance.visible = false
	mario.teleport(home + Vector3.UP * 0.1)
	rise_jitter = Vector3.ZERO
	pitch = 0.0
	yaw = TAU * yaw_parameter / 256.0 - PI / 2.0
	_set_state(State.RISE)

func _begin_aim() -> void:
	previous_camera = get_viewport().get_camera_3d()
	aim_camera = Camera3D.new()
	add_child(aim_camera)
	aim_camera.global_position = home + Vector3.UP * 0.1
	aim_camera.current = true
	reticle = CanvasLayer.new()
	add_child(reticle)
	var cross := Label.new()
	cross.text = "+"
	cross.add_theme_font_size_override("font_size", 40)
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	cross.position = Vector2(-12, -24)
	reticle.add_child(cross)
	aim_offset = 0.0
	was_a = Input.is_action_pressed(mario.mario_inputs_button_a)
	_update_aim_camera()

func aim(stick: Vector2) -> void:
	pitch = clampf(pitch - stick.y * 80.0 * 10.0 * TAU / 65536.0, 0, TAU * 0x38e3 / 65536.0)
	aim_offset = clampf(aim_offset - stick.x * 80.0 * 10.0 * TAU / 65536.0, -PI / 2, PI / 2)
	yaw = TAU * yaw_parameter / 256.0 - PI / 2.0 + aim_offset
	_update_aim_camera()

func launch_direction() -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))

func _update_aim_camera() -> void:
	if is_instance_valid(aim_camera):
		aim_camera.look_at(aim_camera.global_position + launch_direction(), Vector3.UP)

func fire() -> void:
	if state != State.AIM:
		return
	var direction := launch_direction()
	mario.teleport(home + Vector3.UP * 0.1 + direction * 120.0 / LibSM64.scale_factor)
	mario.action = LibSM64.ACT_SHOT_FROM_CANNON
	mario.face_angle = yaw + PI / 2.0
	mario.forward_velocity = 100.0 * cos(pitch) / (LibSM64.scale_factor * STEP)
	mario.velocity = direction * 100.0 / (LibSM64.scale_factor * STEP)
	_restore_player()
	sound(LibSM64.SOUND_OBJ_POUNDING_CANNON)
	sound(LibSM64.SOUND_ACTION_FLYING_FAST)
	_set_state(State.RESET)

func _restore_player() -> void:
	if is_instance_valid(mario):
		mario.play_mode = previous_mode
		mario.set_process(previous_process)
		mario._mesh_instance.visible = true
	if is_instance_valid(previous_camera):
		previous_camera.current = true
	if is_instance_valid(aim_camera):
		aim_camera.queue_free()
	if is_instance_valid(reticle):
		reticle.queue_free()

func _update_visuals() -> void:
	_find_surface_handler()
	var covered := state in [State.CLOSED, State.ZOOM, State.OPENING]
	lid_visual.visible = covered
	lid_visual.global_transform = lid.global_transform
	if not covered:
		lid.remove_from_group("libsm64_surface_objects")
		LibSM64SurfaceHandlerBase.disable_object_collision(lid)
		if is_instance_valid(surface_handler) and surface_handler.get_surface_object_id(lid) >= 0:
			surface_handler.delete_surface_object(lid)
	elif is_instance_valid(surface_handler) and surface_handler.get_surface_object_id(lid) >= 0:
		surface_handler.move_surface_object_now(lid)
	var nearby := home.distance_to(mario_position()) < 5.0
	base.visible = state in [State.RISE, State.ROTATE_YAW, State.ROTATE_PITCH] or (state == State.IDLE and nearby)
	barrel.visible = base.visible
	var height := -3.4
	if state == State.RISE:
		height += minf(69, timer + 1) * 0.05
	elif state in [State.ROTATE_YAW, State.ROTATE_PITCH]:
		height += 3.45
	var at := home + Vector3.UP * height + (rise_jitter if state != State.IDLE else Vector3.ZERO)
	base.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	# Source cannon geometry points along +Y, not the imported model's +Z.
	barrel.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), at)

func _exit_tree() -> void:
	if state in [State.RISE, State.ROTATE_YAW, State.ROTATE_PITCH, State.AIM]:
		_restore_player()
