extends Node3D
## Goddard dynlist geometry and skin weights; animation samples are in tenths
## of degrees, with one-based frames (objects.c: move_animator).
signal face_released

const DATA = preload("res://assets/title_screen/mario_head.json")
# gd_vertex_star spans 128 native units, regardless of replacement texture size.
const STAR_WORLD_SIZE := 128.0 * 0.01
const MAIN := "DYNOBJ_MARIO_MAIN_NET"
var data: Dictionary
var nodes: Dictionary = {}
var rest: Dictionary = {}
var poses: Dictionary = {}
var previous_poses: Dictionary = {}
var current_poses: Dictionary = {}
var meshes: Dictionary = {}
var sources: Dictionary = {}
var stars: Dictionary = {}
var star_lights: Dictionary = {}
var star_textures: Dictionary = {}
var star_tick := 0
var influences: Dictionary = {}
# The seven grabber groups and spring constants come from Goddard.
const GRABBERS := [
	[Vector3(-500, 0, -150), ["DYNOBJ_MARIO_LEFT_EAR_JOINT_1"]],
	[Vector3(500, 0, -150), ["DYNOBJ_MARIO_RIGHT_EAR_JOINT_1"]],
	[Vector3(0, 700, 300), ["DYNOBJ_MARIO_CAP_JOINT_1", "DYNOBJ_LEFT_EYELID_JOINT_1", "DYNOBJ_RIGHT_EYELID_JOINT_1", "DYNOBJ_MARIO_LEFT_EYEBROW_MPART_JOINT_1", "DYNOBJ_MARIO_RIGHT_EYEBROW_MPART_JOINT_1"]],
	[Vector3(0, 0, 600), ["DYNOBJ_MARIO_NOSE_JOINT_1"]],
	[Vector3(0, -300, 300), ["DYNOBJ_MARIO_LEFT_JAW_JOINT"]],
	[Vector3(250, -150, 300), ["DYNOBJ_MARIO_RIGHT_LIP_CORNER_JOINT_1", "DYNOBJ_MARIO_LEFT_MUSTACHE_JOINT_1"]],
	[Vector3(-250, -150, 300), ["DYNOBJ_MARIO_LEFT_LIP_CORNER_JOINT_1", "DYNOBJ_MARIO_RIGHT_MUSTACHE_JOINT_1"]],
]
# Native-unit ellipsoid bounds per grabber: ears, cap, nose, jaw, lip corners.
# The decomp supplies spring resistance; these bounds also constrain mouse pulls.
const PULL_LIMITS := [Vector3(250, 220, 150), Vector3(250, 220, 150),
	Vector3(260, 300, 160), Vector3(200, 180, 240), Vector3(200, 200, 120),
	Vector3(150, 140, 100), Vector3(150, 140, 100)]
var springs: Array[Dictionary] = []
var _grab_start_offset := Vector3.ZERO
var _drag_camera: Camera3D
var drag_joint := ""
var drag_origin := Vector2.ZERO
var drag_offset := Vector3.ZERO
var cursor := Vector2(160, 120)
var touch_drags: Dictionary = {}

