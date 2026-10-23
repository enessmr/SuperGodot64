extends Node3D

var failures := 0
var transitions := 0
var interpolated_frames := 0
var longest_update_us := 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	assert(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init())
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 1, 20)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var surfaces := LibSM64StaticSurfacesHandler.new()
	add_child(surfaces)
	surfaces.load_static_surfaces()
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.camera = self
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_LEVEL_GRASS, 0.0)
	# Both the pickup animation and audio must run: silent flags on an idle
	# Mario miss the held-wing display lists that used to hang the adapter.
	for caps in [[4, 8, 2], [4, 2, 8], [8, 4, 2], [8, 2, 4], [2, 4, 8], [2, 8, 4]]:
		mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
		mario.action = LibSM64.ACT_IDLE
		for cap in caps:
			mario.interact_cap(cap, 60.0)
			for tick in 150:
				var started := Time.get_ticks_usec()
				mario._tick()
				mario._update_non_lerped_members_from_mario_state()
				var current: Array = mario._mario_interpolator.array_mesh_triangles_current
				var previous: Array = mario._mario_interpolator.array_mesh_triangles_previous
				var blended: Array = mario._mario_interpolator.interpolate_array_mesh_triangles(0.5)
				var vertices: PackedVector3Array = current[Mesh.ARRAY_VERTEX]
				if vertices.size() != previous[Mesh.ARRAY_VERTEX].size() or not compatible_uvs(current[Mesh.ARRAY_TEX_UV], previous[Mesh.ARRAY_TEX_UV]):
					transitions += 1
					var offset: Vector3 = (mario._mario_interpolator.mario_state_previous.position - mario._mario_interpolator.mario_state_current.position) * 0.5
					var follows_root: bool = blended[Mesh.ARRAY_VERTEX].size() == vertices.size()
					for index in vertices.size():
						follows_root = follows_root and blended[Mesh.ARRAY_VERTEX][index].is_equal_approx(vertices[index] + offset)
					if not follows_root or blended[Mesh.ARRAY_TEX_UV] != current[Mesh.ARRAY_TEX_UV]:
						failures += 1
				elif not vertices.is_empty():
					interpolated_frames += 1
					var expected: Vector3 = previous[Mesh.ARRAY_VERTEX][0].lerp(vertices[0], 0.5)
					if not blended[Mesh.ARRAY_VERTEX][0].is_equal_approx(expected):
						failures += 1
				mario._update_mesh(0.5)
				LibSM64.audio_tick(0, 2200)
				longest_update_us = maxi(longest_update_us, Time.get_ticks_usec() - started)
			if (mario.flags & cap) == 0:
				failures += 1
		print("COMBINED_CAP completed order=", caps)
	if transitions == 0 or interpolated_frames == 0 or longest_update_us > 100000:
		failures += 1
	mario.delete()
	LibSM64Global.terminate()
	print("COMBINED_CAP transitions=", transitions, " interpolated_frames=", interpolated_frames, " max_update_us=", longest_update_us, " failures=", failures)
	get_tree().quit(1 if failures else 0)

# Eye atlas swaps retain vertex correspondence; cap and hand topology changes do not.
func compatible_uvs(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if a[index] == b[index]:
			continue
		var cell_a := roundi(a[index].x * 11.0)
		var cell_b := roundi(b[index].x * 11.0)
		if cell_a < 5 or cell_a > 8 or cell_b < 5 or cell_b > 8 or not is_equal_approx(a[index].y, b[index].y) or not is_equal_approx(a[index].x * 11.0 - cell_a, b[index].x * 11.0 - cell_b):
			return false
	return true
