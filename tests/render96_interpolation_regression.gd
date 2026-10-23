extends Node3D
const History = preload("res://assets/sm64_visual_interpolator.gd")
const Actor = preload("res://assets/new_game_intro/native_actor.gd")
var checks := 0
var failures := 0
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	# Source: Render96ex rendering_graph_node.c interpolate_angle and
	# geo_process_animated_part. Expected values are independently chosen arcs.
	for degrees in [0.0, 20.0, -40.0, 89.0]:
		check(is_zero_approx(angle_difference(History.interpolate_angle(0, deg_to_rad(degrees), 0.5), deg_to_rad(degrees / 2))), "small native turn blends: %s" % degrees)
	for degrees in [90.0, -90.0, 130.0, -179.0, 180.0]:
		check(is_zero_approx(angle_difference(History.interpolate_angle(0, deg_to_rad(degrees), 0.5), deg_to_rad(degrees))), "large native turn snaps: %s" % degrees)
	check(is_zero_approx(angle_difference(History.interpolate_angle(deg_to_rad(170), deg_to_rad(-170), 0.5), PI)), "yaw seam takes the short arc")
	var pose := History.interpolate_pose(Transform3D.IDENTITY, Transform3D(Basis(Vector3.UP, deg_to_rad(130)).scaled(Vector3(2, 0.3, 2)), Vector3(4, 2, -6)), 0.5)
	check(pose.origin.is_equal_approx(Vector3(2, 1, -3)), "translation remains linear during a snapped rotation")
	check(pose.basis.get_scale().is_equal_approx(Vector3(1.5, 0.65, 1.5)), "squash scale remains linear during a snapped rotation")
	check(pose.basis.orthonormalized().is_equal_approx(Basis(Vector3.UP, deg_to_rad(130))), "object matrix uses native angle discontinuity")
	var tiny := Transform3D(Basis(Vector3.UP, 0.2).scaled(Vector3.ONE * 0.01), Vector3.ZERO)
	var tiny_next := Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3.ONE * 0.01), Vector3.ZERO)
	check(History.interpolate_pose(tiny, tiny_next, 0.5).basis.orthonormalized().is_equal_approx(Basis(Vector3.UP, 0.3)), "small nonzero scales retain their rotation")
	var zero := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO)
	var grown := History.interpolate_pose(zero, tiny_next, 0.5)
	check(grown.basis.is_finite() and grown.basis.get_scale().is_equal_approx(Vector3.ONE * 0.005), "zero-scale birth grows without invalid matrices")
	var actor := Actor.new()
	var rotated := Basis.from_euler(Vector3(0.2, 0.4, -0.3), EULER_ORDER_YXZ)
	var stretched := Transform3D(rotated.scaled_local(Vector3(2, 3, 4)), Vector3(1, 2, 3))
	for alpha in [0.0, 0.5, 1.0]:
		check(History.interpolate_pose(stretched, stretched, alpha).is_equal_approx(stretched), "rotated nonuniform scale retains the native object axes at %s" % alpha)
	var stretched_next := Transform3D(rotated.scaled_local(Vector3(4, 5, 6)), Vector3(3, 4, 5))
	check(History.interpolate_pose(stretched, stretched_next, 0.5).is_equal_approx(Transform3D(rotated.scaled_local(Vector3(3, 4, 5)), Vector3(2, 3, 4))), "native scale blends independently along each rotated object axis")
	add_child(actor)
	actor.data = {"frames": 3, "loop": true, "nodes": [{"offset": [0,0,0]}], "indices": [3,0,1,3,1,3,1,3,1,3,1,3], "values": [0,100,300,0]}
	var joint := Node3D.new()
	actor.add_child(joint)
	actor.joints.append(joint)
	actor.pose(2.5)
	check(is_equal_approx(joint.position.x, 1.5), "loop blends the last sampled frame with frame zero")
	actor.pose_between(0,2,0.5)
	check(is_equal_approx(joint.position.x, 1.5), "animation interpolation uses actual endpoints after skipped frames")
	actor.data.loop = false
	actor.pose(-0.5)
	check(is_zero_approx(joint.position.x), "nonlooping animation clamps before its first frame")
	actor.pose(3.5)
	check(is_equal_approx(joint.position.x, 3), "nonlooping animation clamps after its final frame")
	var king := preload("res://assets/bob_objects/actor.gd").new()
	add_child(king)
	king.load_bob_actor("king_bobomb")
	king.pose_animation(1,0)
	var expected: Array[Transform3D] = []
	for bone in king.joints: expected.append(bone.transform)
	king.pose_animation_between(5,20,1,0,0.5)
	var same := true
	for i in king.joints.size(): same = same and king.joints[i].transform.is_equal_approx(expected[i])
	check(same, "animation ID change discards the previous clip pose")
	print("Render96 interpolation: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
