extends RefCounted
## Generated from actors/blue_fish model and animation; see scripts/assets/extract_particle_fish.py.
const BODY_VERTICES := [Vector3(-108, 1, 0), Vector3(-44, -13, -31), Vector3(-62, -19, 12), Vector3(-44, 16, -31), Vector3(-62, 21, 12), Vector3(-47, 1, -64), Vector3(-97, 1, 23), Vector3(55, 1, 127), Vector3(41, 16, 56), Vector3(50, 16, -43), Vector3(41, -14, 56), Vector3(50, -13, -43), Vector3(62, 1, -92), Vector3(101, 1, 1)]
const BODY_UVS := [Vector2(14 / 1024.0, 566 / 1024.0), Vector2(286 / 1024.0, 688 / 1024.0), Vector2(210 / 1024.0, 502 / 1024.0), Vector2(286 / 1024.0, 688 / 1024.0), Vector2(210 / 1024.0, 502 / 1024.0), Vector2(274 / 1024.0, 830 / 1024.0), Vector2(62 / 1024.0, 462 / 1024.0), Vector2(712 / 1024.0, -8 / 1024.0), Vector2(656 / 1024.0, 298 / 1024.0), Vector2(692 / 1024.0, 722 / 1024.0), Vector2(656 / 1024.0, 298 / 1024.0), Vector2(692 / 1024.0, 722 / 1024.0), Vector2(742 / 1024.0, 930 / 1024.0), Vector2(910 / 1024.0, 520 / 1024.0)]
const BODY_INDICES := [0, 1, 2, 3, 0, 4, 5, 0, 3, 2, 6, 0, 0, 6, 4, 5, 1, 0, 4, 6, 7, 6, 2, 7, 7, 8, 4, 9, 4, 8, 9, 3, 4, 2, 10, 7, 1, 11, 2, 11, 10, 2, 1, 5, 12, 12, 5, 3, 9, 11, 12, 3, 9, 12, 12, 11, 1, 8, 7, 10, 13, 9, 8, 9, 13, 11, 11, 13, 10, 10, 13, 8]
const TAIL_VERTICES := [Vector3(67, 0, -58), Vector3(67, -3, -28), Vector3(0, 1, -3), Vector3(67, 4, 27), Vector3(53, 0, 0), Vector3(67, -3, 27), Vector3(0, 0, 5), Vector3(67, 4, -28), Vector3(67, 0, 57)]
const TAIL_UVS := [Vector2(736 / 1024.0, 728 / 1024.0), Vector2(704 / 1024.0, 574 / 1024.0), Vector2(1022 / 1024.0, 356 / 1024.0), Vector2(644 / 1024.0, 290 / 1024.0), Vector2(744 / 1024.0, 414 / 1024.0), Vector2(644 / 1024.0, 290 / 1024.0), Vector2(1016 / 1024.0, 312 / 1024.0), Vector2(704 / 1024.0, 574 / 1024.0), Vector2(612 / 1024.0, 138 / 1024.0)]
const TAIL_INDICES := [0, 1, 2, 2, 3, 4, 4, 5, 2, 2, 5, 6, 2, 1, 4, 2, 6, 3, 4, 7, 2, 2, 7, 0, 6, 8, 3, 3, 8, 5, 3, 5, 4, 4, 1, 7, 6, 5, 8, 1, 0, 7]
const VALUES := [0, -15, -15, -14, -12, -9, -6, -3, 0, 2, 5, 8, 10, 12, 14, 14, 14, 13, 12, 10, 9, 6, 4, 2, 0, -3, -5, -8, -10, -13, -15, -16383, -3082, -2534, -1289, 58, 912, 1322, 1722, 2098, 2436, 2721, 2940, 3078, 3121, 3054, 2863, 1933, 179, -1622, -2695, -3073, -3322, -3461, -3513, -3496, -3432, -3340, -3242, -3157, -3106, -3110, 17948, 17955, 17966, 17961, 17923, 17834, 17674, 17424, 17097, 16721, 16326, 15941, 15594, 15314, 15131, 15054, 15061, 15136, 15264, 15427, 15610, 15797, 15998, 16230, 16486, 16759, 17042, 17327, 17607, 17876]

static func mesh(tail: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array(TAIL_VERTICES if tail else BODY_VERTICES)
	for i in vertices.size(): vertices[i] *= 0.25 / LibSM64.scale_factor
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(TAIL_UVS if tail else BODY_UVS)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(TAIL_INDICES if tail else BODY_INDICES)
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

static func pose(visual: MeshInstance3D, age: float, at: Vector3, yaw: float) -> void:
	var frame := int(floorf(age)) % 30
	var next := (frame + 1) % 30
	var fraction := age - floorf(age)
	var root := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, float(VALUES[31]) * TAU / 65536.0)
	var body := Basis(Vector3.BACK, lerp_angle(float(VALUES[62 + frame]) * TAU / 65536.0, float(VALUES[62 + next]) * TAU / 65536.0, fraction))
	visual.basis = root * body
	visual.position = at + root * Vector3(lerpf(float(VALUES[1 + frame]), float(VALUES[1 + next]), fraction) - 16, 0, 0) * 0.25 / LibSM64.scale_factor
	if visual.get_child_count() > 0:
		var tail := visual.get_child(0) as Node3D
		tail.position.x = 97.0 * 0.25 / LibSM64.scale_factor
		tail.rotation.z = lerp_angle(float(VALUES[32 + frame]) * TAU / 65536.0, float(VALUES[32 + next]) * TAU / 65536.0, fraction)