func _ready() -> void:
	# Mesh deformation and light transforms use our 30 Hz snapshots.
	PhysicsInterpolationSetting.apply_to(self, false)
	for grabber in GRABBERS:
		springs.append({"offset": Vector3.ZERO, "velocity": Vector3.ZERO, "pulled": false})
	data = DATA.data.duplicate(true)
	for node: Dictionary in data.nodes:
		nodes[node.name] = node
		var local := _transform(node.rot, node.pos, node.scale)
		rest[node.name] = Transform3D.IDENTITY if node.name == MAIN else rest.get(node.parent, Transform3D.IDENTITY) * local
	for node: Dictionary in data.nodes:
		if node.has("sprite"):
			var star := Sprite3D.new()
			star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			star.shaded = false
			add_child(star)
			stars[node.name] = star
			# Proc8017A980 normalizes the vector from the shape to each star:
			# these are directional sources, without point-light attenuation.
			var light := DirectionalLight3D.new()
			light.name = "RedStarLight" if "Red" in node.sprite else "SilverStarLight"
			light.light_color = Color.RED if "Red" in node.sprite else Color.WHITE
			light.light_energy = 1.0
			light.light_intensity_lux = 1.3
			light.shadow_enabled = false
			add_child(light)
			star_lights[node.name] = light
			var textures: Array[Texture2D] = []
			for frame in 8:
				textures.append(load("res://assets/textures/intro_raw/%s_star_%d.rgba16.png" % ["red" if "Red" in node.sprite else "white", frame]))
			star_textures[node.name] = textures
	for node: Dictionary in data.nodes:
		if node.has("shape") and data.shapes.has(node.shape):
			var instance := MeshInstance3D.new()
			instance.mesh = ArrayMesh.new()
			add_child(instance)
			meshes[node.shape] = instance
			sources[node.shape] = node.name
			var vertices := PackedVector3Array()
			var weights: Array = []
			for point: Array in data.shapes[node.shape].vertices:
				vertices.append(_vec(point))
				weights.append([])
			influences[node.shape] = weights
			data.shapes[node.shape]["points"] = vertices
			var definition: Dictionary = data.shapes[node.shape]
			definition["materials"] = []
			definition["indices"] = []
			for color_index in definition.colors.size():
				var material := StandardMaterial3D.new()
				var rgb: Array = definition.colors[color_index]
				material.albedo_color = Color(rgb[0], rgb[1], rgb[2])
				material.metallic = 0.0
				material.roughness = 0.25
				material.metallic_specular = 0.1
				definition.materials.append(material)
				var indices := PackedInt32Array()
				for face: Array in definition.faces:
					if int(face[0]) == color_index:
						indices.append_array(PackedInt32Array([int(face[3]), int(face[2]), int(face[1])]))
				definition.indices.append(indices)
	for node: Dictionary in data.nodes:
		if node.weights.is_empty() or not influences.has(node.get("skin", "")):
			continue
		var shape: String = node.skin
		var owner: Transform3D = rest[sources[shape]]
		for weight: Array in node.weights:
			var index := int(weight[0])
			var point: Vector3 = data.shapes[shape].points[index]
			influences[shape][index].append([node.name, float(weight[1]), (rest[node.name] as Transform3D).affine_inverse() * owner * point])
	pose(0, 69.0, false)

func _vec(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])

func _transform(rot: Array, pos: Array, size: Array) -> Transform3D:
	# Goddard applies X, Y, Z rotations to row vectors.
	var basis := Basis(Vector3.BACK, deg_to_rad(rot[2])) * Basis(Vector3.UP, deg_to_rad(rot[1])) * Basis(Vector3.RIGHT, deg_to_rad(rot[0]))
	return Transform3D(basis.scaled_local(_vec(size)), _vec(pos))

func pose(sequence: int, frame: float, follow_cursor: bool, render_now := true) -> void:
	for node: Dictionary in data.nodes:
		var rot: Array = node.rot
		var pos: Array = node.pos
		if node.has("animation") and node.animation[mini(sequence, node.animation.size() - 1)][0] != "GD_ANIM_EMPTY":
			var animation: Array = node.animation[mini(sequence, node.animation.size() - 1)]
			var samples: Array = animation[1]
			var sample_frame := frame if frame <= samples.size() else 1.0
			var index := clampi(int(sample_frame) - 1, 0, samples.size() - 1)
			var next := (index + 1) % samples.size()
			var sample: Array = []
			for axis in samples[index].size():
				sample.append(lerpf(samples[index][axis], samples[next][axis], fmod(sample_frame, 1.0)))
			if animation[0] == "GD_ANIM_POS3S":
				pos = sample
			else:
				rot = [sample[0] * 0.1, sample[1] * 0.1, sample[2] * 0.1]
				if sample.size() == 6:
					pos = sample.slice(3, 6)
		var local := _transform(rot, pos, node.scale)
		var world: Transform3D = poses.get(node.parent, Transform3D.IDENTITY) * local
		poses[node.name] = world
	# Grabber corrections apply to world matrices after hierarchy propagation.
	for i in GRABBERS.size():
		for joint: String in GRABBERS[i][1]:
			if poses.has(joint):
				poses[joint].origin += springs[i].offset
	if follow_cursor:
		for eye in ["DYNOBJ_MARIO_LEFT_EYE_UNKNOWN_NET", "DYNOBJ_MARIO_RIGHT_EYE_UNKNOWN_NET"]:
			var origin: Vector3 = poses[eye].origin * 0.01
			var screen := screen_to_menu(get_viewport().get_camera_3d().unproject_position(origin))
			var offset := Vector3(cursor.x - screen.x, screen.y - cursor.y, 0.0) * 2.0
			poses[eye].origin += offset.limit_length(30.0)
	previous_poses = current_poses.duplicate()
	current_poses = poses.duplicate()
	if previous_poses.is_empty():
		reset_interpolation()
	for name: String in stars:
		# draw_light advances a shared counter once per light, with each
		# texture repeated twice in the 16-entry display-list table.
		stars[name].texture = star_textures[name][(star_tick % 16) / 2]
		var texture: Texture2D = stars[name].texture
		stars[name].pixel_size = STAR_WORLD_SIZE / float(texture.get_width())
		stars[name].offset.y = float(texture.get_height()) * 0.5
		star_tick += 1
	if render_now:
		_draw_pose()

