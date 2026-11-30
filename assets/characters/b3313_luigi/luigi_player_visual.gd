extends Node3D

const MODEL_PATH := "res://assets/characters/b3313_luigi/scene.gltf"
const ANIMATIONS_PATH := "res://assets/characters/b3313_luigi/mario_animations.json"
const BODY_MESHES := [151, 154, 157, 160, 163, 166, 169, 175, 178]
const WING_MESH := 172
# Mario's 20 GEO_ANIMATED_PART nodes, in animation channel order. B3313's
# skin preserves the Render96 Mario/Luigi display-list hierarchy.
const BONE_SELECTORS := [
	"root_76_74", "bottom_75_75", "Chest_62_79", "_44_80",
	"002-offset_52_94", "LShoulder_51_95", "LArm_50_96", "LHand_48_99",
	"004-offset_61_102", "Rshoulder_60_103", "RArm_59_104", "RHand_57_107",
	"004-offset.001_67_111", "LThigh_66_112", "LLeg_65_113", "LFoot_64_114",
	"006-offset_74_115", "RThigh_73_116", "RLeg_72_117", "000-offset.014_71_118"
]
const BASE_POSITION := Vector3(0, 0.61, 0)
const MODEL_SCALE := 0.67
const REST_ANIMATION := 0x0E # MARIO_ANIM_A_POSE
const ARM_DROP := PI / 6.0

static var _animation_data: Dictionary = {}

var loaded := false
var _model: Node3D
var _skeleton: Skeleton3D
var _part_bones: Array[int] = []
var _bind_pose: Array[Quaternion] = []
var _body: Array[MeshInstance3D] = []
var _wings: Array[MeshInstance3D] = []
var _materials: Array[BaseMaterial3D] = []
var _alpha := -1.0
var _metal := false

func _ready() -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var err := document.append_from_file(MODEL_PATH, state)
	if err != OK:
		push_error("Playable Luigi model could not load: %s" % error_string(err))
		return
	_model = document.generate_scene(state)
	if _model == null:
		push_error("Playable Luigi model generated no scene")
		return
	add_child(_model)
	# The full-body rig imports upright, spanning roughly -0.9 to 2.1 units.
	# Match the native character's height and place its feet at ground level.
	_model.scale = Vector3.ONE * MODEL_SCALE
	_model.position = BASE_POSITION
	# The Sketchfab scene includes several spare hand/head variants and a
	# display sphere. Only the rigged full-body meshes belong on the player.
	for candidate in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh := candidate as MeshInstance3D
		var index := _mesh_index(mesh.name)
		if BODY_MESHES.has(index):
			_body.append(mesh)
			_prepare_materials(mesh)
		elif index == WING_MESH:
			_wings.append(mesh)
			_prepare_materials(mesh)
			mesh.hide()
		else:
			mesh.hide()
	for candidate in _model.find_children("*", "Skeleton3D", true, false):
		var skeleton := candidate as Skeleton3D
		if skeleton.get_bone_count() >= 40:
			_skeleton = skeleton
			break
	if _animation_data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ANIMATIONS_PATH))
		if parsed is Dictionary:
			_animation_data = parsed
	if _skeleton:
		for selector in BONE_SELECTORS:
			var linked := -1
			for index in _skeleton.get_bone_count():
				if selector in _skeleton.get_bone_name(index):
					linked = index
					break
			_part_bones.append(linked)
			_bind_pose.append(_skeleton.get_bone_pose_rotation(linked) if linked >= 0 else Quaternion.IDENTITY)
	loaded = not _body.is_empty() and _skeleton != null and not _animation_data.is_empty() and not _part_bones.has(-1)
	if not loaded:
		push_error("Playable Luigi: model parts, Mario animation data, or joint links are missing")

func _mesh_index(name: String) -> int:
	if not name.begins_with("Object_"):
		return -1
	return int(name.trim_prefix("Object_").split("_")[0])

