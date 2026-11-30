@tool
extends Node3D
## Split the bay's transparent visual surfaces into faces so Godot can sort
## their alpha blending at face positions instead of imported mesh origins.
## The imported meshes stay in the scene for libsm64 collision registration.

var _visuals: Array[MeshInstance3D] = []
var _source_layers: Dictionary[int, int] = {}
const MOUNTAIN_EXTEND_SHADER := preload("res://assets/jrb_mountain_extend.gdshader")


func _ready() -> void:
	_restore_sources()
	# Capture sources before adding generated children to the same hierarchy.
	var sources := find_children("*", "MeshInstance3D", true, false)
	for child in sources:
		var source := child as MeshInstance3D
		if source.mesh == null or source.has_meta(&"alpha_sort_visual"):
			continue
		if _has_alpha_material(source):
			_split_visual(source)


func _exit_tree() -> void:
	_restore_sources()


func _restore_sources() -> void:
	for visual in _visuals:
		if is_instance_valid(visual):
			visual.hide()
			visual.queue_free()
	_visuals.clear()
	for source_id in _source_layers:
		var source := instance_from_id(source_id) as MeshInstance3D
		if is_instance_valid(source):
			RenderingServer.instance_set_layer_mask(source.get_instance(), _source_layers[source_id])
	_source_layers.clear()


func _has_alpha_material(source: MeshInstance3D) -> bool:
	for surface in source.mesh.get_surface_count():
		var material := source.get_active_material(surface)
		if material is ShaderMaterial and material.shader == MOUNTAIN_EXTEND_SHADER:
			return true
		if material is BaseMaterial3D and material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
			return true
	return false


func _split_visual(source: MeshInstance3D) -> void:
	var created := 0
	# Validate every surface before replacing the original drawing.
	for surface in source.mesh.get_surface_count():
		if source.mesh is ArrayMesh and source.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return
	for surface in source.mesh.get_surface_count():
		var arrays := source.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]
		if vertices.is_empty():
			continue
		var vertex_count := indices.size() if not indices.is_empty() else vertices.size()
		if vertex_count % 3 != 0:
			return
		var material := _visual_material(source.get_active_material(surface), arrays)
		for face in range(0, vertex_count, 3):
			var face_indices := PackedInt32Array()
			for corner in 3:
				face_indices.append(indices[face + corner] if not indices.is_empty() else face + corner)
			var center := (vertices[face_indices[0]] + vertices[face_indices[1]] + vertices[face_indices[2]]) / 3.0
			var face_arrays := []
			face_arrays.resize(Mesh.ARRAY_MAX)
			var positions := PackedVector3Array()
			for index in face_indices:
				positions.append(vertices[index] - center)
			face_arrays[Mesh.ARRAY_VERTEX] = positions
			if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				if normals.size() == vertices.size():
					face_arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([normals[face_indices[0]], normals[face_indices[1]], normals[face_indices[2]]])
			if arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
				var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
				if uvs.size() == vertices.size():
					face_arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([uvs[face_indices[0]], uvs[face_indices[1]], uvs[face_indices[2]]])
			if arrays[Mesh.ARRAY_COLOR] is PackedColorArray:
				var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
				if colors.size() == vertices.size():
					face_arrays[Mesh.ARRAY_COLOR] = PackedColorArray([colors[face_indices[0]], colors[face_indices[1]], colors[face_indices[2]]])
			var face_mesh := ArrayMesh.new()
			face_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, face_arrays)
			face_mesh.surface_set_material(0, material)
			var visual := MeshInstance3D.new()
			visual.name = "%sFace%d" % [source.name, created]
			visual.mesh = face_mesh
			# These faces do not write depth; a shadow map would give them a
			# second, inconsistent notion of pixel coverage.
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			visual.layers = source.layers
			visual.sorting_use_aabb_center = false
			visual.set_meta(&"alpha_sort_visual", true)
			# Children inherit the source's visibility, including intentionally hidden
			# water/alternate geometry, and follow editor transform changes.
			source.add_child(visual)
			visual.position = center
			_visuals.append(visual)
			created += 1
	if created > 0:
		_source_layers[source.get_instance_id()] = source.layers
		# Retain the original mesh for collision, but draw only its generated faces.
		# Do not hide the source: that would also hide its visual children.
		# Change only the render instance, so saving the scene in the editor does
		# not persist a hidden source or zero layer mask into the imported scene.
		RenderingServer.instance_set_layer_mask(source.get_instance(), 0)


func _visual_material(material: Material, arrays: Array) -> Material:
	if not material is BaseMaterial3D:
		return material
	var base := material as BaseMaterial3D
	if base.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA:
		return material
	var opaque := base.albedo_color.a >= 1.0
	if opaque and base.albedo_texture != null:
		var image := base.albedo_texture.get_image()
		opaque = image != null and image.detect_alpha() == Image.ALPHA_NONE
	if opaque and base.vertex_color_use_as_albedo and arrays[Mesh.ARRAY_COLOR] is PackedColorArray:
		for color in arrays[Mesh.ARRAY_COLOR]:
			if color.a < 1.0:
				opaque = false
				break
	var visual_material := base.duplicate() as BaseMaterial3D
	visual_material.no_depth_test = false
	if opaque:
		# An alpha-enabled material with no transparent pixels belongs in the
		# opaque pass, where walls/platforms supply real occlusion depth.
		visual_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		visual_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	else:
		# Preserve fractional alpha; invisible texels must not occlude later faces.
		visual_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return visual_material
