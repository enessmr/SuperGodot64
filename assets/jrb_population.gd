extends Node3D
## JRB's script and macro objects, in native coordinates scaled by 1/100.

const SHIP_PARTS := [
	"res://models/Nintendo 64 - Super Mario 64 - Locations - Jolly Roger Bay/Jolly Roger Bay/ShipLeftHalf.dae",
	"res://models/Nintendo 64 - Super Mario 64 - Locations - Jolly Roger Bay/Jolly Roger Bay/ShipRightHalf.dae",
	"res://models/Nintendo 64 - Super Mario 64 - Locations - Jolly Roger Bay/Jolly Roger Bay/ShipBackLeft.dae",
	"res://models/Nintendo 64 - Super Mario 64 - Locations - Jolly Roger Bay/Jolly Roger Bay/ShipBackRight.dae",
]
const PROP := preload("res://assets/bob_objects/prop.gd")
const CLAM := preload("res://assets/jrb_clam.gd")
const EEL := preload("res://assets/jrb_eel.gd")
const CHEST := preload("res://assets/jrb_treasure_chest.gd")
const JET := preload("res://assets/jrb_jet_stream.gd")
const SHIP_MOTION := preload("res://assets/jrb_ship_motion.gd")
const FISH := preload("res://assets/jrb_fish_school.gd")
const JRB_ACTOR := preload("res://assets/jrb_actor.gd")
const HIDDEN_SWITCH := preload("res://assets/jrb_hidden_box_switch.gd")
const BOX_SURFACE := preload("res://assets/bob_objects/surface.gd")
const AREA_TWO_OFFSET := Vector3(300, 0, 0)

var level: Node3D
var mario: LibSM64Mario
var mission := 1
var _ship: Node3D
var _ship_entrance := Vector3.ZERO
var _outside_return := Vector3.ZERO
var _interior_water: MeshInstance3D
var _chests_outside: Array[Node3D] = []
var _chests_inside: Array[Node3D] = []
var _outside_next := 1
var _outside_star_timer := -1.0
var _inside_next := 1
var _outside_failed_chest: Node3D
var _inside_failed_chest: Node3D
var _inside := false
var _warp_cooldown := 0.0
var _draining := false
var _red_star_spawned := false
var _hidden_life
var _hidden_boxes: Array[Node3D] = []
var _hidden_box_ticks_remaining := 0
var _hidden_box_tick_accumulator := 0.0

func populate(course: Node3D, player: LibSM64Mario) -> void:
	level = course
	mario = player
	mission = clampi(int(CustomGlobals.selected_star_id), 1, 6)
	level.add_child(self)
	name = "JRBPopulation"
	_hide_simple_ship_parts()
	_spawn_ship()
	_spawn_macros()
	_build_hidden_boxes()
	_spawn_script_objects()
	_build_inside_ship()
	_build_chests(false)
	_build_chests(true)

func _spawn_ship() -> void:
	_ship = SHIP_MOTION.new()
	_ship.name = "SunkenShip" if mission == 1 else "SurfacedShip"
	_ship.surfaced = mission != 1
	_ship.position = Vector3(53.85, -55.2, 24.28) if mission == 1 else Vector3(48.8, 8.2, 23.75)
	add_child(_ship)
	# The original ship is four textured DAE parts in every mission. The two
	# rear hull pieces are required for the complete sunken ship as well.
	for index in SHIP_PARTS.size():
		var part := (load(SHIP_PARTS[index]) as PackedScene).instantiate() as Node3D
		_ship.add_child(part)
		if part is MeshInstance3D:
			_set_ship_roughness(part)
		var collision_shapes := {}
		for mesh in part.find_children("*", "MeshInstance3D", true, false):
			_set_ship_roughness(mesh)
			# Imported display lists repeat identical faces for texture and
			# vertex colour passes. Give libsm64 only one collision copy.
			var key: int = hash(mesh.mesh.get_faces())
			if not collision_shapes.has(key):
				collision_shapes[key] = true
				mesh.add_to_group(&"libsm64_surface_objects")
	# SURFACE_WARP in wooden_ship/collision.inc.c spans local X 307..512,
	# Y 819, Z -409..-255 (SM64 units).
	_ship_entrance = _ship.global_position + Vector3(4.1, 8.19, -3.32)
	_outside_return = _ship.global_position + Vector3(4.1, 9.0, -5.0)

