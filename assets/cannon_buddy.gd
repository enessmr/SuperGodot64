extends "res://assets/sm64_object.gd"
const NPC_COLLISION = preload("res://assets/npc_collision.gd")
@export var course := 1
@export var opens_cannons := true
@export var dialog_id := 3
var talking := false
var was_b := false
var was_a := false
var actor: Node3D
var floor_initialized := false
var heading := -PI / 2.0
var frame := 0.0
var _previous_frame := 0.0
func _ready() -> void:
	super._ready()
	process_physics_priority = -10
	if not act_enabled:
		return
	actor = preload("res://assets/bob_objects/actor.gd").new()
	add_child(actor)
	actor.load_bob_actor("bobomb")
	history.add_visual(actor)
func _physics_process(delta: float) -> void:
	if not act_enabled:
		return
	if not floor_initialized:
		if not preload("res://assets/bob_objects/surface.gd").drop_to_floor(self):
			return
		floor_initialized = true
		history.reset()
	super._physics_process(delta)
	NPC_COLLISION.push_mario(mario, global_position, 0.8, 1.5)
func _process(delta: float) -> void:
	super._process(delta)
	if actor != null:
		actor.pose_between(_previous_frame, frame, History.fraction(accumulator, interpolate))
func _input(event: InputEvent) -> void:
	if not act_enabled or not floor_initialized or not is_instance_valid(mario) or talking or not preload("res://assets/sm64_dialog.gd").mario_ready_to_speak(mario) or event.is_echo():
		return
	var offset := global_position - mario_position()
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	if Vector2(offset.x, offset.z).length() < 1.02 and absf(offset.y) < 1.13 and forward.dot(Vector3(offset.x, 0, offset.z).normalized()) >= 0 and (event.is_action_pressed(mario.mario_inputs_button_a) or event.is_action_pressed(mario.mario_inputs_button_b)):
		talk()
		get_viewport().set_input_as_handled()
func _tick() -> void:
	_previous_frame = frame
	var down := Input.is_action_pressed(mario.mario_inputs_button_b)
	var a := Input.is_action_pressed(mario.mario_inputs_button_a)
	var pressed := (down and not was_b) or (a and not was_a)
	was_b = down
	was_a = a
	if talking or not preload("res://assets/sm64_dialog.gd").mario_ready_to_speak(mario):
		return
	frame += 1
	var toward := mario_position() - global_position
	if toward.length() < 10:
		heading = rotate_toward(heading, atan2(toward.x, toward.z), TAU * 0x240 / 65536.0)
		actor.rotation.y = heading
	if get_tree().get_first_node_in_group("sm64_dialog") != null or Vector2(toward.x, toward.z).length() > 1.02 or toward.y < -1.6 or toward.y > 1.13:
		return
	var forward := Vector3(-cos(mario.face_angle), 0, sin(mario.face_angle))
	if pressed and forward.dot(Vector3(-toward.x, 0, -toward.z).normalized()) >= 0:
		talk()
func talk() -> void:
	talking = true
	var dialog := preload("res://assets/sm64_dialog.gd").new()
	add_child(dialog)
	var opens_id := dialog_id
	if opens_cannons:
		var course_match := course == CustomGlobals.course_number
		# BOB uses DIALOG_004/105; non-BOB courses use DIALOG_047/106.
		opens_id = 105 if course_match else 106
		if not SaveManager.is_cannon_unlocked(course):
			opens_id = 4 if course_match else 47
	if not dialog.show_dialog(mario, opens_id):
		talking = false
		return
	dialog.closed.connect(func():
		if opens_cannons:
			SaveManager.unlock_cannon(course)
		talking = false)
