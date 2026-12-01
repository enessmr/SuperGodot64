extends "res://assets/sm64_object.gd"
## butterfly.inc.c, bird.inc.c, fish.inc.c. Positions and speeds are metres.
enum Kind { BUTTERFLY, BIRD, FISH }
const ANGLE := TAU / 65536.0
@export var kind := Kind.BUTTERFLY
var actor: Node3D
var home := Vector3.ZERO
var source: Node3D
var population: Node3D
var state := 0
var timer := 0
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var speed := 0.0
var phase := 0.0
var clip := 0
var previous_clip := 0
var frame := 0.0
var previous_frame := 0.0
var floor_initialized := false
var depth := 0.0
var height_offset := 0.0
var roam_distance := 0.0
var active_distance := 0.0
var yaw_speed := 0.0
var goal_speed := 0.0
var triplet := false
var triplet_index := 0
var triplet_reward := false
var reward_visual: Node3D
var spawned_bird := false

func _ready() -> void:
	super._ready()
	home = global_position
	actor = preload("res://assets/bob_objects/actor.gd").new()
	actor.asset_folder = "res://assets/castle_environment/"
	add_child(actor)
	actor.load_actor(["butterfly","bird","blue_fish"][kind])
	if kind == Kind.BUTTERFLY:
		if not triplet:
			phase = SM64RNG.random_float()*100.0
			frame = float(int(SM64RNG.random_float()*7.0))
			clip = 1
			actor.position.y = 0.05
	elif kind == Kind.BIRD:
		spawned_bird = is_instance_valid(source)
		actor.hide()
	previous_frame = frame
	previous_clip = clip
	history.add_visual(actor)
	actor.pose_animation(clip,frame)

func _tick() -> void:
	previous_frame = frame
	previous_clip = clip
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL: return
	var old_state := state
	match kind:
		Kind.BUTTERFLY: _butterfly()
		Kind.BIRD: _bird()
		Kind.FISH: _fish()
	if clip != previous_clip: frame = 0
	frame += 1.0
	# These behaviors copy movement yaw, but retain their independent face pitch.
	actor.rotation = Vector3(0,yaw,roll)
	timer = timer+1 if state == old_state else 0

func _process(delta: float) -> void:
	super._process(delta)
	if is_instance_valid(actor) and actor.visible:
		actor.pose_animation_between(previous_clip,previous_frame,clip,frame,History.fraction(accumulator,interpolate))

func _butterfly() -> void:
	if triplet:
		_triplet()
		return
	if not floor_initialized:
		if not preload("res://assets/bob_objects/surface.gd").drop_to_floor(self): return
		floor_initialized = true
		home = global_position
		history.reset()
	var player := mario_position()
	match state:
		0:
			if global_position.distance_to(player) < 10.0:
				state = 1
				clip = 0
				yaw = -mario.face_angle-PI/2.0
		1,2:
			var toward := player + Vector3(5.0*phase/4.0,(5.0*phase+256.0)/4.0,5.0*phase/4.0)*0.01-global_position if state == 1 else home-global_position
			yaw = rotate_toward(yaw,atan2(toward.x,toward.z),float(0x300 if state == 1 else 0x800)*ANGLE)
			pitch = rotate_toward(pitch,atan2(-toward.y,Vector2(toward.x,toward.z).length()),float(0x500 if state == 1 else 0x50)*ANGLE)
			global_position += Vector3(sin(yaw)*0.07,-sin(pitch)*0.07,cos(yaw)*0.07)
			if state == 1:
				global_position.y -= cos(float(int(int(phase)*655.36))*ANGLE)*0.05
				if home.distance_to(player) > 12.0: state = 2
			elif toward.length_squared() < 0.0144:
				global_position = home
				state = 0
				clip = 1
			var query := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*0.02,global_position-Vector3.UP*2.0,1|LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
			var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self,query)
			if not floor_hit.is_empty(): global_position.y = maxf(global_position.y,floor_hit.position.y+0.02)
			phase += 1.0
			if phase > 100.0: phase = 0.0
	actor.visible = global_position.distance_to(player) < 30.0

