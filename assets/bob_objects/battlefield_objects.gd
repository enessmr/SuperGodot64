extends "res://assets/sm64_object.gd"
## Complete the empty placements in the original BoB scene, using decomp data.
const PLACEMENTS = preload("res://assets/bob_objects/placements.json")
const PROP = preload("res://assets/bob_objects/prop.gd")
const CRATE = preload("res://assets/bob_objects/crate.gd")
const STAR = preload("res://models/Nintendo 64 - Super Mario 64 - Objects - Power Star/Power Star/star.tscn")
var level: Node3D
var act := 1
var secrets: Array[Node3D] = []
var life_triggers: Array[Node3D] = []
var stars_spawned: Dictionary = {}
var red_star_timer := -1
var secret_star_timer := -1
var hidden_life: Node3D
var pole_life_touched := 0
var population_counts: Dictionary = {}
var race: Koopa3D
var king: Node3D
var grill: Node3D
var ready_for_play := false

static func to_world(point: Vector3) -> Vector3:
	return Vector3(-point.z, point.y, point.x) * 0.01

func populate(scene: Node3D, player: LibSM64Mario) -> void:
	level = scene
	mario = player
	act = clampi(int(CustomGlobals.selected_star_id) if CustomGlobals.selected_star_id != null else 1, 1, 6)
	CustomGlobals.red_coin_count = 0
	CustomGlobals.red_coin_amount = 8
	# Scene-authored placements already provide coins, formations, cannon objects,
	# and several enemies; this supplement is only for absent gameplay objects.
	for entry: Dictionary in PLACEMENTS.data.macros:
		_add_macro(entry)
	_add_script_objects()
	_setup_race()
	_setup_grill()
	_complete_trees()
	_complete_warps()
	var cage_star := level.get_node_or_null("ChainChompStar") as PowerStar3D
	if cage_star != null:
		cage_star.star_id = 6
		cage_star.global_position = level.to_global(to_world(Vector3(1550, 1200, 300)))
		stars_spawned[6] = cage_star
	else:
		spawn_star(6, Vector3(1550, 1200, 300), false)
	ready_for_play = true

func _remove(node: Node) -> void:
	node.get_parent().remove_child(node)
	node.queue_free()

func _place(node: Node3D, label: String, point: Vector3) -> Node3D:
	node.name = label.validate_node_name()
	node.position = to_world(point)
	if node.get("mario") != null or "mario" in node:
		node.set("mario", mario)
	add_child(node)
	population_counts[label] = population_counts.get(label, 0) + 1
	return node

func _prop(type: int, label: String, point: Vector3, parameter := 0, yaw := 0.0) -> Node3D:
	var prop := PROP.new()
	prop.kind = type
	prop.population = self
	prop.dialog_id = parameter
	prop.rotation.y = deg_to_rad(yaw) - PI / 2.0
	return _place(prop, label, point)

func _authored_macro_world_position(node: Node) -> Vector3:
	if not is_instance_valid(level):
		return Vector3(INF, INF, INF)
	var relative_transform: Transform3D = Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != level:
		if current is Node3D:
			relative_transform = (current as Node3D).transform * relative_transform
		current = current.get_parent()
	if current != level:
		return Vector3(INF, INF, INF)
	return level.to_global(relative_transform.origin) if level.is_inside_tree() else relative_transform.origin

