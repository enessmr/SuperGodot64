extends Node3D

# Native star_geo scales the original vertices by 0.25. The world uses 100 units/m.
const NATIVE_DATA = preload("res://assets/star_select/native_data.json")
const SURFACE_TEXTURE = preload("res://assets/star_select/star_surface.png")
const EYE_TEXTURE = preload("res://assets/star_select/star_eye.png")
const BODY_SHADER = preload("res://assets/star_select/star_body.gdshader")
var collected := false
var selector_size := 1.0
var selected := false
var coin_star := false
var yaw := 0.0
var star_id := 1
var star_name := ""

func _ready() -> void:
	var data: Dictionary = NATIVE_DATA.data
	var body := MeshInstance3D.new()
	body.mesh = _make_mesh(data.body_vertices, data.body_triangles)
	var material := ShaderMaterial.new()
	material.shader = BODY_SHADER
	material.set_shader_parameter("star_surface", SURFACE_TEXTURE)
	material.set_shader_parameter("collected", collected)
	body.material_override = material
	add_child(body)
	if collected:
		var eyes := MeshInstance3D.new()
		eyes.mesh = _make_mesh(data.eye_vertices, data.eye_triangles, true)
		var eye_material := StandardMaterial3D.new()
		eye_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		eye_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		eye_material.albedo_texture = EYE_TEXTURE
		eye_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		eyes.material_override = eye_material
		add_child(eyes)

func _make_mesh(vertices: Array, triangles: Array, eyes := false) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for triangle: Array in triangles:
		# Godot uses clockwise fronts; the original display list uses counterclockwise.
		for index in [triangle[0], triangle[2], triangle[1]]:
			var vertex: Dictionary = vertices[index]
			var p: Array = vertex.position
			var n: Array = vertex.normal
			positions.append(Vector3(p[0], p[1], p[2]) * 0.0025)
			normals.append(Vector3(n[0], n[1], n[2]).normalized())
			uvs.append(Vector2(vertex.uv[0], vertex.uv[1]) / 1024.0 if eyes else Vector2.ZERO)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func tick() -> void:
	if selected:
		selector_size = minf(1.3, selector_size + 0.1)
		yaw += TAU / 32.0 # Original oFaceAngleYaw += 0x800, once per 30 Hz frame.
	elif coin_star:
		yaw += TAU / 32.0
	else:
		selector_size = maxf(1.0, selector_size - 0.1)
		yaw = 0.0
	scale = Vector3.ONE * selector_size
	rotation.y = yaw
