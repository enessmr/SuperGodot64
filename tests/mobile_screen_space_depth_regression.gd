extends Node3D
var effect: CompositorEffect
func mesh_box(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = at
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material_override = material
	add_child(mesh)
	return mesh
func frame_image() -> Image:
	for i in 12: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 1.5, 6)
	camera.look_at(Vector3(0, 0.8, 0))
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.12, 0.12, 0.12)
	add_child(world)
	effect = load("res://assets/mobile_screen_space/mobile_screen_space.gd").new()
	effect.ssao_strength = 3.0
	effect.ao_radius = 4.0
	effect.ssao_bias = 0.0
	effect.ssao_samples = 24
	effect.resolution_scale = 0.5
	var compositor := Compositor.new()
	compositor.compositor_effects = [effect]
	world.compositor = compositor
	mesh_box(Vector3(0, -0.25, 0), Vector3(12, 0.5, 12), Color(0.7, 0.7, 0.7))
	mesh_box(Vector3(-1, 1, -1), Vector3(1, 2, 1), Color(0.7, 0.7, 0.7))
	mesh_box(Vector3(1, 0.5, 0), Vector3(1, 1, 1), Color(0.7, 0.7, 0.7))
	var panel := mesh_box(Vector3(-0.7, 1, 1), Vector3(0.75, 0.75, 0.05), Color(0.05, 0.2, 0.95))
	var material := panel.material_override as StandardMaterial3D
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	effect.enabled = false
	var baseline := await frame_image()
	effect.enabled = true
	var processed := await frame_image()
	baseline.save_png("/tmp/compositor-baseline.png")
	processed.save_png("/tmp/compositor-processed.png")
	var transparent_error := 0.0
	var opaque_changes := 0
	var blue_pixels := 0
	var flat_floor_error := 0.0
	for y in baseline.get_height():
		for x in baseline.get_width():
			var a := baseline.get_pixel(x, y)
			var b := processed.get_pixel(x, y)
			var error := maxf(absf(a.r-b.r), maxf(absf(a.g-b.g), absf(a.b-b.b)))
			if x < 80 and y > 260 and y < 300:
				flat_floor_error = maxf(flat_floor_error, error)
			if a.b > a.r * 2.0 and a.b > a.g * 1.4 and a.b > 0.3:
				blue_pixels += 1
				transparent_error = maxf(transparent_error, error)
			elif error > 0.02:
				opaque_changes += 1
	print("COMPOSITOR_PROOF transparent_pixels=%d max_error=%f opaque_changes=%d flat_floor_error=%f" % [blue_pixels, transparent_error, opaque_changes, flat_floor_error])
	get_tree().quit(0 if blue_pixels > 100 and transparent_error < 0.02 and opaque_changes > 100 and flat_floor_error < 0.02 else 1)