func _hide_simple_ship_parts() -> void:
	# Area1 carries empty SM64 object markers for the old ship model. Hide any
	# visual children attached to those markers so only the textured DAE hull
	# parts spawned above can render.
	var area := level.get_node_or_null("Area1")
	if area == null:
		return
	for candidate in area.find_children("*", "Node3D", true, false):
		if not str(candidate.name).to_lower().contains("ship"):
			continue
		if candidate is VisualInstance3D:
			candidate.visible = false
		for visual in candidate.find_children("*", "VisualInstance3D", true, false):
			visual.visible = false

func _set_ship_roughness(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null:
		return
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.get_surface_override_material(surface)
		if material == null:
			material = mesh.mesh.surface_get_material(surface)
		if material is BaseMaterial3D:
			var matte := material.duplicate() as BaseMaterial3D
			matte.roughness = 1.0
			mesh.set_surface_override_material(surface, matte)

func _spawn_macros() -> void:
	var signs := [
		[Vector3(-63.25, 11.26, 17.30), 250, 60],
		[Vector3(-9.0, -29.66, -22.0), 180, 73],
		[Vector3(-25.52, 13.31, 65.73), 80, 51],
		[Vector3(-69.10, 11.20, 23.80), 180, 113],
		[Vector3(52.90, -29.66, -47.40), 0, 169],
	]
	for index in signs.size():
		var entry: Array = signs[index]
		var sign := PROP.new()
		sign.kind = PROP.Kind.SIGN
		sign.dialog_id = entry[2]
		sign.rotation.y = deg_to_rad(float(entry[1])) - PI / 2.0
		_place(sign, "Sign%02d" % (index + 1), entry[0])
	var clams := [
		[Vector3(-18.0, -10.23, 35.0), 315],
		[Vector3(-4.8, 5.12, 59.8), 225],
		[Vector3(7.0, -5.11, 42.5), 270],
		[Vector3(36.0, -51.19, 32.0), 90],
		[Vector3(-14.8, -10.4, 48.2), 180],
	]
	for index in clams.size():
		var entry: Array = clams[index]
		var clam := CLAM.new()
		clam.rotation.y = deg_to_rad(float(entry[1]))
		_place(clam, "Clam%02d" % (index + 1), entry[0])
	var metal_boxes := [
		Vector3(20.77, 18.32, 74.65),
		Vector3(2.79, -26.0, -73.4),
		Vector3(-71.60, 13.4, 25.8),
	]
	for index in metal_boxes.size():
		var cap_box := EBox3D.new()
		cap_box.mesh = preload("res://models/MCBox.tres")
		cap_box.cap_kind = 1
		cap_box.respawnable = true
		_place(cap_box, "MetalCapBox%02d" % (index + 1), metal_boxes[index])
	var seaweed := [
		Vector3(35.51, -51.2, 27.44), Vector3(42.01, -51.2, 38.63),
		Vector3(48.46, -51.19, 12.13), Vector3(-8.0, -10.23, 40.4),
	]
	for index in seaweed.size():
		_make_seaweed(index + 1, seaweed[index])
	var fish_schools := [
		Vector3(-25.23, -2.46, 46.76), Vector3(58.76, -47.38, 34.76),
		Vector3(40.72, -44.63, 20.27), Vector3(-2.90, 1.90, 46.45),
	]
	for index in fish_schools.size():
		var school := FISH.new()
		# The last two macro groups use the cyan fish actor in JRB.
		school.actor_asset = "blue_fish" if index < 2 else "cyan_fish"
		_place(school, "FishSchool%02d" % (index + 1), fish_schools[index])
	var goombas := GoombaSpawner3D.new()
	goombas.formation = GoombaSpawner3D.Formation.TRIPLE
	_place(goombas, "CaveGoombas", Vector3(33.05, -29.66, -61.47))
	var shell := preload("res://assets/jrb_underwater_shell.gd").new()
	shell.mario = mario
	_place(shell, "UnderwaterKoopaShell", Vector3(-14.8, -10.0, 48.2))
	var life := PROP.new()
	life.kind = PROP.Kind.LIFE
	_place(life, "JRBOneUp", Vector3(6.70, 30.0, 33.15))
	_hidden_life = PROP.new()
	_hidden_life.kind = PROP.Kind.LIFE
	_hidden_life.hidden_life = true
	_place(_hidden_life, "HiddenRingOneUp", Vector3(51.4, -43.8, 0.0))
	var coin_switch := HIDDEN_SWITCH.new()
	coin_switch.pressed.connect(_start_jrb_blue_coin_cycle)
	_place(coin_switch, "BlueCoinSwitch", Vector3(60.11, -29.66, -55.11))
	var cannon := Cannon3D.new()
	cannon.course = 3
	_place(cannon, "Cannon", Vector3(-42.35, 12.47, 21.37))
	if mission > 1:
		var buddy := preload("res://assets/cannon_buddy.gd").new()
		buddy.course = 3
		_place(buddy, "BobOmbBuddy", Vector3(-19.56, 13.31, 65.0))
	var star_box := _make_star_box(5)
	_place(star_box, "JRBStarBox", Vector3(15.4, 21.6, 21.3))

func _make_seaweed(index: int, at: Vector3) -> void:
	var root := JRB_ACTOR.new()
	root.name = "Seaweed%02d" % index
	root.position = at
	add_child(root)
	PhysicsInterpolationSetting.apply_to(root, true)
	root.load_jrb_actor("seaweed")
	root.rotation.z = PI * 0.5

func _build_hidden_boxes() -> void:
	var button := HIDDEN_SWITCH.new()
	button.timer_ticks = 400
	button.rotation.y = deg_to_rad(45.0)
	_place(button, "HiddenBoxSwitch", Vector3(22.60, 15.36, 68.54))
	button.pressed.connect(_reveal_hidden_boxes)
	button.expired.connect(_hide_hidden_boxes)
	var points := [
		Vector3(42.69, 13.36, 48.66), Vector3(41.28, 13.36, 50.07),
		Vector3(34.0, 13.36, 51.55), Vector3(32.61, 13.36, 52.94),
		Vector3(31.20, 13.36, 54.35), Vector3(36.21, 13.36, 65.29),
		Vector3(34.85, 13.36, 66.65), Vector3(26.71, 13.36, 64.59),
		Vector3(25.36, 13.36, 65.94), Vector3(39.87, 13.36, 51.48),
	]
	for index in points.size():
		var box := Node3D.new()
		box.name = "HiddenBox%02d" % (index + 1)
		var visual := preload("res://assets/bob_objects/actor.gd").new() as Node3D
		visual.name = "CorkBoxVisual"
		box.add_child(visual)
		visual.load_bob_actor("breakable_box")
		var collider := MeshInstance3D.new()
		collider.name = "Collision"
		collider.mesh = BOX_SURFACE.mesh_for("box")
		collider.visible = false
		box.add_child(collider)
		box.position = points[index]
		box.rotation.y = deg_to_rad(45.0)
		box.visible = false
		add_child(box)
		_hidden_boxes.append(box)

func _reveal_hidden_boxes() -> void:
	_hidden_box_ticks_remaining = 380
	_hidden_box_tick_accumulator = 0.0
	var handler := level.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	for box in _hidden_boxes:
		var collider := box.get_node("Collision") as MeshInstance3D
		box.visible = true
		if not collider.is_in_group(&"libsm64_surface_objects"):
			collider.add_to_group(&"libsm64_surface_objects")
			if is_instance_valid(handler) and LibSM64Global.mario_texture != null:
				handler.load_surface_object(collider)

func _hide_hidden_boxes() -> void:
	_hidden_box_ticks_remaining = 0
	_hidden_box_tick_accumulator = 0.0
	var handler := level.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	for box in _hidden_boxes:
		var collider := box.get_node("Collision") as MeshInstance3D
		if collider.is_in_group(&"libsm64_surface_objects"):
			if is_instance_valid(handler) and LibSM64Global.mario_texture != null:
				handler.delete_surface_object(collider)
			collider.remove_from_group(&"libsm64_surface_objects")
		box.visible = false

func _tick_hidden_boxes(delta: float) -> void:
	if _hidden_box_ticks_remaining <= 0:
		return
	_hidden_box_tick_accumulator += delta
	while _hidden_box_tick_accumulator + 0.0000001 >= 1.0 / 30.0 and _hidden_box_ticks_remaining > 0:
		_hidden_box_tick_accumulator -= 1.0 / 30.0
		_hidden_box_ticks_remaining -= 1
		if _hidden_box_ticks_remaining == 0:
			_hide_hidden_boxes()
			return
		if _hidden_box_ticks_remaining <= 20:
			for box in _hidden_boxes:
				var collider := box.get_node("Collision") as MeshInstance3D
				if collider.is_in_group(&"libsm64_surface_objects"):
					box.visible = _hidden_box_ticks_remaining % 2 == 0

func _start_jrb_blue_coin_cycle() -> void:
	if level.has_method("_start_jrb_blue_switch_cycle"):
		level.call("_start_jrb_blue_switch_cycle")

func _spawn_script_objects() -> void:
	var eel := EEL.new()
	if mission == 2:
		eel.carries_star = true
		eel.rotation.y = deg_to_rad(285.0)
		_place(eel, "Unagi", Vector3(82.7, -31.3, 18.46))
	else:
		eel.rotation.y = deg_to_rad(340.0)
		_place(eel, "Unagi", Vector3(60.48, -53.81, 11.54))
	if mission > 1:
		_place(JET.new(), "JetStream", Vector3(49.88, -52.21, 24.73))
		_spawn_star(6, Vector3(50.0, -48.0, 25.0))

func _build_inside_ship() -> void:
	var interior := Node3D.new()
	interior.name = "InTheShip"
	interior.position = AREA_TWO_OFFSET
	add_child(interior)
	var collision_geometry := preload("res://assets/jrb_inside_ship_geometry.tscn").instantiate() as Node3D
	interior.add_child(collision_geometry)
	var interior_surface := collision_geometry.get_node("InteriorSurface") as MeshInstance3D
	interior_surface.visible = false
	interior_surface.add_to_group(&"libsm64_surface_objects")
	var ship_visual := JRB_ACTOR.new()
	ship_visual.name = "OriginalInsideShip"
	interior.add_child(ship_visual)
	ship_visual.load_jrb_actor("jrb_inside_ship")
	var water_mesh := PlaneMesh.new()
	water_mesh.size = Vector2(45, 80)
	_interior_water = MeshInstance3D.new()
	_interior_water.name = "ShipInteriorWater"
	_interior_water.mesh = water_mesh
	_interior_water.position = Vector3(0, 27.65, 0)
	var water_material := StandardMaterial3D.new()
	water_material.albedo_color = Color(0.13, 0.36, 0.68, 0.45)
	water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_material.roughness = 0.15
	_interior_water.material_override = water_material
	_interior_water.add_to_group(&"water_group")
	interior.add_child(_interior_water)
	PhysicsInterpolationSetting.apply_to(_interior_water, true)
	var star_box := _make_star_box(1)
	star_box.position = Vector3(0, 16, 30)
	star_box.name = "InTheShipStarBox"
	interior.add_child(star_box)

func _build_chests(inside: bool) -> void:
	var points := [
		[Vector3(4.0, -3.5, -27.0), 0.0],
		[Vector3(6.5, -3.5, -9.4), -135.0],
		[Vector3(-5.5, -3.5, -7.7), 135.0],
		[Vector3(1.0, -3.5, -17.0), 0.0],
	] if inside else [
		[Vector3(-17.0, -28.12, -11.5), 180.0],
		[Vector3(-11.5, -28.12, -15.5), 180.0],
		[Vector3(-24.0, -28.12, -18.0), 180.0],
		[Vector3(-18.0, -28.12, -21.0), 180.0],
	]
	for index in points.size():
		var entry: Array = points[index]
		var chest := CHEST.new()
		chest.chest_number = index + 1
		chest.rotation.y = deg_to_rad(float(entry[1]))
		var at: Vector3 = entry[0] + (AREA_TWO_OFFSET if inside else Vector3.ZERO)
		_place(chest, ("Ship" if inside else "Bay") + "Chest%02d" % (index + 1), at)
		chest.opened.connect(_on_chest_opened.bind(inside))
		if inside:
			_chests_inside.append(chest)
		else:
			_chests_outside.append(chest)

func _make_star_box(star_id: int) -> EBox3D:
	var box := EBox3D.new()
	box.mesh = preload("res://models/EBox.tres")
	var contents := ExclamationBoxSpawnableObjects.new()
	contents.object_type = "Star"
	box.object_spawnable = contents
	box.star_id = star_id
	return box

func _place(node: Node3D, label: String, at: Vector3) -> void:
	node.name = label
	node.position = at
	add_child(node)
	_enable_interpolation_if_unmanaged(node)

func _enable_interpolation_if_unmanaged(node: Node) -> void:
	# Several project objects already keep a manual visual history. Respect
	# their opt-out instead of layering engine interpolation on top of it.
	for property in node.get_property_list():
		if property.name == "interpolate":
			return
	PhysicsInterpolationSetting.apply_to(node, true)

func _spawn_star(star_id: int, at: Vector3) -> void:
	var star := preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn").instantiate() as PowerStar3D
	star.star_id = star_id
	star.position = at
	star.name = "JRBStar%d" % star_id
	add_child(star)
	_enable_interpolation_if_unmanaged(star)

func _on_chest_opened(number: int, inside: bool) -> void:
	if is_instance_valid(_inside_failed_chest if inside else _outside_failed_chest):
		return
	var expected := _inside_next if inside else _outside_next
	var chests := _chests_inside if inside else _chests_outside
	if number != expected:
		for chest in chests:
			chest.active = false
		if inside:
			_inside_next = 1
			_inside_failed_chest = chests[number - 1]
		else:
			_outside_next = 1
			_outside_failed_chest = chests[number - 1]
		# Native wrong-order chests play the camera buzz and reset the sequence;
		# They do not damage Mario.
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_BUZZ)
		return
	chests[number - 1].active = true
	if inside:
		_inside_next += 1
		if _inside_next == 5:
			_draining = true
	else:
		_outside_next += 1
		if _outside_next == 5:
			_outside_star_timer = 2.0 # SM64 waits 60 frames.