func _triplet() -> void:
	var player := mario_position()
	if global_position.distance_to(player) > 15.0:
		queue_free()
		return
	var base_yaw := float(triplet_index*21845)*ANGLE
	match state:
		0:
			yaw = base_yaw+SM64RNG.random_linear_offset(0,0x5555)*ANGLE
			speed = SM64RNG.random_linear_offset(15,15)*0.01
			state = 1
		1:
			speed = move_toward(speed,0.08,0.005)
			var toward := home-global_position
			var target_yaw := atan2(toward.x,toward.z) if timer < 60 else base_yaw
			if timer > 110 and global_position.distance_to(player) < 2.0 and triplet_reward:
				state = 2
				speed = 0
			var query := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*0.37,global_position-Vector3.UP*50.0,1|LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
			var floor_hit := PhysicsSpaceQuery3D.intersect_ray(self,query)
			if not floor_hit.is_empty(): home.y = maxf(home.y,floor_hit.position.y)
			var target_pitch := -PI/4.0 if global_position.y < home.y+SM64RNG.random_linear_offset(50,50)*0.01 else PI/4.0
			pitch = rotate_toward(pitch,target_pitch,400.0*ANGLE)
			yaw = rotate_toward(yaw,target_yaw,SM64RNG.random_linear_offset(400,800)*ANGLE)
		2:
			if timer > 20:
				if not is_instance_valid(reward_visual):
					actor.hide()
					reward_visual = preload("res://assets/bob_objects/actor.gd").new()
					add_child(reward_visual)
					reward_visual.load_bob_actor("mushroom_1up")
					reward_visual.scale = Vector3.ZERO
				var fraction := minf(float(timer-20)/30.0,1.0)
				reward_visual.scale = Vector3.ONE*fraction
				for material in reward_visual.materials:
					material.set_shader_parameter("billboard_scale",fraction)
				if timer > 50:
					population.spawn_walking_life(global_position,yaw)
					queue_free()
	global_position += Vector3(sin(yaw)*cos(pitch),-sin(pitch),cos(yaw)*cos(pitch))*speed

func _bird() -> void:
	if spawned_bird and not is_instance_valid(source):
		queue_free()
		return
	if state == 0:
		if is_instance_valid(source) or global_position.distance_to(mario_position()) < 20.0:
			if not is_instance_valid(source):
				sound(LibSM64.SOUND_GENERAL_BIRDS_FLY_AWAY)
				population.spawn_birds(self)
			state = 1
			pitch = (5000.0-int(4000.0*SM64RNG.random_float()))*ANGLE
			yaw = SM64RNG.random_u16()*ANGLE
			speed = 0.4
			actor.show()
		return
	var leader := source if is_instance_valid(source) else self
	if population.to_native(leader.global_position).y > 8000.0:
		queue_free()
		return
	# Native movement uses the previous orientation before approaching the target.
	var forward := cos(pitch)*speed
	var vertical := -sin(pitch)*speed
	var target: Vector3 = leader.global_position if is_instance_valid(source) else population.to_world(Vector3(-20,10000,-3990))
	var toward := target-global_position
	if is_instance_valid(source): speed = 0.04*toward.length()+0.2
	var target_yaw := atan2(toward.x,toward.z)
	pitch = rotate_toward(pitch,atan2(-toward.y,Vector2(toward.x,toward.z).length()),140.0*ANGLE)
	yaw = rotate_toward(yaw,target_yaw,800.0*ANGLE)
	roll = rotate_toward(roll,clampf(-angle_difference(yaw,target_yaw),-0x3000*ANGLE,0x3000*ANGLE),600.0*ANGLE)
	global_position += Vector3(sin(yaw)*forward,vertical,cos(yaw)*forward)

func _fish() -> void:
	var water: float = population.water.water_level_at(global_position)
	if water < -10000 or not is_instance_valid(source):
		queue_free()
		return
	var player := mario_position()
	var delta_y := global_position.y-player.y
	var distance := global_position.distance_to(player)
	var toward := player-global_position
	if state == 0:
		frame = float(int(SM64RNG.random_float()*28.0))
		depth = SM64RNG.random_float()*3.0
		actor.scale = Vector3.ONE*0.25*(SM64RNG.random_float()*0.4+0.8)
		state = 1
	elif state == 1:
		actor.scale = Vector3.ONE*0.25
		if timer == 0:
			speed = SM64RNG.random_float()*0.02+0.03
			height_offset = SM64RNG.random_float()
			roam_distance = SM64RNG.random_float()*5.0+2.0
		yaw = rotate_toward(yaw,atan2(toward.x,toward.z),0x400*ANGLE)
		if distance < roam_distance+1.5: state = 2
		if timer < 10: frame += 1
	else:
		actor.scale = Vector3.ONE*0.25
		if timer == 0:
			active_distance = SM64RNG.random_float()*3.0
			yaw_speed = (SM64RNG.random_float()*1024.0+1024.0)*ANGLE
			goal_speed = SM64RNG.random_float()*0.04+0.13
			sound(LibSM64.SOUND_GENERAL_MOVING_WATER)
		if speed < goal_speed: speed += 0.005
		yaw = rotate_toward(yaw,atan2(toward.x,toward.z)+PI,yaw_speed)
		if distance > active_distance+5.0: state = 1
		if timer < 20: frame += 3
	if global_position.y < water-0.5:
		if source.global_position.y-1.0-depth < global_position.y and global_position.y < source.global_position.y+10.0+depth:
			global_position.y = move_toward(global_position.y,player.y+height_offset,0.02 if absf(delta_y)<5 else 0.04)
	else:
		global_position.y = water-0.5-(0.01 if delta_y>3 else 0.0)
	var next := global_position + Vector3(sin(yaw),0,cos(yaw))*speed
	var wall_query := PhysicsRayQueryParameters3D.create(global_position,next,LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER)
	var hit := PhysicsSpaceQuery3D.intersect_ray(self,wall_query)
	if hit.is_empty(): global_position = next
