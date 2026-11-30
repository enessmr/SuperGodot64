extends "res://assets/sm64_object.gd"
const DATA = preload("res://assets/castle_environment/environment.json")
const Prop = preload("res://assets/bob_objects/prop.gd")
const Wildlife = preload("res://assets/castle_environment/wildlife.gd")
var level: Node3D
var water: Node3D
var hidden_life: Node3D
var life_triggers: Array[Node3D] = []
var fish_source: Node3D
var fish_spawned := false
var fish: Array[Node3D] = []
var bird_sources: Array[Node3D] = []
var sounds: Array[Vector3] = []
var trees: Array[SM64Tree] = []
var triplets: Array[Dictionary] = []
var grille_colliders: Dictionary = {}

func to_world(point: Vector3) -> Vector3:
	return global_transform * (point*0.01)
func to_native(point: Vector3) -> Vector3:
	return to_local(point)*100.0
func _point(values: Array) -> Vector3:
	return Vector3(values[0],values[1],values[2])
func place(node: Node3D, label: String, point: Vector3) -> Node3D:
	node.name = label
	node.position = point*0.01
	if "mario" in node: node.mario = mario
	add_child(node)
	return node

func populate(scene: Node3D, player: LibSM64Mario, water_node: Node3D) -> void:
	level = scene
	mario = player
	water = water_node
	var yoshi_preview := preload("res://models/yoshi3d.tscn").instantiate() as Yoshi3D
	var debug_yoshi_ride := yoshi_preview.debug_ride_without_unlock
	yoshi_preview.free()
	for entry: Dictionary in DATA.data.macros:
		var point := _point(entry.position)
		var node: Node3D
		match entry.preset:
			"macro_wooden_signpost", "macro_1up", "macro_hidden_1up", "macro_hidden_1up_trigger", "macro_hidden_1up_in_pole":
				node = Prop.new()
				node.population = self
				node.kind = {"macro_wooden_signpost":Prop.Kind.SIGN,"macro_1up":Prop.Kind.LIFE,"macro_hidden_1up":Prop.Kind.LIFE,"macro_hidden_1up_trigger":Prop.Kind.LIFE_TRIGGER,"macro_hidden_1up_in_pole":Prop.Kind.POLE_LIFE}[entry.preset]
				node.rotation.y = deg_to_rad(float(entry.yaw))
				if entry.preset == "macro_wooden_signpost": node.dialog_id = int(str(entry.parameter).trim_prefix("DIALOG_"))
				if entry.preset == "macro_hidden_1up":
					node.hidden_life = true
					hidden_life = node
			"macro_yellow_coin_1":
				node = Coin3D.new()
			"macro_box_wing_cap":
				# The existing cap box already implements cap switches and pickup.
				var box := scene.get_node_or_null("WCBox3D") as Node3D
				if box != null: box.global_position = to_world(point)
			"macro_cannon_open":
				node = Cannon3D.new()
				node.always_open = true
				node.course = 16
				# Cannon3D's BoB adapter subtracts a quarter-turn from native yaw.
				node.yaw_parameter = 128
			"macro_butterfly_triplet_no_bombs":
				triplets.append({"point":point,"spawned":false,"nodes":[]})
		if node != null: place(node,entry.preset,point)
	for entry: Dictionary in DATA.data.objects:
		var point := _point(entry.position)
		match entry.behavior:
			"bhvButterfly":
				var node := Wildlife.new()
				node.population = self
				place(node,"Butterfly",point)
			"bhvBird":
				var node := Wildlife.new()
				node.kind = Wildlife.Kind.BIRD
				node.population = self
				place(node,"BirdSpawner",point)
				bird_sources.append(node)
			"bhvManyBlueFishSpawner":
				fish_source = place(Node3D.new(),"FishSpawner",point)
			"bhvBirdsSoundLoop": sounds.append(point)
			"bhvYoshi":
				if debug_yoshi_ride or SaveManager.yoshi_ride_unlocked() or (int(SaveManager.active_save.get("stars",0)) >= 120 and not CustomGlobals.get_meta("yoshi_departed",false)):
					var node := preload("res://assets/castle_environment/yoshi.gd").new()
					node.population = self
					place(node,"Yoshi",point)
	_complete_trees()
	_build_grille_collision()
	_configure_grates()

func _complete_trees() -> void:
	var authored := level.get_node("Trees")
	var template: MeshInstance3D = authored.get_child(0)
	for node in authored.get_children():
		(node as Node3D).hide()
		node.process_mode = Node.PROCESS_MODE_DISABLED
	for entry: Dictionary in DATA.data.specials:
		if entry.preset != "special_bubble_tree": continue
		var tree := SM64Tree.new()
		tree.mesh = template.mesh
		place(tree,"BubblyTree",_point(entry.position))
		trees.append(tree)