func _macro_matches_authored_node(preset: String, node: Node) -> bool:
	match preset:
		"macro_chain_chomp":
			return node is ChainChomp3D
		"macro_wooden_post_1":
			return node is PoundablePole3D and not bool(node.get("no_coins"))
		"macro_goomba", "macro_goomba_triplet_spawner":
			return node is GoombaSpawner3D and int(node.get("formation")) == (GoombaSpawner3D.Formation.SINGLE if preset == "macro_goomba" else GoombaSpawner3D.Formation.TRIPLE)
		"macro_cannon_closed":
			return node is Cannon3D and bool(node.get("act_enabled"))
		"macro_water_bomb_spawner":
			return node is WaterBombSpawner3D
		"macro_water_bomb_cannon_2":
			return node is WaterBombCannon3D
		"macro_bobomb", "macro_bobomb_stationary":
			if not node is BobOmb3D:
				return false
			return bool(node.get("stationary")) == (preset == "macro_bobomb_stationary")
		"macro_coin_ring_horizontal", "macro_coin_ring_vertical_flying", "macro_coin_line_horizontal":
			if not node is CoinLineSpawner3D:
				return false
			var formation: int = int(node.get("formation"))
			if preset == "macro_coin_ring_horizontal":
				return formation == CoinLineSpawner3D.Formation.RING_HORIZONTAL
			if preset == "macro_coin_ring_vertical_flying":
				return formation == CoinLineSpawner3D.Formation.RING_VERTICAL
			return formation == CoinLineSpawner3D.Formation.LINE_HORIZONTAL
		"macro_red_coin":
			return node is Coin3D and bool(node.get("red_coin"))
		"macro_yellow_coin_1":
			return node is Coin3D and bool(node.get("yellow_coin"))
		"macro_box_wing_cap":
			if not node is EBox3D:
				return false
			var box_script: Script = node.get_script() as Script
			return int(node.get("cap_kind")) == 0 or (box_script != null and box_script.resource_path.ends_with("/WCBox.gd"))
		"macro_box_star_act_3":
			if not node is EBox3D:
				return false
			var contents: Variant = node.get("object_spawnable")
			return contents != null and str(contents.get("object_type")) == "Star"
		"macro_breakable_box_no_coins", "macro_breakable_box_three_coins", "macro_breakable_box_small":
			if node.get_script() != CRATE:
				return false
			return bool(node.get("small")) == preset.ends_with("small")
		"macro_wooden_signpost", "macro_recovery_heart", "macro_hidden_star_trigger", "macro_hidden_1up_trigger", "macro_hidden_1up", "macro_1up", "macro_hidden_1up_in_pole":
			if node.get_script() != PROP:
				return false
			var kind: int = int(node.get("kind"))
			match preset:
				"macro_wooden_signpost":
					return kind == PROP.Kind.SIGN
				"macro_recovery_heart":
					return kind == PROP.Kind.HEART
				"macro_hidden_star_trigger":
					return kind == PROP.Kind.SECRET
				"macro_hidden_1up_trigger":
					return kind == PROP.Kind.LIFE_TRIGGER
				"macro_hidden_1up":
					return kind == PROP.Kind.LIFE and bool(node.get("hidden_life"))
				"macro_1up":
					return kind == PROP.Kind.LIFE and not bool(node.get("hidden_life"))
				"macro_hidden_1up_in_pole":
					return kind == PROP.Kind.POLE_LIFE
	return false

func _has_active_authored_macro(preset: String, native_position: Vector3) -> bool:
	if not is_instance_valid(level):
		return false
	var expected_position: Vector3 = to_world(native_position)
	if level.is_inside_tree():
		expected_position = level.to_global(expected_position)
	var tolerance: float = 0.05
	# The legacy sky-island exclamation box is offset slightly from the decomp origin.
	if preset == "macro_box_star_act_3":
		tolerance = 0.9
	var candidates: Array[Node] = [level]
	candidates.append_array(level.find_children("*", "", true, false))
	for candidate: Node in candidates:
		if not _macro_matches_authored_node(preset, candidate) or candidate is not Node3D:
			continue
		var placement_node: Node = candidate
		while placement_node != null and placement_node != level:
			if placement_node is Node3D and _authored_macro_world_position(placement_node).distance_to(expected_position) <= tolerance:
				return true
			placement_node = placement_node.get_parent()
	return false

