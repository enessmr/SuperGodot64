extends "res://assets/sm64_object.gd"
const NPC_COLLISION = preload("res://assets/npc_collision.gd")
## Rooftop NPC: yoshi.inc.c. Its reward lasts for this game session.
const ANGLE := TAU / 65536.0
const HOMES := [Vector3(0,3174,-5625),Vector3(-1364,3174,-5912),Vector3(-1403,3174,-4609),Vector3(-1004,3174,-5308)]
var population: Node3D
var actor: Yoshi3D
var state := 0
var timer := 0
var chosen_home := 0
var target := Vector3.ZERO
var yaw := 0.0
var target_yaw := 0.0
var velocity_y := 0.0
var frame := 0.0
var previous_frame := 0.0
var clip := 0
var previous_clip := 0
var floor_initialized := false
var talking := false
var owns_player := false
var shot: Node
var riding: bool:
	get: return is_instance_valid(actor) and actor.mounted
# Shared object-cutscene renderer reads the native accumulator under this name.
var _accumulator: float:
	get: return accumulator

func _ready() -> void:
	super._ready()
	actor = preload("res://models/yoshi3d.tscn").instantiate() as Yoshi3D
	actor.mario = mario
	actor.managed_by_npc = true
	actor.autoplay = false
	add_child(actor)
	actor.mounted_changed.connect(_on_actor_mounted_changed)
	history.add_visual(actor)
	target = population.to_world(HOMES[0])

func _input(event: InputEvent) -> void:
	if riding or state > 1 or not is_instance_valid(mario) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL or event.is_echo(): return
	if not (event.is_action_pressed(mario.mario_inputs_button_a) or event.is_action_pressed(mario.mario_inputs_button_b)): return
	var offset := global_position-mario_position()
	var forward := Vector3(-cos(mario.face_angle),0,sin(mario.face_angle))
	if Vector2(offset.x,offset.z).length() < 1.97 and offset.y > -1.5 and offset.y < 1.6 and forward.dot(Vector3(offset.x,0,offset.z)) >= 0 and (int(mario.action)&LibSM64.ACT_FLAG_AIR) == 0:
		if not actor.can_mount():
			state = 2
			timer = 0
			LibSM64.play_music(LibSM64.SEQ_PLAYER_ENV,LibSM64.SEQ_EVENT_SOLVE_PUZZLE)
			get_viewport().set_input_as_handled()

func _mount() -> void:
	actor.mount()

func _dismount() -> void:
	actor.dismount()

func _on_actor_mounted_changed(is_mounted: bool) -> void:
	if is_mounted:
		state = 0
		floor_initialized = true
	else:
		global_position = actor.global_position
		actor.position = Vector3.ZERO
		yaw = actor.rotation.y
		history.reset()
	chosen_home = 0
	target = population.to_world(HOMES[0])
	timer = 0

func _tick() -> void:
	previous_frame = frame
	previous_clip = clip
	if riding:
		global_position = actor.global_position
		actor.position = Vector3.ZERO
		return
	NPC_COLLISION.push_mario(mario, global_position, 1.1, 2.4)
	if talking or (mario.play_mode != LibSM64Mario.PlayMode.NORMAL and not owns_player): return
	if owns_player:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
	if is_instance_valid(shot): shot.advance_tick()
	if not floor_initialized:
		if not preload("res://assets/bob_objects/surface.gd").drop_to_floor(self): return
		floor_initialized = true
		history.reset()
	# Yoshi3D supplies gravity for the NPC root after an airborne dismount
	# and when roaming off a ledge. The scripted departure has its own arc.
	if state in [0, 1] and not actor.step_unmounted_gravity(STEP, self):
		clip = 5
		if clip != previous_clip: frame = 0.0
		frame += 1.0
		actor.rotation.y = yaw
		return
	var old_state := state
	match state:
		0:
			clip = 0
			if timer > 90:
				var next := int(SM64RNG.random_float()*3.99)
				if next != chosen_home:
					chosen_home = next
					target = population.to_world(HOMES[next])
					var toward := target-global_position
					target_yaw = atan2(toward.x,toward.z)
					state = 1
		1,3:
			if state == 3 and timer == 0:
				shot = preload("res://assets/chain_chomp_cutscene.gd").new()
				add_child(shot)
				mario.play_mode = LibSM64Mario.PlayMode.NORMAL
				if shot.begin(self,mario,false,1.5): owns_player = true
			clip = 1
			var toward := target-global_position
			global_position += Vector3(sin(yaw),0,cos(yaw))*0.1
			yaw = rotate_toward(yaw,target_yaw,0x500*ANGLE)
			if int(frame)%int(actor.data.animations[1].frames) in [0,15]: sound(LibSM64.SOUND_GENERAL_YOSHI_WALK)
			if toward.length() < 2.0:
				if state == 1: state = 0
				else:
					clip = 2
					state = 4
					velocity_y = 0.4
					yaw = -0x3FFF*ANGLE
					sound(LibSM64.SOUND_GENERAL_ENEMY_ALERT1)
		2:
			var toward := mario_position()-global_position
			yaw = rotate_toward(yaw,atan2(toward.x,toward.z),0x500*ANGLE)
			if absf(angle_difference(yaw,atan2(toward.x,toward.z))) < 0.001:
				var dialog := preload("res://assets/sm64_dialog.gd").new()
				add_child(dialog)
				if dialog.show_dialog(mario,161):
					sound(LibSM64.SOUND_GENERAL_YOSHI_TALK)
					talking = true
					dialog.closed.connect(func():
						talking = false
						SaveManager.mark_yoshi_interacted()
						state = 5
						timer = 0
						mario.action = LibSM64.ACT_WAITING_FOR_DIALOG
						mario.pause_game()
						owns_player = true)
				else: dialog.queue_free()
		4:
			global_position += Vector3(sin(yaw)*0.5,velocity_y,cos(yaw)*0.5)
			velocity_y -= 0.02
			if population.to_native(global_position).y < 2100.0:
				CustomGlobals.set_meta("yoshi_departed",true)
				actor.hide()
				if is_instance_valid(shot) and shot.active:
					shot.finish_tracking()
					state = 6
				else:
					_release_player()
					queue_free()
		5:
			if mario.lives >= 100:
				CustomGlobals.set_meta("special_triple_jump",true)
				sound(LibSM64.SOUND_GENERAL_COLLECT_1UP)
				target = population.to_world(HOMES[1])
				var toward := target-global_position
				target_yaw = atan2(toward.x,toward.z)
				state = 3
			elif (timer&3) == 0:
				mario.add_lives(1)
				sound(LibSM64.SOUND_MENU_YOSHI_GAIN_LIVES)
		6:
			if not is_instance_valid(shot) or not shot.active:
				_release_player()
				queue_free()
	if clip != previous_clip: frame = 0
	frame += 1
	actor.rotation.y = yaw
	timer = timer+1 if state == old_state else 0

func _process(delta: float) -> void:
	super._process(delta)
	if is_instance_valid(actor) and not riding:
		actor.pose_animation_between(previous_clip,previous_frame,clip,frame,History.fraction(accumulator,interpolate))

func _release_player() -> void:
	if owns_player and is_instance_valid(mario) and mario.id >= 0:
		if mario.action == LibSM64.ACT_WAITING_FOR_DIALOG: mario.action = LibSM64.ACT_IDLE
		mario.resume_game()
	owns_player = false

func _exit_tree() -> void:
	if riding: actor.dismount()
	_release_player()