func _build_grille_collision() -> void:
	for kind: String in DATA.data.grilles:
		var data: Dictionary = DATA.data.grilles[kind]
		var colliders: Array[MeshInstance3D] = []
		for tri: Array in data.triangles:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			var points := PackedVector3Array()
			for index in [tri[3],tri[2],tri[4]]:
				var v: Array = data.vertices[int(index)]
				points.append(Vector3(v[0],v[1],v[2])*0.01)
			arrays[Mesh.ARRAY_VERTEX] = points
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			var node := MeshInstance3D.new()
			node.mesh = mesh
			node.visible = false
			var component := LibSM64SurfacePropertiesComponent.new()
			component.surface_properties = LibSM64SurfaceProperties.new()
			component.surface_properties.surface_type = int(tri[0])
			component.surface_properties.force = int(tri[1])
			node.add_child(component)
			add_child(node)
			colliders.append(node)
		grille_colliders[kind] = colliders
	for name in ["MoatGrates","CannonGrate"]:
		for node in level.get_node(name).find_children("*","MeshInstance3D",true,false):
			node.remove_from_group("libsm64_static_surfaces")

func _configure_grates() -> void:
	for name in ["MoatGrates","CannonGrate"]:
		var root := level.get_node(name) as Node3D
		# These imported meshes already contain metre-scaled native vertices.
		root.global_transform = global_transform
		var hidden: bool = bool(SaveManager.active_save.get("moat_drained",false)) if name == "MoatGrates" else int(SaveManager.active_save.get("stars",0)) >= 120
		root.visible = not hidden
		var kind := "moat" if name == "MoatGrates" else "cannon"
		for node: MeshInstance3D in grille_colliders[kind]:
			if hidden:
				node.remove_from_group("libsm64_static_surfaces")
				LibSM64SurfaceHandlerBase.disable_object_collision(node)
			else: node.add_to_group("libsm64_static_surfaces")
	if level.get("_libsm64_was_init"):
		level.find_child("LibSM64StaticSurfacesHandler",true,false).load_static_surfaces()

func spawn_birds(source: Node3D) -> void:
	for i in 6:
		var bird := Wildlife.new()
		bird.kind = Wildlife.Kind.BIRD
		bird.population = self
		bird.source = source
		place(bird,"FlockBird",to_native(source.global_position))

func collect_life_trigger(trigger: Node3D) -> void:
	if trigger in life_triggers: return
	life_triggers.append(trigger)
	if life_triggers.size() == 2 and is_instance_valid(hidden_life): hidden_life.reveal_life()

func spawn_walking_life(at: Vector3, heading := 0.0) -> void:
	var life := preload("res://assets/castle_environment/walking_life.gd").new()
	life.population = self
	life.kind = Prop.Kind.LIFE
	life.life_heading = heading
	place(life,"Butterfly1Up",to_native(at))

func check_pole_life(life: Node3D) -> void:
	if not life.pole_spawned:
		if mario_position().distance_to(life.home) >= 7.0: return
		life.pole_spawned = true
		life.global_position = life.home+Vector3.UP*0.5
		life.history.reset()
	if (int(mario.action)&LibSM64.ACT_FLAG_INTANGIBLE) != 0: return
	var offset: Vector3 = mario_position()-life.home
	if Vector2(offset.x,offset.z).length() < 1.37:
		if offset.y > -3.6 and offset.y < -1.0: life.pole_trigger_bits |= 1
		if offset.y > -1.6 and offset.y < 1.0: life.pole_trigger_bits |= 2
		if life.pole_trigger_bits == 3: life.reveal_life()

func _tick() -> void:
	if mario.play_mode != LibSM64Mario.PlayMode.NORMAL: return
	var expected_height := -800.0 if SaveManager.active_save.get("moat_drained",false) else -81.0
	if water.water_height != expected_height:
		water.set_water_height(expected_height)
		_configure_grates()
	for group in triplets:
		if group.spawned:
			var alive := false
			for node in group.nodes:
				if is_instance_valid(node) and not node.is_queued_for_deletion(): alive = true
			if not alive:
				group.spawned = false
				group.nodes.clear()
		elif mario_position().distance_to(to_world(group.point)) < 2.0:
			group.spawned = true
			var selected := SM64RNG.random_u16()%3
			for i in 3:
				var node := Wildlife.new()
				node.population = self
				node.triplet = true
				node.triplet_index = i
				node.triplet_reward = i == selected
				place(node,"ButterflyTriplet",group.point)
				group.nodes.append(node)
	if is_instance_valid(fish_source):
		if fish_spawned and mario_position().y-fish_source.global_position.y > 20.0:
			for node in fish:
				if is_instance_valid(node): node.queue_free()
			fish.clear()
			fish_spawned = false
		elif not fish_spawned and mario_position().distance_to(fish_source.global_position) < 15.0:
			fish_spawned = true
			for i in 20:
				var node := Wildlife.new()
				node.kind = Wildlife.Kind.FISH
				node.population = self
				node.source = fish_source
				var offset := Vector3(SM64RNG.random_float()-0.5,SM64RNG.random_float()-0.5,SM64RNG.random_float()-0.5)*700.0
				place(node,"BlueFish",to_native(fish_source.global_position)+offset)
				fish.append(node)
	var rig := mario.get_node_or_null("CameraRig")
	if rig != null and int(rig.get("native_mode")) == 3: return
	var ids := [LibSM64.SOUND_OBJ2_BIRD_CHIRP1,LibSM64.SOUND_GENERAL2_BIRD_CHIRP2,LibSM64.SOUND_OBJ_BIRD_CHIRP3]
	if LibSM64Global.mario_texture != null:
		for i in sounds.size(): LibSM64.play_sound(ids[i],to_world(sounds[i]),1.0,get_instance_id()+i+1)
