extends "res://assets/sm64_object.gd"
## moving_texture.c, castle grounds movtext.inc.c and bhvWaterMist2.
const DATA = preload("res://assets/castle_environment/environment.json")
const WATER_SHADER = preload("res://assets/castle_environment/water.gdshader")
var tick_count := 0
var water_height := -81.0
var materials: Array[ShaderMaterial] = []
var water_nodes: Array[MeshInstance3D] = []
var mists: Array[MeshInstance3D] = []
var mist_homes: Array[Vector3] = []

func _ready() -> void:
	super._ready()
	for quad: Dictionary in DATA.data.quads:
		var points := PackedVector3Array()
		var uvs := PackedVector2Array()
		for i in 4:
			points.append(Vector3(quad.points[i][0], water_height, quad.points[i][1]) * 0.01)
			uvs.append(Vector2(i,0))
		var material := _material(150.0 / 255.0)
		material.set_shader_parameter("quad_speed", int(quad.speed))
		material.set_shader_parameter("quad_scale", float(quad.scale))
		material.set_shader_parameter("quad_direction", 1.0 if quad.clockwise else -1.0)
		water_nodes.append(_mesh(points, uvs, PackedInt32Array([0,2,1,0,3,2]), material))
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for v: Array in DATA.data.waterfall_vertices:
		points.append(Vector3(v[0],v[1],v[2]) * 0.01)
		uvs.append(Vector2(v[3],v[4]) + Vector2.ONE * (0.5 / 32.0))
	for tri: Array in DATA.data.waterfall_triangles:
		indices.append_array(PackedInt32Array([tri[1],tri[0],tri[2]]))
	_mesh(points,uvs,indices,_material(180.0 / 255.0))
	for entry: Dictionary in DATA.data.objects:
		if entry.behavior != "bhvWaterMist2": continue
		var mist := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE * 10.5 # 50-unit mist mesh, SCALE(2100).
		mist.mesh = plane
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.albedo_texture = preload("res://assets/castle_environment/mist.ia16.png")
		mist.material_override = material
		mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mist)
		var p: Array = entry.position
		mist.position = Vector3(p[0],water_height+20,p[2])*0.01
		mist_homes.append(mist.position)
		mists.append(mist)
		history.add_visual(mist)
	set_water_height(-800.0 if SaveManager.active_save.get("moat_drained", false) else -81.0)

func _material(alpha: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter("water_texture", preload("res://assets/castle_environment/water.rgba16.png"))
	material.set_shader_parameter("opacity", alpha)
	materials.append(material)
	return material

func _mesh(points: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array, material: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func set_water_height(value: float) -> void:
	water_height = value
	for node in water_nodes:
		node.position.y = (value + 81.0) * 0.01
	for mist in mists:
		mist.position.y = (value+20.0)*0.01
		history.add_visual(mist)

func water_level_at(world_position: Vector3) -> float:
	var local := to_local(world_position) * 100.0
	for quad: Dictionary in DATA.data.quads:
		var a: Array = quad.points[0]
		var b: Array = quad.points[2]
		if local.x > a[0] and local.x < b[0] and local.z > a[1] and local.z < b[1]:
			return to_global(Vector3(0,water_height*0.01,0)).y
	return -1000000.0

func _tick() -> void:
	if not is_instance_valid(mario) or mario.play_mode != LibSM64Mario.PlayMode.NORMAL: return
	tick_count += 1
	for i in mists.size():
		mists[i].position = mist_homes[i] + Vector3((SM64RNG.random_float()-0.5)*1.5,0,(SM64RNG.random_float()-0.5)*1.5)
		mists[i].position.y = (water_height+20.0)*0.01
		mists[i].material_override.albedo_color.a = float(int(SM64RNG.random_float()*50.0+200.0)) / 255.0
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(LibSM64.SOUND_ENV_WATERFALL2,to_global(Vector3(-58.12,1,-59.37)),1.0,get_instance_id())
	var level := water_level_at(mario_position())
	mario.water_level = level

func _process(_delta: float) -> void:
	var alpha := History.fraction(accumulator, interpolate)
	if is_instance_valid(mario) and mario.play_mode != LibSM64Mario.PlayMode.NORMAL: alpha = 1.0
	history.render(alpha)
	var render_tick := maxf(0.0,float(tick_count)-1.0+alpha)
	for material in materials:
		material.set_shader_parameter("native_tick",render_tick)