func reset_interpolation() -> void:
	previous_poses = current_poses.duplicate()

func render(fraction: float) -> void:
	if current_poses.is_empty():
		return
	var alpha := clampf(fraction, 0.0, 1.0)
	for name: String in current_poses:
		var previous: Transform3D = previous_poses[name]
		var current: Transform3D = current_poses[name]
		poses[name] = previous if alpha <= 0.0 else (current if alpha >= 1.0 else previous.interpolate_with(current, alpha))
	_draw_pose()

func _draw_pose() -> void:
	for name: String in stars:
		stars[name].position = poses[name].origin * 0.01
	_update_star_lights()
	for shape: String in meshes:
		_draw_shape(shape)

func _update_star_lights() -> void:
	var face_origin: Vector3 = poses[MAIN].origin * 0.01
	for name: String in star_lights:
		var light: DirectionalLight3D = star_lights[name]
		light.position = stars[name].position
		var direction := face_origin - light.position
		if direction.length_squared() > 0.000001:
			var up := Vector3.RIGHT if absf(direction.normalized().dot(Vector3.UP)) > 0.999 else Vector3.UP
			light.basis = Basis.looking_at(direction, up)

func _draw_shape(shape: String) -> void:
	var definition: Dictionary = data.shapes[shape]
	var vertices: PackedVector3Array = definition.points
	var result := PackedVector3Array()
	for i in vertices.size():
		var remaining := 1.0
		var point := Vector3.ZERO
		for weight: Array in influences[shape][i]:
			remaining -= weight[1]
			point += (poses[weight[0]] as Transform3D) * (weight[2] as Vector3) * float(weight[1])
		point += (poses[sources[shape]] as Transform3D) * vertices[i] * remaining
		result.append(point * 0.01)
	var normals := PackedVector3Array()
	normals.resize(result.size())
	for face: Array in definition.faces:
		var a := int(face[1]); var b := int(face[2]); var c := int(face[3])
		var normal := (result[b] - result[a]).cross(result[c] - result[a]).normalized()
		normals[a] += normal; normals[b] += normal; normals[c] += normal
	for i in normals.size():
		normals[i] = normals[i].normalized()
	var mesh: ArrayMesh = meshes[shape].mesh
	mesh.clear_surfaces()
	for color_index in definition.colors.size():
		var indices: PackedInt32Array = definition.indices[color_index]
		if indices.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = result
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, definition.materials[color_index])

static func menu_transform_for_size(size: Vector2) -> Transform2D:
	var factor := size.y / 240.0
	return Transform2D(Vector2(factor, 0.0), Vector2(0.0, factor), Vector2((size.x - 320.0 * factor) * 0.5, 0.0))

func screen_to_menu(point: Vector2) -> Vector2:
	return menu_transform_for_size(get_viewport().get_visible_rect().size).affine_inverse() * point

func menu_to_screen(point: Vector2) -> Vector2:
	return menu_transform_for_size(get_viewport().get_visible_rect().size) * point