func _physics_process(delta: float) -> void:
	_tick_hidden_boxes(delta)
	if _outside_star_timer > 0.0:
		_outside_star_timer -= delta
		if _outside_star_timer <= 0.0:
			_spawn_star(3, Vector3(-18.0, -25.0, -17.0))
	if not is_instance_valid(mario) or mario.id < 0:
		return
	# Native wrong-answer chests remain locked until Mario leaves their
	# five-metre reset radius.
	if is_instance_valid(_outside_failed_chest) and mario.global_position.distance_to(_outside_failed_chest.global_position) > 5.0:
		_outside_failed_chest = null
	if is_instance_valid(_inside_failed_chest) and mario.global_position.distance_to(_inside_failed_chest.global_position) > 5.0:
		_inside_failed_chest = null
	_ensure_added_surfaces_loaded()
	var handler := level.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	for box in _hidden_boxes:
		var collider := box.get_node("Collision") as MeshInstance3D
		if collider.is_in_group(&"libsm64_surface_objects") and _mario_has_struck_hidden_box(box):
			if is_instance_valid(handler):
				handler.delete_surface_object(collider)
			collider.remove_from_group(&"libsm64_surface_objects")
			box.visible = false
			LibSM64.play_sound(LibSM64.SOUND_GENERAL_BREAK_BOX, box.global_position)
	if is_instance_valid(_hidden_life) and not _hidden_life.launched and mario.global_position.distance_to(Vector3(50.6, -42.2, 7.2)) < 1.37:
		_hidden_life.launched = true
		_hidden_life.age = 0
		_hidden_life.visual.show()
	_warp_cooldown = maxf(0.0, _warp_cooldown - delta)
	if _warp_cooldown <= 0.0:
		if not _inside and mario.global_position.distance_to(_ship_entrance) < 3.2:
			_inside = true
			_warp_cooldown = 2.0
			var interior_spawn := AREA_TWO_OFFSET + Vector3(9.28, 10.5, -12.48)
			mario.teleport(interior_spawn)
			mario.water_level = level.water_level_at(interior_spawn)
		elif _inside and mario.global_position.distance_to(AREA_TWO_OFFSET + Vector3(9.28, 18.0, -12.48)) < 2.4:
			_inside = false
			_warp_cooldown = 2.0
			mario.teleport(_outside_return)
	if _draining and is_instance_valid(_interior_water):
		_interior_water.position.y = maxf(-3.35, _interior_water.position.y - 0.05 * delta * 30.0)
		if _interior_water.position.y <= -3.35:
			_draining = false
	if not _red_star_spawned and CustomGlobals.red_coin_count >= 8:
		_red_star_spawned = true
		_spawn_star(4, Vector3(49.0, 24.0, 8.0))

