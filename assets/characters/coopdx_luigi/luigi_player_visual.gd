extends Node3D

const MODEL_PATH := "res://assets/characters/coopdx_luigi/luigi.glb"
const MODEL_SCALE := 0.55
const BASE_POSITION := Vector3.ZERO
const HAND_MODEL_SCALE := 0.0046

var loaded := false
var _model: Node3D
var _animations: AnimationPlayer
var _body: MeshInstance3D
var _skeleton: Skeleton3D
var _head_bone := -1
var _left_wing_bone := -1
var _right_wing_bone := -1
var _left_hand_scale_bone := -1
var _right_hand_scale_bone := -1
var _head_base_rotation := Quaternion.IDENTITY
var _left_wing_base_rotation := Quaternion.IDENTITY
var _right_wing_base_rotation := Quaternion.IDENTITY
var _materials: Array[BaseMaterial3D] = []
var _material_colors: Array[Color] = []
var _wing_materials: Array[BaseMaterial3D] = []
var _wing_colors: Array[Color] = []
var _glove_material: BaseMaterial3D
var _glove_swapped := false
var _hand_meshes: Dictionary = {}
var _hand_materials: Array[BaseMaterial3D] = []
var _alpha := -1.0
var _metal := false

func _ready() -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var err := document.append_from_file(MODEL_PATH, state)
	if err != OK:
		push_error("CoopDX Luigi model could not load: %s" % error_string(err))
		return
	_model = document.generate_scene(state)
	if _model == null:
		push_error("CoopDX Luigi model generated no scene")
		return
	add_child(_model)
	_model.scale = Vector3.ONE * MODEL_SCALE
	_model.position = BASE_POSITION
	_body = _model.find_child("Luigi Mesh", true, false) as MeshInstance3D
	_animations = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = _model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton != null:
		_head_bone = _skeleton.find_bone("1 C-Up Head Rotation")
		_left_wing_bone = _skeleton.find_bone("1 Left Wing Rotation")
		_right_wing_bone = _skeleton.find_bone("1 Right Wing Rotation")
		_left_hand_scale_bone = _skeleton.find_bone("1 Left Hand Scale")
		_right_hand_scale_bone = _skeleton.find_bone("1 Right Hand Scale")
	if _body != null:
		for surface in _body.mesh.get_surface_count():
			var source := _body.get_active_material(surface) as BaseMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as BaseMaterial3D
			material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			material.texture_repeat = false
			# The GLB imports the wing alpha textures as hash transparency. Keep
			# their real alpha so feather edges blend without a stippled silhouette.
			if source.resource_name.begins_with("Wing"):
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			_body.set_surface_override_material(surface, material)
			if source.resource_name.begins_with("Gloves"):
				_glove_material = material
			if source.resource_name.begins_with("Wing"):
				_wing_materials.append(material)
				_wing_colors.append(material.albedo_color)
			else:
				_materials.append(material)
				_material_colors.append(material.albedo_color)
	loaded = _body != null and _skeleton != null and _animations != null and _animations.has_animation("0E")
	if not loaded:
		push_error("CoopDX Luigi mesh or animation clips are missing")
		return
	_animations.play("0E")
	_animations.seek(0.0, true)
	_create_hand_variants()
	_head_base_rotation = _skeleton.get_bone_pose_rotation(_head_bone)
	_left_wing_base_rotation = _skeleton.get_bone_pose_rotation(_left_wing_bone)
	_right_wing_base_rotation = _skeleton.get_bone_pose_rotation(_right_wing_bone)

