extends Node3D
## Original display lists, fixed N64 lights and animated-part hierarchy.
const MATERIAL = preload("res://assets/new_game_intro/actor_material.gdshader")
const PEACH_EYES := ["open", "mostly_open", "mostly_closed", "closed"]
const BLINK_CASES := [2, 3, 2, 1, 2, 3, 2]
var data: Dictionary
var joints: Array[Node3D] = []
var meshes: Array[MeshInstance3D] = []
var materials: Array[ShaderMaterial] = []
var textures: Dictionary = {}
var anim_state := -1
var eye_materials: Array[ShaderMaterial] = []
var actor_name := ""
var asset_folder := "res://assets/new_game_intro/"

func _texture(filename: String) -> Texture2D:
	if not textures.has(filename):
		textures[filename] = load(asset_folder + filename) as Texture2D
	return textures[filename]

func _color(values: Array) -> Color:
	return Color(values[0] / 255.0, values[1] / 255.0, values[2] / 255.0)

func load_actor(actor: String) -> void:
	actor_name = actor
	var default_tint := Color(0.0, 1.0, 0.0, 1.0) if actor == "warp_pipe" else Color.WHITE
	data = JSON.parse_string(FileAccess.get_file_as_string(asset_folder + actor + ".json"))
	for node: Dictionary in data.nodes:
		var joint := Node3D.new()
		joint.position = Vector3(node.offset[0], node.offset[1], node.offset[2]) * 0.01
		if int(node.parent) < 0:
			add_child(joint)
		else:
			joints[int(node.parent)].add_child(joint)
		joints.append(joint)
		for display: String in node.meshes:
			var mesh := ArrayMesh.new()
			for surface: Dictionary in data.meshes[display]:
				var vertices := PackedVector3Array()
				var normals := PackedVector3Array()
				var uvs := PackedVector2Array()
				for v: Array in surface.vertices:
					vertices.append(Vector3(v[0], v[1], v[2]) * 0.01)
					normals.append(Vector3(v[3], v[4], v[5]).normalized())
					uvs.append(Vector2(v[6], v[7]))
				var arrays := []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX] = vertices
				arrays[Mesh.ARRAY_NORMAL] = normals
				arrays[Mesh.ARRAY_TEX_UV] = uvs
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				var material := ShaderMaterial.new()
				material.shader = MATERIAL
				material.set_shader_parameter("tint_color", default_tint)
				material.set_shader_parameter("ambient_color", _color(surface.ambient))
				material.set_shader_parameter("diffuse_color", _color(surface.color))
				var direction: Array = surface.light_direction
				material.set_shader_parameter("light_direction", Vector3(direction[0], direction[1], direction[2]))
				material.set_shader_parameter("wrap_s", bool(surface.wrap_s) and actor != "lakitu_cameraman")
				material.set_shader_parameter("wrap_t", bool(surface.wrap_t) and actor != "lakitu_cameraman")
				if not surface.texture.is_empty():
					material.set_shader_parameter("actor_texture", _texture(surface.texture))
					material.set_shader_parameter("use_texture", true)
				mesh.surface_set_material(mesh.get_surface_count() - 1, material)
				materials.append(material)
				if "peach_eye_" in str(surface.texture) or "lakitu_cameraman_eyes_" in str(surface.texture):
					eye_materials.append(material)
			var instance := MeshInstance3D.new()
			instance.mesh = mesh
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			joint.add_child(instance)
			meshes.append(instance)
	scale = Vector3.ONE * float(data.scale)
	pose(0)
	tick_blink(0)

func set_tint_color(color: Color) -> void:
	for material in materials:
		material.set_shader_parameter("tint_color", color)

func _sample_channel(index: int, frame: float) -> float:
	var count: int = data.indices[index * 2]
	var offset: int = data.indices[index * 2 + 1]
	var sample := int(fposmod(frame, float(data.frames))) if data.loop else clampi(int(frame), 0, int(data.frames) - 1)
	return float(data.values[offset + mini(sample, count - 1)])

func _channel_between(index: int, previous_frame: float, current_frame: float, alpha: float, angle := false) -> float:
	var first := _sample_channel(index, previous_frame)
	var second := _sample_channel(index, current_frame)
	if angle:
		return preload("res://assets/sm64_visual_interpolator.gd").interpolate_angle(first * TAU / 65536.0, second * TAU / 65536.0, alpha)
	return lerpf(first, second, alpha)

func pose(frame: float) -> void:
	pose_between(floorf(frame), floorf(frame) + 1.0, fposmod(frame, 1.0))

func pose_between(previous_frame: float, current_frame: float, alpha: float) -> void:
	for i in joints.size():
		var node: Dictionary = data.nodes[i]
		var offset := Vector3(node.offset[0], node.offset[1], node.offset[2]) * 0.01
		if i == 0:
			offset += Vector3(_channel_between(0, previous_frame, current_frame, alpha), _channel_between(1, previous_frame, current_frame, alpha), _channel_between(2, previous_frame, current_frame, alpha)) * 0.01
		var channel := (i + 1) * 3
		var angles := Vector3(_channel_between(channel, previous_frame, current_frame, alpha, true), _channel_between(channel + 1, previous_frame, current_frame, alpha, true), _channel_between(channel + 2, previous_frame, current_frame, alpha, true))
		joints[i].transform = Transform3D(Basis.from_euler(angles, EULER_ORDER_ZYX), offset)

func opacity(alpha: float) -> void:
	for mesh in meshes:
		mesh.transparency = 1.0 - alpha

func tick_blink(tick: int) -> void:
	if actor_name != "peach":
		return
	# mario_actions_cutscene.c geo_switch_peach_eyes (two ticks per case).
	var timer := ((tick + 0x20) >> 1) & 0x1F
	set_anim_state(BLINK_CASES[timer] if timer < BLINK_CASES.size() else 1)

func set_anim_state(value: int) -> void:
	if anim_state == value or eye_materials.is_empty():
		return
	anim_state = value
	var filename := "peach_eye_%s.rgba16.png" % PEACH_EYES[clampi(value, 0, 3)] if actor_name == "peach" else "lakitu_cameraman_eyes_%s.rgba16.png" % ("closed" if value != 0 else "open")
	for material in eye_materials:
		material.set_shader_parameter("actor_texture", _texture(filename))