func _prepare_materials(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null:
		return
	for surface in mesh.mesh.get_surface_count():
		var source := mesh.get_active_material(surface) as BaseMaterial3D
		if source == null:
			continue
		var material := source.duplicate() as BaseMaterial3D
		mesh.set_surface_override_material(surface, material)
		_materials.append(material)

func update_from_mario(mario: LibSM64Mario, flash_visible: bool, lerp_t: float) -> void:
	if not loaded:
		return
	visible = flash_visible
	# LibSM64Mario already rotates this child by face_angle. Keep Luigi's
	# local forward axis at +X instead of applying that yaw a second time.
	rotation.y = 0.0
	var winged := (int(mario.flags) & LibSM64.MARIO_WING_CAP) != 0
	for mesh in _wings:
		mesh.visible = winged
	var vanish := (int(mario.flags) & LibSM64.MARIO_VANISH_CAP) != 0
	var alpha := mario._alpha_multiplier * (0.5 if vanish else 1.0)
	var metal := (int(mario.flags) & LibSM64.MARIO_METAL_CAP) != 0
	if not is_equal_approx(alpha, _alpha) or metal != _metal:
		_alpha = alpha
		_metal = metal
		for material in _materials:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.999 else BaseMaterial3D.TRANSPARENCY_DISABLED
			material.albedo_color = Color(0.65, 0.65, 0.7, alpha) if metal else Color(1, 1, 1, alpha)
	_update_pose(mario, lerp_t if mario.interpolate else 1.0)

func _update_pose(mario: LibSM64Mario, lerp_t: float) -> void:
	var current_state: LibSM64MarioState = mario._mario_interpolator.mario_state_current
	var previous_state: LibSM64MarioState = mario._mario_interpolator.mario_state_previous
	if current_state == null:
		return
	var key := str(int(current_state.anim_id))
	if not _animation_data.has(key):
		return
	var animation: Array = _animation_data[key]
	var previous_animation: Array = animation
	if previous_state != null and _animation_data.has(str(int(previous_state.anim_id))):
		previous_animation = _animation_data[str(int(previous_state.anim_id))]
	var reference: Array = _animation_data[str(REST_ANIMATION)]
	var frame := clampi(int(current_state.anim_frame), 0, int(animation[1]) - 1)
	var previous_frame := clampi(int(previous_state.anim_frame), 0, int(previous_animation[1]) - 1) if previous_state != null else frame
	for part in BONE_SELECTORS.size():
		var current := _joint_rotation(animation, part, frame)
		var previous := _joint_rotation(previous_animation, part, previous_frame)
		var neutral := _joint_rotation(reference, part, 0)
		var arm_adjustment := Quaternion.IDENTITY
		# The Sketchfab bind pose leaves both arms horizontal. Lower them in
		# their mirrored local shoulder axes without tilting Mario's body rig.
		if part == 5:
			arm_adjustment = Quaternion(Vector3.UP, ARM_DROP)
		elif part == 9:
			arm_adjustment = Quaternion(Vector3.UP, -ARM_DROP)
		_skeleton.set_bone_pose_rotation(_part_bones[part], _bind_pose[part] * arm_adjustment * neutral.inverse() * previous.slerp(current, lerp_t))
	var origin := Vector3(_sample(animation, 0, frame), _sample(animation, 1, frame), _sample(animation, 2, frame))
	var previous_origin := Vector3(_sample(previous_animation, 0, previous_frame), _sample(previous_animation, 1, previous_frame), _sample(previous_animation, 2, previous_frame))
	var rest_origin := Vector3(_sample(reference, 0, 0), _sample(reference, 1, 0), _sample(reference, 2, 0))
	_model.position = BASE_POSITION + (previous_origin.lerp(origin, lerp_t) - rest_origin) * (0.01 * MODEL_SCALE)

func _joint_rotation(animation: Array, part: int, frame: int) -> Quaternion:
	var channel := (part + 1) * 3
	var angles := Vector3(
		_sample(animation, channel, frame),
		_sample(animation, channel + 1, frame),
		_sample(animation, channel + 2, frame)) * (TAU / 65536.0)
	return Basis.from_euler(angles, EULER_ORDER_ZYX).get_rotation_quaternion()

func _sample(animation: Array, channel: int, frame: int) -> float:
	var indices: Array = animation[2]
	var values: Array = animation[3]
	var count := int(indices[channel * 2])
	var offset := int(indices[channel * 2 + 1])
	return float(values[offset + mini(frame, count - 1)])