func update_from_mario(mario: LibSM64Mario, flash_visible: bool, lerp_t: float) -> void:
	if not loaded:
		return
	visible = flash_visible
	var state: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	var previous_state: LibSM64MarioState = mario._mario_interpolator.mario_state_previous
	# These native actions add 180 degrees to the rendered model without
	# changing face_angle. An action can change during its final tick, after
	# applying its graphics turn, so use the action that began this tick.
	var rendered_action := -1
	if previous_state != null:
		rendered_action = int(previous_state.action)
	elif state != null:
		rendered_action = int(state.action)
	var graphics_half_turn := rendered_action in [
		LibSM64.ACT_FINISH_TURNING_AROUND,
		LibSM64.ACT_SIDE_FLIP,
		LibSM64.ACT_SIDE_FLIP_LAND,
		LibSM64.ACT_SIDE_FLIP_LAND_STOP,
		LibSM64.ACT_EXIT_AIRBORNE,
		LibSM64.ACT_EXIT_LAND_SAVE_DIALOG,
		LibSM64.ACT_SPECIAL_EXIT_AIRBORNE,
		LibSM64.ACT_END_WAVING_CUTSCENE,
	]
	rotation.y = -PI / 2.0 + (PI if graphics_half_turn else 0.0)
	if state != null:
		var clip := "%02X" % int(state.anim_id)
		if _animations.has_animation(clip):
			if _animations.current_animation != clip:
				_animations.play(clip)
			var frame := float(state.anim_frame)
			if mario.interpolate and previous_state != null and previous_state.anim_id == state.anim_id:
				var previous_frame := float(previous_state.anim_frame)
				if previous_frame <= frame:
					frame = lerpf(previous_frame, frame, lerp_t)
			_animations.seek(frame / 30.0, true)
	_update_head(mario)
	_update_hands(mario, state)
	var winged := (int(mario.flags) & LibSM64.MARIO_WING_CAP) != 0
	_update_wings(mario, winged)
	var vanish := (int(mario.flags) & LibSM64.MARIO_VANISH_CAP) != 0
	var alpha := mario._alpha_multiplier * (0.5 if vanish else 1.0)
	var metal := (int(mario.flags) & LibSM64.MARIO_METAL_CAP) != 0
	if not is_equal_approx(alpha, _alpha) or metal != _metal:
		_alpha = alpha
		_metal = metal
		for index in _materials.size():
			var material := _materials[index]
			var hidden_glove := material == _glove_material and _glove_swapped
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.999 or hidden_glove else BaseMaterial3D.TRANSPARENCY_DISABLED
			material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED if hidden_glove else BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			var color := Color(0.65, 0.65, 0.7, alpha) if metal else _material_colors[index]
			color.a = 0.0 if hidden_glove else alpha
			material.albedo_color = color
		for hand_material in _hand_materials:
			var hand_color := Color(0.65, 0.65, 0.7, alpha) if metal else Color(1.0, 1.0, 1.0, alpha)
			hand_material.albedo_color = hand_color
			hand_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.999 else BaseMaterial3D.TRANSPARENCY_DISABLED
	for index in _wing_materials.size():
		var material := _wing_materials[index]
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var color := _wing_colors[index]
		color.a = alpha if winged else 0.0
		material.albedo_color = color


func _update_head(mario: LibSM64Mario) -> void:
	if _head_bone < 0:
		return
	_skeleton.set_bone_pose_rotation(_head_bone, _head_base_rotation)
	var camera_rig := mario.camera
	if camera_rig != null and bool(camera_rig.get("first_person")):
		var view := get_viewport().get_camera_3d()
		if view != null:
			# The actor's gameplay forward is +X. Rotate the head toward the
			# native C-up view in the head bone's own coordinates.
			var forward := _skeleton.global_basis.inverse() * mario.global_basis.x
			var target := _skeleton.global_basis.inverse() * -view.global_basis.z
			var bone_basis := _skeleton.get_bone_global_pose(_head_bone).basis
			var local_forward := bone_basis.inverse() * forward
			var local_target := bone_basis.inverse() * target
			if local_forward.length_squared() > 0.001 and local_target.length_squared() > 0.001:
				var change := Quaternion(local_forward.normalized(), local_target.normalized())
				var amount := minf(1.0, deg_to_rad(70.0) / maxf(change.get_angle(), 0.001))
				_skeleton.set_bone_pose_rotation(_head_bone, _head_base_rotation * Quaternion.IDENTITY.slerp(change, amount))
	elif mario.dialog_look_up:
		_skeleton.set_bone_pose_rotation(_head_bone, _head_base_rotation * Quaternion(Vector3.FORWARD, deg_to_rad(25.0)))


