class_name PoundablePole3D
extends Node3D
## chain_chomp.inc.c: bhv_wooden_post_update, at 30 Hz / 100 units per metre.
signal fully_pounded
signal coins_spawned(count: int)
@export var mario: LibSM64Mario
@export var no_coins := false
@export var coin_scene: PackedScene = preload("res://assets/coin.tscn")
const VisualInterpolator = preload("res://assets/sm64_visual_interpolator.gd")
@export var interpolate := true
var _visual_interpolator := VisualInterpolator.new()
const STEP := 1.0 / 30.0
const TOP := 2.05
var offset_y := 0.0
var sink_speed := 0.0
var coins_awarded := false
var released := false
var total_angle := 0.0
var orbit_ticks := 0
var _previous_angle := 0.0
var _orbit_active := false
var _pound_latched := false
var _accumulator := 0.0
var _home := Vector3.ZERO
var collider: MeshInstance3D
var _handler: LibSM64SurfaceObjectsHandler

func _ready() -> void:
	add_to_group("poundable_poles")
	process_physics_priority = -20
	PhysicsInterpolationSetting.apply_to(self, false)
	var model := get_node_or_null("Model") as Node3D
	if model != null:
		# Keep the imported mesh at the native 0.5 scale on every platform.
		# Its source scene uses 0.3, which buries the visual after two pounds.
		var mesh := model.get_node_or_null("poundable_pole_seg6_dl_06002410_mesh") as MeshInstance3D
		if mesh != null:
			mesh.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.5), Vector3.ZERO)
		_visual_interpolator.add_visual(model)
	_home = global_position
	collider = MeshInstance3D.new()
	collider.name = "PoleCollision"
	collider.visible = false
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Original octagonal collision vertices and triangles, scaled by bhvWoodenPost's 0.5.
	var vertices = [Vector3(-39,-19,-96),Vector3(-39,410,-96),Vector3(40,410,-96),Vector3(-96,-19,-39),Vector3(-96,410,-39),Vector3(97,410,-39),Vector3(97,410,40),Vector3(97,-19,-39),Vector3(97,-19,40),Vector3(40,-19,-96),Vector3(-96,410,40),Vector3(-39,410,97),Vector3(40,410,97),Vector3(-96,-19,40),Vector3(-39,-19,97),Vector3(40,-19,97)]
	var indices = [8,6,12,0,1,2,3,1,0,3,4,1,1,5,2,1,6,5,1,4,6,7,6,8,7,5,6,9,5,7,9,2,5,0,2,9,6,10,11,6,4,10,6,11,12,8,12,15,13,4,3,13,10,4,14,10,13,14,11,10,15,11,14,15,12,11]
	for i in range(0, indices.size(), 3):
		for index in [indices[i], indices[i + 2], indices[i + 1]]:
			tool.add_vertex(vertices[index] * 0.005)
	tool.generate_normals()
	collider.mesh = tool.commit()
	add_child(collider)
	collider.add_to_group("libsm64_surface_objects")
	var component := LibSM64SurfacePropertiesComponent.new()
	component.surface_properties = LibSM64SurfaceProperties.new()
	component.surface_properties.surface_type = 0x76 # SURFACE_NO_CAM_COLLISION
	collider.add_child(component)
	_bind.call_deferred()

func _bind() -> void:
	if get_tree().current_scene == null:
		return
	if not is_instance_valid(mario):
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	_handler = get_tree().current_scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	if is_instance_valid(_handler) and LibSM64Global.mario_texture != null:
		_handler.load_surface_object(collider)

func _physics_process(delta: float) -> void:
	_accumulator += delta
	while _accumulator >= STEP:
		_accumulator -= STEP
		_tick()

func _process(_delta: float) -> void:
	_visual_interpolator.render(VisualInterpolator.fraction(_accumulator, interpolate))

func reset_visual_interpolation() -> void:
	_visual_interpolator.reset()

func _tick() -> void:
	_visual_interpolator.begin_tick()
	_simulate_tick()
	_visual_interpolator.end_tick()

func _simulate_tick() -> void:
	if not is_instance_valid(mario):
		_bind()
	if is_instance_valid(mario) and mario.id >= 0:
		var feet := mario.global_position
		var action := int(mario.action)
		if mario._mario_interpolator.mario_state_current != null:
			feet = mario._mario_interpolator.mario_state_current.position + mario.collision_position_offset
			action = int(mario._mario_interpolator.mario_state_current.action)
		var relative := feet - global_position
		var landing := action == LibSM64.ACT_GROUND_POUND_LAND and Vector2(relative.x, relative.z).length() < 0.6 and absf(relative.y - TOP) < 0.12
		if landing and not _pound_latched:
			pound()
		_pound_latched = landing or (action == LibSM64.ACT_GROUND_POUND_LAND and _pound_latched)
		track_orbit(feet)
	advance_sink()

func pound() -> bool:
	if released or sink_speed != 0.0:
		return false
	sink_speed = -0.7
	_orbit_active = false
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound_global(LibSM64.SOUND_GENERAL_POUND_WOOD_POST)
	return true

func advance_sink() -> void:
	if sink_speed == 0.0:
		return
	sink_speed = move_toward(sink_speed, 0.0, 0.25)
	offset_y = maxf(-1.9, offset_y + sink_speed)
	global_position = _home + Vector3.UP * offset_y
	if is_instance_valid(_handler):
		_handler.move_surface_object_now(collider)
	if offset_y <= -1.9 and not released:
		released = true
		fully_pounded.emit()

func track_orbit(feet: Vector3) -> void:
	if no_coins or coins_awarded or offset_y != 0.0 or sink_speed != 0.0:
		return
	var offset := feet - _home
	if offset.length() > 4.0:
		_orbit_active = false
		orbit_ticks = 0
		total_angle = 0.0
		return
	var angle := atan2(offset.x, offset.z)
	if _orbit_active:
		total_angle += wrapf(angle - _previous_angle, -PI, PI)
	else:
		_orbit_active = true
	_previous_angle = angle
	if absf(total_angle) > 3.0 * TAU and orbit_ticks < 200:
		_spawn_coins()
	orbit_ticks += 1

func _spawn_coins() -> void:
	coins_awarded = true
	for i in range(5):
		var coin := coin_scene.instantiate() as Coin3D
		coin.moving_coin = true
		coin.spawn_base_velocity = 20.0
		coin.yellow_coin = true
		coin.blue_coin = false
		coin.red_coin = false
		coin.coin_amount = 1
		coin.interpolate = interpolate
		var parent := get_tree().current_scene
		var at := _home + Vector3.UP * (0.2 + coin.coin_half_height - coin.sprite_offset_y)
		coin.position = parent.to_local(at) if parent is Node3D else at
		parent.add_child(coin)
		coin.reset_physics_interpolation()
	coins_spawned.emit(5)