func _limit_pull(offset: Vector3, region: int) -> Vector3:
	var bounds: Vector3 = PULL_LIMITS[region]
	return (offset / bounds).limit_length(1.0) * bounds

func begin_drag(point: Vector2, camera: Camera3D) -> void:
	var closest := maxf(40.0 * get_viewport().get_visible_rect().size.y / 480.0, 56.0 if OS.has_feature("mobile") else 0.0)
	_drag_camera = camera
	drag_joint = ""
	for region in GRABBERS.size():
		var pair: Array = GRABBERS[region]
		var projected := camera.unproject_position(pair[0] * 0.01)
		var distance := projected.distance_to(point)
		if distance < closest:
			closest = distance
			drag_joint = pair[1][0]
			drag_origin = point
			_grab_start_offset = springs[region].offset
			drag_offset = _grab_start_offset
	if not drag_joint.is_empty() and LibSM64Global.mario_texture != null:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_PINCH_MARIO_FACE)

func move_drag(point: Vector2) -> void:
	if not drag_joint.is_empty() and is_instance_valid(_drag_camera):
		var offset := _grab_start_offset + (_drag_camera.project_position(point, 20.0) - _drag_camera.project_position(drag_origin, 20.0)) * 100.0
		for region in GRABBERS.size():
			if drag_joint == GRABBERS[region][1][0]:
				drag_offset = _limit_pull(offset, region)
				break

func tick_grabbers(freeze: bool) -> void:
	var released := false
	for i in GRABBERS.size():
		var spring := springs[i]
		var offset: Vector3 = spring.offset
		var active_offset: Variant = null
		for touch in touch_drags.values():
			if touch.region == i:
				active_offset = touch.offset
				break
		if active_offset != null or drag_joint == GRABBERS[i][1][0]:
			offset = _limit_pull(active_offset if active_offset != null else drag_offset, i)
			spring.velocity = offset * -0.25
			spring.pulled = true
		elif freeze:
			# A can be released while R keeps this region pinned. Its release
			# sound stays pending until R is released (joints.c flag 0x2000).
			spring.velocity = Vector3.ZERO
		else:
			if spring.pulled:
				released = true
				spring.pulled = false
			spring.velocity = (spring.velocity - offset * 0.5) * 0.8
			var velocity: Vector3 = spring.velocity
			if absf(velocity.x) + absf(velocity.y) + absf(velocity.z) < 1.0 and absf(offset.x) + absf(offset.y) + absf(offset.z) < 1.0:
				offset = Vector3.ZERO
				spring.velocity = Vector3.ZERO
		spring.offset = _limit_pull(offset + spring.velocity, i)
	if released:
		face_released.emit()
		if LibSM64Global.mario_texture != null:
			LibSM64.play_sound_global(LibSM64.SOUND_MENU_LET_GO_MARIO_FACE)

func end_drag() -> void:
	# Release is resolved on the simulation tick, after checking R.
	drag_joint = ""
	drag_offset = Vector3.ZERO

func begin_touch_drag(index: int, point: Vector2, camera: Camera3D) -> void:
	var closest := maxf(56.0, get_viewport().get_visible_rect().size.y * 0.09)
	var chosen := -1
	for region in GRABBERS.size():
		if touch_drags.values().any(func(touch): return touch.region == region):
			continue
		var distance := camera.unproject_position(GRABBERS[region][0] * 0.01).distance_to(point)
		if distance < closest:
			closest = distance
			chosen = region
	if chosen < 0:
		return
	touch_drags[index] = {"region": chosen, "origin": point, "start": springs[chosen].offset, "offset": springs[chosen].offset, "camera": camera}
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_PINCH_MARIO_FACE)

func move_touch_drag(index: int, point: Vector2) -> void:
	if not touch_drags.has(index):
		return
	var touch: Dictionary = touch_drags[index]
	var camera: Camera3D = touch.camera
	var offset: Vector3 = touch.start + (camera.project_position(point, 20.0) - camera.project_position(touch.origin, 20.0)) * 100.0
	touch.offset = _limit_pull(offset, touch.region)

func end_touch_drag(index: int) -> void:
	touch_drags.erase(index)