func _create_hand_variants() -> void:
	for side in ["left", "right"]:
		var attachment := BoneAttachment3D.new()
		attachment.name = "%sHandShapes" % side.capitalize()
		attachment.bone_name = "%s Hand DL" % side.capitalize()
		_skeleton.add_child(attachment)
		for shape in (["fist", "open", "peace"] if side == "left" else ["fist", "open"]):
			var path := "res://assets/characters/coopdx_luigi/hands/%s_%s.obj" % [side, shape]
			var hand_mesh := load(path) as Mesh
			if hand_mesh == null:
				push_error("Luigi hand mesh is missing: %s" % path)
				continue
			var part := MeshInstance3D.new()
			part.name = "%s_%s" % [side, shape]
			part.mesh = hand_mesh
			part.scale = Vector3.ONE * HAND_MODEL_SCALE
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var material := StandardMaterial3D.new()
			material.resource_name = "Luigi %s %s" % [side, shape]
			material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			material.texture_repeat = false
			material.albedo_texture = load("res://assets/characters/coopdx_luigi/hands/%s.rgba16.png" % shape)
			part.material_override = material
			part.visible = false
			attachment.add_child(part)
			_hand_meshes["%s_%s" % [side, shape]] = part
			_hand_materials.append(material)


func _update_hands(mario: LibSM64Mario, state: LibSM64MarioState) -> void:
	var hand := mario.hand_state
	if mario.id >= 0 and LibSM64.has_method("get_mario_hand_state"):
		hand = int(LibSM64.call("get_mario_hand_state", mario.id))
	if hand == 0 and state != null and (int(state.action) & LibSM64.ACT_FLAG_SWIMMING_OR_FLYING) != 0:
		hand = 1
	var left_shape := ""
	var right_shape := ""
	match hand:
		1:
			left_shape = "open"
			right_shape = "open"
		2:
			left_shape = "peace"
			right_shape = "fist"
		3, 4:
			left_shape = "fist"
			right_shape = "fist"
		5:
			left_shape = "fist"
			right_shape = "open"
	var swapped := left_shape != "" and _hand_meshes.has("left_%s" % left_shape) and _hand_meshes.has("right_%s" % right_shape)
	if swapped != _glove_swapped:
		_glove_swapped = swapped
		if _glove_material != null:
			_glove_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if swapped else BaseMaterial3D.TRANSPARENCY_DISABLED
			_glove_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED if swapped else BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			var glove_color := _glove_material.albedo_color
			glove_color.a = 0.0 if swapped else maxf(_alpha, 0.0)
			_glove_material.albedo_color = glove_color
	for key in _hand_meshes:
		(_hand_meshes[key] as MeshInstance3D).visible = swapped and (key == "left_%s" % left_shape or key == "right_%s" % right_shape)


func _update_wings(mario: LibSM64Mario, winged: bool) -> void:
	if _left_wing_bone < 0 or _right_wing_bone < 0:
		return
	if not winged:
		_skeleton.set_bone_pose_rotation(_right_wing_bone, _right_wing_base_rotation)
		_skeleton.set_bone_pose_rotation(_left_wing_bone, _left_wing_base_rotation)
		return
	var tick := int(mario.get("_visual_tick"))
	var fast := mario.has_purple_wing_cap()
	var phase := float(tick % (8 if fast else 16)) * TAU / (8.0 if fast else 16.0)
	var angle := (cos(phase) + 1.0) * (3.0 * PI / 16.0 if fast else PI / 8.0)
	_skeleton.set_bone_pose_rotation(_right_wing_bone, _right_wing_base_rotation * Quaternion(Vector3.RIGHT, -angle))
	_skeleton.set_bone_pose_rotation(_left_wing_bone, _left_wing_base_rotation * Quaternion(Vector3.RIGHT, angle))
