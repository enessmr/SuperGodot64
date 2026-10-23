@tool
@icon("res://assets/coin3d.svg")
class_name CoinLineSpawner3D
extends Node3D
## SM64 bhvCoinFormation (coin.inc.c). Horizontal lines run along local -X,
## corresponding to SM64's +Z after the extension's coordinate conversion.
enum Formation { LINE_HORIZONTAL, LINE_VERTICAL, RING_HORIZONTAL, RING_VERTICAL, ARROW }
enum State { SPAWN_COINS, IDLE, RESPAWN_COINS }
const COIN: PackedScene = preload("res://assets/coin_formation_coin.tscn")
@export var interpolate := true
const STEP := 1.0 / 30.0
const WORLD_MASK := 1 | LibSM64SurfaceHandlerBase.OBJECT_COLLISION_LAYER
const ARROW := [Vector2i(0, -150), Vector2i(0, -50), Vector2i(0, 50), Vector2i(0, 150), Vector2i(-50, 100), Vector2i(-100, 50), Vector2i(50, 100), Vector2i(100, 50)]
@export var formation: Formation = Formation.LINE_HORIZONTAL
## Equivalent to behavior parameter flag 0x10: keep coins in the air.
@export var flying := false
## Collected slot bits persist when leaving and returning to this spawner.
@export_range(0, 255) var collected_mask := 0
var mario: LibSM64Mario
var spawned: Array[Coin3D] = []
var state: State = State.SPAWN_COINS
var _accumulator := 0.0
var _preview: Node3D
var _preview_key := Vector2i(-1, -1)

func _ready() -> void:
	process_physics_priority = -30
	set_process(Engine.is_editor_hint())
	set_physics_process(not Engine.is_editor_hint())

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	if is_instance_valid(_preview):
		_preview.global_transform = LibSM64SurfaceHandlerBase.rigid_surface_transform(global_transform)
	var key := Vector2i(formation, collected_mask)
	if key == _preview_key:
		return
	_preview_key = key
	if is_instance_valid(_preview):
		remove_child(_preview)
		_preview.queue_free()
	_preview = Node3D.new()
	_preview.name = "CoinFormationPreview"
	add_child(_preview)
	_preview.top_level = true
	_preview.global_transform = LibSM64SurfaceHandlerBase.rigid_surface_transform(global_transform)
	var texture := preload("res://assets/textures/coin_front.ia16.png")
	for slot in coin_count():
		if (collected_mask & (1 << slot)) != 0:
			continue
		var sprite := Sprite3D.new()
		sprite.texture = texture
		sprite.modulate = Color("#e3e300")
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.pixel_size = 64.0 / (LibSM64.scale_factor * texture.get_height())
		sprite.position = coin_offset(slot) + Vector3.UP * (32.0 / LibSM64.scale_factor)
		_preview.add_child(sprite)

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not is_instance_valid(mario) and get_tree().current_scene != null:
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(mario) or mario.id < 0:
		return
	_accumulator += delta
	while _accumulator + 0.0000001 >= STEP:
		_accumulator -= STEP
		var pose := mario._mario_interpolator.mario_state_current
		var mario_position := pose.position + mario.collision_position_offset if pose != null else mario.global_position
		_step(global_position.distance_to(mario_position) * LibSM64.scale_factor)

func _step(distance_units: float) -> void:
	match state:
		State.SPAWN_COINS:
			if distance_units < 2000.0:
				_spawn()
				state = State.IDLE
		State.IDLE:
			if distance_units > 2100.0:
				unload()
				state = State.RESPAWN_COINS
		State.RESPAWN_COINS:
			state = State.SPAWN_COINS

func coin_count() -> int:
	return 5 if formation in [Formation.LINE_HORIZONTAL, Formation.LINE_VERTICAL] else 8

func coin_offset(slot: int) -> Vector3:
	var native := Vector3.ZERO
	var angle := float(slot << 13) * TAU / 65536.0
	match formation:
		Formation.LINE_HORIZONTAL:
			native.z = 160 * (slot - 2)
		Formation.LINE_VERTICAL:
			native.y = 128 * slot
		Formation.RING_HORIZONTAL:
			native.x = int(sin(angle) * 300.0)
			native.z = int(cos(angle) * 300.0)
		Formation.RING_VERTICAL:
			native.x = int(cos(angle) * 200.0)
			native.y = int(sin(angle) * 200.0 + 200.0)
		Formation.ARROW:
			native.x = ARROW[slot].x
			native.z = ARROW[slot].y
	return Vector3(-native.z, native.y, native.x) / LibSM64.scale_factor

func _spawn() -> void:
	var rotation_basis := LibSM64SurfaceHandlerBase.rigid_surface_transform(global_transform).basis
	var on_ground := not flying and formation in [Formation.LINE_HORIZONTAL, Formation.RING_HORIZONTAL, Formation.ARROW]
	for slot in coin_count():
		if (collected_mask & (1 << slot)) != 0:
			continue
		var at := global_position + rotation_basis * coin_offset(slot)
		if on_ground:
			# The original raises the probe 300 units before finding its floor.
			var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * (300.0 / LibSM64.scale_factor), Vector3(at.x, -11000.0 / LibSM64.scale_factor, at.z), WORLD_MASK)
			var floor_hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
			if floor_hit.is_empty() or floor_hit.normal.y <= 0.0:
				continue
			at.y = floor_hit.position.y
		var coin := COIN.instantiate() as Coin3D
		coin.set("formation_spawner", self)
		coin.set("formation_slot", slot)
		coin._mario = mario
		coin.interpolate = interpolate
		add_child(coin)
		# Spawned objects have their own world poses, independent of parent scale.
		coin.top_level = true
		coin.global_transform = Transform3D(Basis.IDENTITY, at)
		coin.reset_physics_interpolation()
		spawned.append(coin)

func mark_collected(slot: int) -> void:
	if slot >= 0 and slot < 8:
		collected_mask = (collected_mask | (1 << slot)) & 0xff

func unload() -> void:
	for coin in spawned:
		if is_instance_valid(coin):
			coin.set_physics_process(false)
			coin.hide()
			coin.queue_free()
	spawned.clear()