func _add_macro(entry: Dictionary) -> void:
	var preset: String = entry.preset
	var point := Vector3(entry.position[0], entry.position[1], entry.position[2])
	if _has_active_authored_macro(preset, point):
		return
	if preset == "macro_chain_chomp":
		var chomp := preload("res://assets/chain_chomp_3d.tscn").instantiate() as ChainChomp3D
		chomp.gate = level.get_node_or_null("CCGate") as ChainChompGate3D
		_place(chomp, "ChainChomp", point)
	elif preset == "macro_wooden_post_1":
		_place(preload("res://assets/poundable_pole_3d.tscn").instantiate(), "WoodenPost", point)
	elif preset == "macro_goomba" or preset == "macro_goomba_triplet_spawner":
		var spawner := GoombaSpawner3D.new()
		spawner.formation = GoombaSpawner3D.Formation.SINGLE if preset == "macro_goomba" else GoombaSpawner3D.Formation.TRIPLE
		_place(spawner, "GoombaSpawner", point)
	elif preset == "macro_cannon_closed":
		var cannon := Cannon3D.new()
		cannon.yaw_parameter = int(str(entry.parameter).hex_to_int())
		_place(cannon, "Cannon", point)
	elif preset == "macro_wooden_signpost":
		_prop(PROP.Kind.SIGN, "Sign", point, int(str(entry.parameter).trim_prefix("DIALOG_")), entry.yaw)
	elif preset == "macro_recovery_heart":
		_prop(PROP.Kind.HEART, "RecoveryHeart", point)
	elif preset.begins_with("macro_breakable_box"):
		var crate := CRATE.new()
		crate.small = preset.ends_with("small")
		crate.coin_count = 3 if crate.small else (3 if preset.ends_with("three_coins") else 0)
		crate.add_to_group("bob_crates")
		_place(crate, "SmallCrate" if crate.small else "Crate", point)
	elif preset == "macro_red_coin" or preset == "macro_yellow_coin_1":
		var coin := preload("res://assets/coin.tscn").instantiate() as Coin3D
		coin.red_coin = preset == "macro_red_coin"
		coin.yellow_coin = not coin.red_coin
		coin.coin_amount = 2 if coin.red_coin else 1
		coin.give_radius = 0.87
		_place(coin, "RedCoin" if coin.red_coin else "SecretCoin", point)
	elif preset == "macro_water_bomb_spawner":
		var spawner := preload("res://assets/water_bomb_spawner.gd").new()
		spawner.radius_parameter = int(entry.parameter)
		_place(spawner, "WaterBombSpawner", point)
	elif preset == "macro_water_bomb_cannon_2":
		var cannon := preload("res://assets/water_bomb_cannon.gd").new()
		cannon.inactive_variant = true
		cannon.rotation.y = deg_to_rad(float(entry.yaw)) - PI / 2.0
		_place(cannon, "WaterBombCannon", point)
	elif preset == "macro_bobomb" or preset == "macro_bobomb_stationary":
		var bomb := preload("res://assets/bob_omb_3d.tscn").instantiate() as Node3D
		bomb.stationary = preset == "macro_bobomb_stationary"
		_place(bomb, "BobOmb", point)
	elif preset == "macro_coin_ring_horizontal":
		_add_coin_ring(point, false, entry.yaw)
	elif preset == "macro_coin_ring_vertical_flying":
		_add_coin_ring(point, true, entry.yaw)
	elif preset == "macro_coin_line_horizontal":
		_add_coin_line(point, entry.yaw)
	elif preset == "macro_hidden_star_trigger":
		_prop(PROP.Kind.SECRET, "SecretTrigger", point)
	elif preset == "macro_hidden_1up_trigger":
		_prop(PROP.Kind.LIFE_TRIGGER, "LifeTrigger", point)
	elif preset == "macro_hidden_1up":
		hidden_life = PROP.new()
		hidden_life.kind = PROP.Kind.LIFE
		hidden_life.population = self
		hidden_life.hidden_life = true
		_place(hidden_life, "HiddenLife", point)
	elif preset == "macro_1up":
		_prop(PROP.Kind.LIFE, "WalkingLife", point)
	elif preset == "macro_hidden_1up_in_pole":
		_prop(PROP.Kind.POLE_LIFE, "TreeLife", point)
	elif preset == "macro_box_wing_cap" or preset == "macro_box_star_act_3":
		_add_box(point, preset == "macro_box_wing_cap")
	else:
		push_error("Unsupported BoB macro: %s" % preset)

func _add_coin_line(point: Vector3, yaw: float) -> void:
	_add_formation(point, yaw, CoinLineSpawner3D.Formation.LINE_HORIZONTAL, false)

func _add_coin_ring(point: Vector3, vertical: bool, yaw: float) -> void:
	_add_formation(point, yaw, CoinLineSpawner3D.Formation.RING_VERTICAL if vertical else CoinLineSpawner3D.Formation.RING_HORIZONTAL, vertical)

func _add_formation(point: Vector3, yaw: float, formation: CoinLineSpawner3D.Formation, flying: bool) -> void:
	var spawner := CoinLineSpawner3D.new()
	spawner.formation = formation
	spawner.flying = flying
	spawner.rotation.y = deg_to_rad(yaw)
	_place(spawner, "CoinFormation", point)

func _add_box(point: Vector3, cap_box: bool) -> void:
	var box := EBox3D.new()
	box.mesh = preload("res://models/WCBox.tres") if cap_box else preload("res://models/EBox.tres")
	box.cap_kind = 0 if cap_box else -1
	box.respawnable = cap_box
	box.star_id = 3
	var contents := ExclamationBoxSpawnableObjects.new()
	contents.object_type = "Wing Cap" if cap_box else "Star"
	box.object_spawnable = contents
	_place(box, "WingCapBox" if cap_box else "IslandStarBox", point)