func _mario_has_struck_hidden_box(box: Node3D) -> bool:
	var state: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	var collider := box.get_node("Collision") as MeshInstance3D
	if state == null or collider.mesh == null:
		return false
	var bounds := collider.global_transform * collider.mesh.get_aabb()
	var point: Vector3 = state.position
	var center := bounds.get_center()
	if absf(point.x - center.x) > bounds.size.x * 0.5 + 0.35 or absf(point.z - center.z) > bounds.size.z * 0.5 + 0.35:
		return false
	var previous: LibSM64MarioState = mario._mario_interpolator.mario_state_previous
	var previous_head := previous.position.y + 1.6 if previous != null else point.y + 1.6
	var current_head := point.y + 1.6
	var rising := state.velocity.y > 0.0 or (previous != null and previous.velocity.y > 0.0)
	var airborne := (int(mario.action) & LibSM64.ACT_FLAG_AIR) != 0
	if (rising or airborne) and point.y < bounds.position.y and current_head >= bounds.position.y - 0.2 and previous_head <= bounds.position.y + 0.35:
		return true
	return (int(mario.action) & LibSM64.ACT_FLAG_ATTACKING) != 0 and point.y + 1.6 >= bounds.position.y and point.y <= bounds.end.y

func _ensure_added_surfaces_loaded() -> void:
	if LibSM64Global.mario_texture == null:
		return
	var handler := level.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	if not is_instance_valid(handler):
		return
	for candidate in get_tree().get_nodes_in_group(&"libsm64_surface_objects"):
		if candidate is Node3D and is_ancestor_of(candidate) and handler.get_surface_object_id(candidate) < 0:
			handler.load_surface_object(candidate)
