extends Node3D

## Guards the JAW bone animation in models/yoshi3d_model.tscn.
## The old bug: Jaw position/rotation keys in the Idle clip were written at two
## timestamp precisions (frame/30 float32 <> 4-decimal seconds) with wildly
## conflicting values, so keys sat ~33 microseconds apart and the jaw teleported
## between the two divergent curves every frame (z even drifted below -1.0).
## The Fall clip carried two pairs of the same duplicate-time corruption.

const NEAR_DUP_WINDOW := 5e-4  # seconds; two keys closer than this must agree

var failed_checks := 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if ok:
		return
	failed_checks += 1
	printerr("FAIL: ", message)
	assert(false, message)

func angle_between(a: Quaternion, b: Quaternion) -> float:
	return 2.0 * acos(clampf(absf(a.dot(b)), 0.0, 1.0))

func _run() -> void:
	var model := preload("res://models/yoshi3d_model.tscn").instantiate() as Node3D
	add_child(model)
	var player: AnimationPlayer = model.get_node("AnimationPlayer")
	var skeleton: Skeleton3D = model.get_node("Skeleton3D")
	var jaw: int = skeleton.find_bone("Jaw")
	check(jaw >= 0, "Skeleton must expose the Jaw bone")
	var head: int = skeleton.find_bone("Head")
	var jaw_pivot: int = skeleton.find_bone("JawPivot")
	var jaw_mesh: MeshInstance3D = model.get_node("Skeleton3D/JawAttachment/LowerJaw")
	var jaw_vertices := PackedVector3Array()
	for surface in jaw_mesh.mesh.get_surface_count():
		jaw_vertices.append_array(jaw_mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
	check(head >= 0 and jaw_pivot >= 0, "Skeleton must expose Head and JawPivot")
	check(skeleton.get_bone_parent(jaw_pivot) == head, "JawPivot must follow Head")
	check(skeleton.get_bone_parent(jaw) == jaw_pivot, "Jaw must remain hinged to JawPivot")

	# JawPivot is a fixed hinge in Head space. The mouth animation belongs to
	# Jaw; a pivot keyed in Neck space lets the lower jaw drift off the face.
	var hinge_pose := Transform3D(Basis(Quaternion(0.096829273, 0.055012647, -0.490909457, 0.864063442)),
		Vector3(-1.47771884, -0.32106058, -0.02682512))
	player.play("Idle")
	player.seek(0.0, true)
	var rear_edge := Vector3(-0.13, 0.27, 0)
	var rear_target: Vector3 = skeleton.get_bone_pose(jaw_pivot) * skeleton.get_bone_pose(jaw) * jaw_mesh.transform * rear_edge
	check(rear_target.x > 0.2 and rear_target.x < 0.8,
		"Jaw rear edge must connect below the eye, at the base of the head")
	for anim_name in ["Idle", "Walk", "Jump", "Flutter", "Fall", "FallStatic"]:
		var clip: Animation = player.get_animation(anim_name)
		player.play(anim_name)
		for step in range(ceili(clip.length * 60.0) + 1):
			player.seek(minf(step / 60.0, clip.length), true)
			var pivot_pose := skeleton.get_bone_pose(jaw_pivot)
			check(pivot_pose.origin.distance_to(hinge_pose.origin) < 0.001,
				"%s JawPivot must stay at its Head-local hinge" % anim_name)
			check(angle_between(pivot_pose.basis.get_rotation_quaternion(), hinge_pose.basis.get_rotation_quaternion()) < 0.001,
				"%s JawPivot must keep its Head-local rotation" % anim_name)
			var rear_position: Vector3 = pivot_pose * skeleton.get_bone_pose(jaw) * jaw_mesh.transform * rear_edge
			check(rear_position.distance_to(rear_target) < 0.06,
				"%s lower jaw must stay attached at the rear edge (t=%.3f, error=%.4f)" % [anim_name, player.current_animation_position, rear_position.distance_to(rear_target)])
			if anim_name == "Walk":
				var jaw_to_head_pose := pivot_pose * skeleton.get_bone_pose(jaw) * jaw_mesh.transform
				var highest_jaw_x := -INF
				for vertex in jaw_vertices:
					highest_jaw_x = maxf(highest_jaw_x, (jaw_to_head_pose * vertex).x)
				check(highest_jaw_x < 1.6, "Walk jaw must stay below the eye")
	player.play("Idle")
	player.seek(0.0, true)
	await get_tree().process_frame
	var head_mesh: MeshInstance3D = model.get_node("Skeleton3D/HeadAttachment/Head")
	var jaw_to_head := head_mesh.global_transform.affine_inverse() * jaw_mesh.global_transform
	var jaw_min_x := INF
	var jaw_max_x := -INF
	for vertex in jaw_vertices:
		var head_x := (jaw_to_head * vertex).x
		jaw_min_x = minf(jaw_min_x, head_x)
		jaw_max_x = maxf(jaw_max_x, head_x)
	check(jaw_min_x > -0.5 and jaw_max_x > 0.9 and jaw_max_x < 1.5,
		"LowerJaw mesh must sit under the head rather than up by the eye (%.3f..%.3f)" % [jaw_min_x, jaw_max_x])

	# 1. Structural audit: every position/rotation track in every clip must have
	# near-duplicate keys that agree (no conflicting 33us teleport pairs).
	for anim_name in player.get_animation_list():
		var anim: Animation = player.get_animation(anim_name)
		for track in anim.get_track_count():
			var type := anim.track_get_type(track)
			if type != Animation.TYPE_POSITION_3D and type != Animation.TYPE_ROTATION_3D:
				continue
			var count := anim.track_get_key_count(track)
			# Times must be strictly increasing (no duplicated key times).
			for key in range(1, count):
				check(anim.track_get_key_time(track, key) > anim.track_get_key_time(track, key - 1),
					"%s track %d key times must be strictly increasing" % [anim_name, track])
			# Jaw tracks must have their expected key counts.
			if str(anim.track_get_path(track)) == "Skeleton3D:Jaw":
				var expected: Variant = {"Idle": 51, "Fall": 11}.get(anim_name)
				if expected != null:
					check(count == expected, "%s Jaw track %d must keep %d keys, has %d" % [anim_name, track, expected, count])
			for key in range(count):
				var t1 := anim.track_get_key_time(track, key)
				for next_key in range(key + 1, min(key + 5, count)):
					var t2 := anim.track_get_key_time(track, next_key)
					if t2 - t1 >= NEAR_DUP_WINDOW:
						break
					var v1: Variant
					var v2: Variant
					if type == Animation.TYPE_POSITION_3D:
						v1 = anim.position_track_interpolate(track, t1)
						v2 = anim.position_track_interpolate(track, t2)
						check((v1 as Vector3).distance_to(v2) < 0.01,
							"%s track %d keys at %.6f/%.6fs teleport: %s vs %s" % [anim_name, track, t1, t2, v1, v2])
					else:
						v1 = anim.rotation_track_interpolate(track, t1)
						v2 = anim.rotation_track_interpolate(track, t2)
						check(angle_between(v1, v2) < 0.01,
							"%s track %d keys at %.6f/%.6fs spin: %s vs %s" % [anim_name, track, t1, t2, v1, v2])

	# 2. Idle clip: drive the chomp and verify it is continuous, loop-safe, and
	# reaches both poses once per loop. Bone-local pose mirrors the raw track
	# values without parent-bone motion mixing in.
	player.play("Idle")
	player.seek(0.0, true)
	var step_seconds := 1.0 / 30.0
	var max_pos_delta := 0.0
	var max_z_delta := 0.0
	var max_angle_delta := 0.0
	var biggest_x := -1e9
	var biggest_z := -1e9
	var saw_open := false
	var saw_closed := false
	var previous_bone: Transform3D = skeleton.get_bone_pose(jaw)
	for step in range(300):
		player.advance(step_seconds)
		var bone := skeleton.get_bone_pose(jaw)
		var pos := bone.origin
		var rot := bone.basis.get_rotation_quaternion()
		max_pos_delta = maxf(max_pos_delta, pos.distance_to(previous_bone.origin))
		max_z_delta = maxf(max_z_delta, absf(pos.z - previous_bone.origin.z))
		max_angle_delta = maxf(max_angle_delta, angle_between(rot, previous_bone.basis.get_rotation_quaternion()))
		biggest_x = maxf(biggest_x, pos.x)
		biggest_z = maxf(biggest_z, absf(pos.z - 0.017072039))
		if pos.x > 2.2:
			saw_open = true
		if pos.x < 1.44:
			saw_closed = true
		previous_bone = bone
	print("Idle jaw motion: max frame delta %.4f, z %.6f, angle %.4f rad, open x %.4f" % [
		max_pos_delta, max_z_delta, max_angle_delta, biggest_x])
	check(max_pos_delta < 0.2, "Idle jaw must not teleport between frames (position)")
	check(max_z_delta < 0.01, "Idle jaw must stay on its motion plane during Idle")
	check(max_angle_delta < 0.13, "Idle jaw must not spin between frames (rotation)")
	check(biggest_z < 0.05, "Idle jaw pose must stay near its authored plane")
	check(biggest_x > 2.2, "Idle chomp must reach the open pose")
	check(saw_closed, "Idle chomp must return to the closed pose")

	# 2b. Idle neck: the Neck bone must follow the jaw chomp (composed +12 deg
	# peak tilt proportional to the jaw openness), stay smooth, and be back
	# on the authored pose by the shut hold / loop seam.
	var neck: int = skeleton.find_bone("Neck")
	check(neck >= 0, "Skeleton must expose the Neck bone")
	player.seek(0.0, true)
	var neck_baseline: Quaternion = skeleton.get_bone_pose(neck).basis.get_rotation_quaternion()
	var neck_max_follow := 0.0
	var neck_max_step := 0.0
	var neck_prev: Quaternion = neck_baseline
	var neck_tail_return := 0.0
	for step in range(300):
		player.advance(step_seconds)
		var quat: Quaternion = skeleton.get_bone_pose(neck).basis.get_rotation_quaternion()
		neck_max_follow = maxf(neck_max_follow, angle_between(quat, neck_baseline))
		neck_max_step = maxf(neck_max_step, angle_between(quat, neck_prev))
		neck_prev = quat
		if player.current_animation_position > 1.5 and player.current_animation_position < 1.666:
			neck_tail_return = maxf(neck_tail_return, angle_between(quat, neck_baseline))
	print("Idle neck follow: max %.4f rad, step %.4f rad, tail return %.4f rad" % [
		neck_max_follow, neck_max_step, neck_tail_return])
	# Measured behaviour: authored neck dip (~2 deg) runs opposite-sign to the
	# composed +12 deg tilt, so the net excursion is ~10 deg (0.17 rad) rather
	# than a naive 12+ deg sum; the visual sweep validated exactly this net look.
	check(neck_max_follow > 0.14, "Idle neck must follow the jaw chomp")
	check(neck_max_follow < 0.22, "Idle neck follow must not exaggerate")
	check(neck_max_step < 0.05, "Idle neck tilt must stay smooth")
	check(neck_tail_return < 0.09, "Idle neck must settle for the shut hold")

	# 3. Fall clip: the mouth now opens smoothly over the landing frames
	# (monotonic, single curve) instead of snapping between duplicate keys.
	player.play("Fall")
	player.seek(0.0, true)
	var fall_xs: Array[float] = []
	var fall_zs: Array[float] = []
	for step in range(12):
		fall_xs.append(skeleton.get_bone_pose(jaw).origin.x)
		fall_zs.append(skeleton.get_bone_pose(jaw).origin.z)
		player.advance(step_seconds)
	for index in range(fall_xs.size() - 1):
		check(fall_xs[index + 1] >= fall_xs[index] - 1e-5,
			"Fall jaw must open monotonically without teleporting")
	check(fall_xs.back() > fall_xs.front() + 1.0,
		"Fall jaw must end on the fully open pose")
	for z in fall_zs:
		check(absf(z - 0.017072039) < 0.05, "Fall jaw must stay on its motion plane")
	print("Fall jaw opens monotonically to the landing pose.")

	if failed_checks > 0:
		print("Yoshi jaw regression FAILED with %d failing check(s)" % failed_checks)
		get_tree().quit(1)
		return
	print("Yoshi jaw regression test passed!")
	get_tree().quit(0)