func _add_script_objects() -> void:
	for path_index in 2:
		var spawner := preload("res://assets/bob_objects/ball_spawner.gd").new()
		spawner.path_index = path_index
		spawner.period = 128 if act <= 2 else 64
		_place(spawner, "BowlingBallSpawner", Vector3(1535,3840,-5561) if path_index == 0 else Vector3(524,2825,-5400))
	var pit_positions := [Vector3(-993,886,-3565),Vector3(-785,886,-4301)]
	if act >= 2:
		pit_positions.append(Vector3(-93,886,-3414))
	for point: Vector3 in pit_positions:
		var ball := preload("res://assets/bob_objects/rolling_ball.gd").new()
		ball.pit = true
		_place(ball, "PitBall", point)
	if act == 1:
		king = preload("res://assets/bob_objects/king_bobomb.gd").new()
		king.population = self
		_place(king, "KingBobomb", Vector3(1636,4242,-5567))
	# Only one version of each pink buddy exists in any act.
	var opener := level.get_node_or_null("Objects/0xC3_Pink_Bob-omb_(Open_Cannons)")
	if opener != null and act == 1:
		_remove(opener)
	if act == 1:
		_add_buddy(Vector3(-5723,140,6017),2)
	_add_buddy(Vector3(-6250,0,6680),1 if act == 1 else 3)
	var normal := level.get_node_or_null("Objects/0x68_Koopa/koopa")
	if normal != null and act <= 2:
		_remove(normal)

func _add_buddy(point: Vector3, id: int) -> void:
	var buddy := preload("res://assets/cannon_buddy.gd").new()
	buddy.dialog_id = id
	buddy.opens_cannons = false
	_place(buddy, "AdviceBuddy", point)

func _setup_race() -> void:
	if act != 2:
		return
	var flag := preload("res://assets/bob_objects/race_flag.gd").new()
	_place(flag, "RaceEndpoint", Vector3(3304,4242,-4603))
	race = preload("res://assets/koopa.tscn").instantiate() as Koopa3D
	race.race_mode = true
	race.race_endpoint = flag
	# bhv_koopa_init scales Koopa the Quick to three times a normal Koopa.
	race.scale = Vector3.ONE * 3.0
	_place(race, "KoopaTheQuick", Vector3(-4004,0,5221))
	race.race_requested.connect(_race_prompt)
	race.race_result.connect(_race_result)
	race.race_star_requested.connect(func(at: Vector3): spawn_star_world(2, at))
	race.race_started.connect(func(): level.get_node("Interface/HUD").start_race_timer())
	race.race_timer_stopped.connect(func(): level.get_node("Interface/HUD").stop_race_timer())

func _race_prompt(id: int) -> void:
	var box := preload("res://assets/sm64_dialog.gd").new()
	add_child(box)
	if box.show_dialog(mario, id, {"response":true, "target":race}):
		box.response_chosen.connect(func(answer: int): race.start_race() if answer == 1 else race.decline_race())
	else:
		race.decline_race()

func _race_result(id: int) -> void:
	LibSM64.stop_background_music((4 << 8) | LibSM64.SEQ_LEVEL_SLIDE)
	var box := preload("res://assets/sm64_dialog.gd").new()
	add_child(box)
	if box.show_dialog(mario, id, {"target":race}):
		box.closed.connect(func(): race.acknowledge_race_result())

func _setup_grill() -> void:
	grill = preload("res://assets/bob_objects/grill.gd").new()
	grill.rotation.y = deg_to_rad(25.0) - PI / 2.0
	_place(grill,"OpenableGrill",Vector3(-2050,0,-3069))
	var switch_node := level.get_node_or_null("Cave/purpleswitch1") as Node3D
	if switch_node != null:
		switch_node.set_script(null)
		switch_node.global_position = to_world(Vector3(-2283,0,-3682))
		grill.switch_visual = switch_node
		var area := switch_node.get_node_or_null("Area3D") as Area3D
		if area != null:
			area.monitoring = false

func collect_secret(trigger: Node3D) -> void:
	if trigger in secrets:
		return
	secrets.append(trigger)
	sound(LibSM64.SOUND_MENU_COLLECT_SECRET + ((secrets.size() - 1) << 16))
	if secrets.size() == 5:
		secret_star_timer = 0

func collect_life_trigger(trigger: Node3D) -> void:
	if trigger in life_triggers:
		return
	life_triggers.append(trigger)
	if life_triggers.size() == 4 and is_instance_valid(hidden_life):
		hidden_life.reveal_life()

