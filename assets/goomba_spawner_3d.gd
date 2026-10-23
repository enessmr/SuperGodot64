class_name GoombaSpawner3D
extends Node3D
## bhvGoombaTripletSpawner with an additional single-Goomba editor mode.
enum Formation { SINGLE, TRIPLE }
@export var interpolate := true
const STEP := 1.0 / 30.0
const GOOMBA: PackedScene = preload("res://assets/goomba_3d.tscn")
@export var formation: Formation = Formation.TRIPLE
@export var goomba_size: Goomba3D.Size = Goomba3D.Size.REGULAR
## Slot bits persist when leaving/re-entering the activation radius.
@export var defeated_mask := 0
var loaded := false
var mario: LibSM64Mario
var spawned: Array[Goomba3D] = []
var _accumulator := 0.0
var _floor_initialized: bool = false

func _ready() -> void:
	process_physics_priority = -30

func _drop_to_floor() -> void:
	if not is_inside_tree():
		return
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.78, global_position + Vector3.DOWN * 200.0, Goomba3D.WORLD_MASK)
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if not hit.is_empty():
		global_position.y = hit.position.y

func _physics_process(delta: float) -> void:
	if not _floor_initialized and is_instance_valid(PhysicsSpaceQuery3D.state_for(self)):
		_drop_to_floor()
		_floor_initialized = true
	if not is_instance_valid(mario) and get_tree().current_scene:
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		_step()

func _step() -> void:
	if not is_instance_valid(mario) or mario.id < 0 or mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	var pose: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	var position := pose.position + mario.collision_position_offset if pose else mario.global_position
	var distance := global_position.distance_to(position) * LibSM64.scale_factor
	if not loaded and distance < 3000.0:
		_spawn()
	elif loaded and distance > 4000.0:
		unload()

func _spawn() -> void:
	loaded = true
	spawned.clear()
	var count := 1 if formation == Formation.SINGLE else 3
	for index in count:
		if (defeated_mask & (1 << index)) != 0:
			continue
		var goomba := GOOMBA.instantiate() as Goomba3D
		goomba.goomba_size = goomba_size
		goomba.spawner = self
		goomba.spawn_slot = index
		goomba.mario = mario
		if count == 3:
			# Decomp angle step 0x10000 / 3; sins/coss use the upper 12 bits.
			var angle := float((index * 21845) & 0xFFF0) * TAU / 65536.0
			goomba.position = Vector3(int(500.0 * cos(angle)), 0, int(500.0 * sin(angle))) / LibSM64.scale_factor
		goomba.interpolate = interpolate
		add_child(goomba)
		spawned.append(goomba)

func mark_defeated(slot: int) -> void:
	if slot >= 0:
		defeated_mask |= 1 << slot

func unload() -> void:
	loaded = false
	for goomba in spawned:
		if is_instance_valid(goomba):
			goomba.queue_free()
	spawned.clear()
