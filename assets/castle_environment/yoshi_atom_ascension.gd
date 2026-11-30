class_name YoshiAtomAscension
extends Node3D

const ATOM_COUNT := 72
const LIFETIME := 1.9
const UPWARD_ACCELERATION := 2.5
const ATOM_SHADER = preload("res://assets/castle_environment/yoshi_atom_ascension.gdshader")

var _age := 0.0
var _origins: Array[Vector3] = []
var _velocities: Array[Vector3] = []
var _sizes: Array[float] = []
var _delays: Array[float] = []
var _multimesh: MultiMesh
var _material: ShaderMaterial

func _ready() -> void:
	set_process(false)

func start(source_meshes: Array[MeshInstance3D]) -> void:
	var points: Array[Vector3] = []
	var colors: Array[Color] = []
	for part in source_meshes:
		if not is_instance_valid(part) or part.mesh == null or not part.visible:
			continue
		for surface in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var color := Color(0.0, 0.97, 0.0)
			var source_material := part.get_active_material(surface)
			if source_material is ShaderMaterial:
				var diffuse: Variant = source_material.get_shader_parameter("diffuse_color")
				if diffuse is Color:
					color = diffuse
			elif source_material is BaseMaterial3D:
				color = source_material.albedo_color
			for vertex in vertices:
				points.append(to_local(part.to_global(vertex)))
				colors.append(color)
	if points.is_empty():
		queue_free()
		return

	_material = ShaderMaterial.new()
	_material.shader = ATOM_SHADER
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	sphere.material = _material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = sphere
	_multimesh.instance_count = ATOM_COUNT
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = _multimesh
	visual.custom_aabb = AABB(Vector3(-3.0, -3.0, -3.0), Vector3(6.0, 22.0, 6.0))
	add_child(visual)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in ATOM_COUNT:
		var sample := rng.randi_range(0, points.size() - 1)
		var origin := points[sample] + Vector3(rng.randf_range(-0.04, 0.04), rng.randf_range(-0.04, 0.04), rng.randf_range(-0.04, 0.04))
		var velocity := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(4.5, 6.5), rng.randf_range(-0.35, 0.35))
		var size := rng.randf_range(0.045, 0.09)
		_origins.append(origin)
		_velocities.append(velocity)
		_sizes.append(size)
		_delays.append(rng.randf_range(0.0, 0.16))
		_multimesh.set_instance_custom_data(i, colors[sample])
		_multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), origin))
	set_process(true)

func _process(delta: float) -> void:
	if _material == null:
		return
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	_material.set_shader_parameter("fade", clampf((LIFETIME - _age) / 0.3, 0.0, 1.0))
	for i in ATOM_COUNT:
		var origin := _origins[i]
		var flight_time := maxf(_age - _delays[i], 0.0)
		var position := origin + _velocities[i] * flight_time + Vector3.UP * (0.5 * UPWARD_ACCELERATION * flight_time * flight_time)
		var appear := smoothstep(0.0, 0.12, flight_time)
		var vanish := 1.0 - smoothstep(1.35, 1.75, flight_time)
		var radius := maxf(_sizes[i] * appear * vanish, 0.0001)
		var stretch := lerpf(1.0, 3.0, smoothstep(0.32, 0.75, flight_time))
		_multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(radius, radius * stretch, radius)), position))