func check_pole_life(life: Node3D) -> void:
	# The macro is a spawner. Its child appears 50 units above it, while
	# the two independent 100/100 triggers stay at home Y and home Y-200.
	if not life.pole_spawned:
		if mario_position().distance_to(life.home) >= 7.0:
			return
		life.pole_spawned = true
		life.global_position = life.home + Vector3.UP * 0.5
		life.history.reset()
	if (int(mario.action) & LibSM64.ACT_FLAG_INTANGIBLE) != 0:
		return
	var offset: Vector3 = mario_position() - life.home
	if Vector2(offset.x, offset.z).length() < 1.37:
		if offset.y > -3.6 and offset.y < -1.0:
			life.pole_trigger_bits |= 1
		if offset.y > -1.6 and offset.y < 1.0:
			life.pole_trigger_bits |= 2
		if life.pole_trigger_bits == 3:
			life.reveal_life()

func spawn_star(id: int, source_position: Vector3, animated := true, origin: Variant = null) -> PowerStar3D:
	return spawn_star_world(id, to_world(source_position), animated, false, origin)

func spawn_star_world(id: int, at: Vector3, animated := true, no_exit := false, origin: Variant = null) -> PowerStar3D:
	if stars_spawned.has(id):
		return stars_spawned[id] as PowerStar3D
	var star := STAR.instantiate() as PowerStar3D
	star.name = "CourseStar%d" % id
	star.star_id = id
	star.no_exit = no_exit
	star.spawn_with_animation = animated
	star.position = at
	add_child(star)
	stars_spawned[id] = star
	if animated:
		star.play_star_spawn_animation(null,origin)
	return star

func _tick() -> void:
	if not ready_for_play or mario.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	if CustomGlobals.red_coin_count == 8 and red_star_timer < 0 and not stars_spawned.has(4):
		red_star_timer = 0
	if red_star_timer >= 0:
		red_star_timer += 1
		if red_star_timer > 3:
			spawn_star(4, Vector3(-6000,1000,2400))
			red_star_timer = -1
	if secret_star_timer >= 0:
		secret_star_timer += 1
		if secret_star_timer > 3:
			spawn_star(5, Vector3(-6600,1000,1250))
			secret_star_timer = -1
	if mario.get_save_coin_count() >= 100 and not stars_spawned.has(7):
		spawn_star_world(7, mario_position() + Vector3.UP * 3.0, true, true)

# Special objects are stored in collision.inc.c, separately from the macro list.
func _complete_trees() -> void:
	var trees := level.get_node_or_null("Trees")
	if trees == null:
		return
	var existing: Array[Node] = trees.get_children()
	var template: MeshInstance3D
	for candidate in existing:
		if candidate is SM64Tree:
			template = candidate
			break
	if template == null:
		return
	for entry: Dictionary in PLACEMENTS.data.specials:
		if entry.preset != "special_bubble_tree":
			continue
		var point := Vector3(entry.position[0], entry.position[1], entry.position[2])
		var expected := level.to_global(to_world(point))
		var found := false
		for candidate in existing:
			if candidate is SM64Tree and candidate.global_position.distance_to(expected) < 0.5:
				found = true
				break
		if not found:
			var tree := SM64Tree.new()
			tree.mesh = template.mesh
			_place(tree, "BubblyTree", point)

func _complete_warps() -> void:
	# Replace the two hand-positioned mountain pads with all four decomp nodes.
	# D/E form the second pair, between the field and the fenced plateau.
	for name in ["Teleporter", "Teleporter2"]:
		var old := level.get_node_or_null(name)
		if old != null:
			_remove(old)
	var pads: Dictionary = {}
	for entry: Dictionary in PLACEMENTS.data.objects:
		if entry.behavior != "bhvFadingWarp":
			continue
		var warp := preload("res://assets/bob_objects/fading_warp.gd").new()
		warp.rotation.y = deg_to_rad(float(entry.angles[1])) - PI / 2.0
		var id: String = entry.parameter.trim_prefix("BPARAM2(").trim_suffix(")")
		pads[id] = warp
		_place(warp, id, Vector3(entry.position[0], entry.position[1], entry.position[2]))
	for pair in [["WARP_NODE_0B", "WARP_NODE_0C"], ["WARP_NODE_0D", "WARP_NODE_0E"]]:
		pads[pair[0]].destination = pads[pair[1]]
		pads[pair[1]].destination = pads[pair[0]]
