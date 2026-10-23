extends RefCounted
## Render 30 Hz object poses without moving their simulation/collision roots.
var previous: Dictionary = {}
var current: Dictionary = {}
var local_rest: Dictionary = {}
var was_visible: Dictionary = {}

func add_visual(node: Node3D) -> void:
	PhysicsInterpolationSetting.apply_to(node, false)
	previous[node] = node.global_transform
	current[node] = node.global_transform
	local_rest[node] = node.transform
	was_visible[node] = node.is_visible_in_tree()

func reset() -> void:
	for node in current:
		if is_instance_valid(node):
			if not node.top_level:
				node.transform = local_rest[node]
			current[node] = node.global_transform
			was_visible[node] = node.is_visible_in_tree()
	previous = current.duplicate()

func begin_tick() -> void:
	# Rendering writes visual transforms, so restore the last simulation pose.
	for node in current.keys():
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			current.erase(node)
			previous.erase(node)
			local_rest.erase(node)
			was_visible.erase(node)
			continue
		node.global_transform = current[node]
	previous = current.duplicate()

func end_tick() -> void:
	for node in current:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			current[node] = node.global_transform
			# Render96 clears object timestamps while outside the rendered view.
			# A newly visible object must not blend from its hidden pose.
			var visible_now: bool = node.is_visible_in_tree()
			if not visible_now or not was_visible[node]:
				previous[node] = current[node]
			was_visible[node] = visible_now

func render(alpha: float) -> void:
	for node in current:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.global_transform = interpolate_pose(previous[node], current[node], alpha)

# Render96ex/src/game/rendering_graph_node.c: interpolate_angle.
# Large per-tick turns are discontinuities; seam crossings still take the short arc.
static func interpolate_angle(previous_angle: float, current_angle: float, alpha: float) -> float:
	var first := wrapf(previous_angle, -PI, PI)
	var second := wrapf(current_angle, -PI, PI)
	var difference := absf(second - first)
	if difference >= PI / 2.0 and difference <= PI * 1.5:
		return current_angle
	return lerp_angle(first, second, alpha)

static func interpolate_pose(previous_pose: Transform3D, current_pose: Transform3D, alpha: float) -> Transform3D:
	var previous_scale := previous_pose.basis.get_scale()
	var current_scale := current_pose.basis.get_scale()
	var previous_rotation := Vector3.ZERO
	var current_rotation := Vector3.ZERO
	var previous_valid := previous_pose.basis.determinant() != 0.0
	var current_valid := current_pose.basis.determinant() != 0.0
	if previous_valid:
		previous_rotation = _rotation_basis(previous_pose.basis, previous_scale).get_euler(EULER_ORDER_YXZ)
	if current_valid:
		current_rotation = _rotation_basis(current_pose.basis, current_scale).get_euler(EULER_ORDER_YXZ)
	if not previous_valid:
		previous_rotation = current_rotation
	if not current_valid:
		current_rotation = previous_rotation
	var rotation := Vector3(
		interpolate_angle(previous_rotation.x, current_rotation.x, alpha),
		interpolate_angle(previous_rotation.y, current_rotation.y, alpha),
		interpolate_angle(previous_rotation.z, current_rotation.z, alpha))
	var scale := previous_scale.lerp(current_scale, alpha)
	# Render96 mtxf_scale_vec3f scales the rotation's columns (object axes).
	return Transform3D(Basis.from_euler(rotation, EULER_ORDER_YXZ).scaled_local(scale), previous_pose.origin.lerp(current_pose.origin, alpha))

static func _rotation_basis(basis: Basis, scale: Vector3) -> Basis:
	return Basis(basis.x / scale.x, basis.y / scale.y, basis.z / scale.z).orthonormalized()

static func fraction(accumulator: float, enabled: bool) -> float:
	return clampf((accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) * 30.0, 0.0, 1.0) if enabled else 1.0
