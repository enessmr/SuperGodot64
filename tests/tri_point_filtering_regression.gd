extends Node

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var camera := Camera3D.new()
	camera.position.z = 5.0
	camera.current = true
	add_child(camera)
	var native_image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var native_texture := ImageTexture.create_from_image(native_image)
	var native_material := StandardMaterial3D.new()
	native_material.albedo_texture = native_texture
	var native_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.material = native_material
	native_mesh.mesh = box
	add_child(native_mesh)
	await get_tree().process_frame
	var filtered := native_mesh.get_active_material(0)
	check(filtered is ShaderMaterial, "N64-resolution 3D textures receive tri-point shader material")
	if filtered is ShaderMaterial:
		check(filtered.shader.code.contains("sample_three_point"), "Filtered material uses tri-point sampling")
		check(not filtered.shader.code.contains("ALPHA ="), "Opaque tri-point material writes depth without entering the transparent pass")
	for transparency_mode in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]:
		var mode_material := StandardMaterial3D.new()
		mode_material.transparency = transparency_mode
		mode_material.albedo_texture = native_texture
		var mode_mesh := MeshInstance3D.new()
		var mode_box := BoxMesh.new()
		mode_box.material = mode_material
		mode_mesh.mesh = mode_box
		add_child(mode_mesh)
		await get_tree().process_frame
		var mode_filtered := mode_mesh.get_active_material(0) as ShaderMaterial
		check(mode_filtered != null, "Transparency mode %d receives a tri-point shader" % transparency_mode)
		if mode_filtered == null:
			continue
		var shader_code := mode_filtered.shader.code
		if transparency_mode == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			check(shader_code.contains("discard;") and not shader_code.contains("ALPHA ="), "Alpha cutouts discard and write depth")
		elif transparency_mode == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			check(shader_code.contains("ALPHA_HASH_SCALE"), "Alpha hash retains its depth-aware mode")
		else:
			check(shader_code.contains("ALPHA ="), "Alpha blending remains transparent")
	for billboard_mode in [BaseMaterial3D.BILLBOARD_ENABLED, BaseMaterial3D.BILLBOARD_FIXED_Y, BaseMaterial3D.BILLBOARD_PARTICLES]:
		var billboard_material := StandardMaterial3D.new()
		billboard_material.albedo_texture = native_texture
		billboard_material.billboard_mode = billboard_mode
		billboard_material.billboard_keep_scale = true
		var billboard_mesh := MeshInstance3D.new()
		var billboard_quad := QuadMesh.new()
		billboard_quad.material = billboard_material
		billboard_mesh.mesh = billboard_quad
		add_child(billboard_mesh)
		await get_tree().process_frame
		var billboard_filtered := billboard_mesh.get_active_material(0) as ShaderMaterial
		check(billboard_filtered != null, "Billboard mode %d receives a tri-point shader" % billboard_mode)
		if billboard_filtered == null:
			continue
		var billboard_code := billboard_filtered.shader.code
		check(billboard_code.contains("MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX)"), "Billboard mode %d preserves camera-facing normals" % billboard_mode)
		check(billboard_code.contains("length(MODEL_MATRIX[0].xyz)"), "Billboard mode %d preserves mesh scale" % billboard_mode)
		if billboard_mode == BaseMaterial3D.BILLBOARD_PARTICLES:
			check(billboard_code.contains("INSTANCE_CUSTOM.x") and billboard_code.contains("INSTANCE_CUSTOM.z"), "Particle billboards retain rotation and frame animation")
		else:
			check(billboard_code.contains("MAIN_CAM_INV_VIEW_MATRIX"), "Billboard mode %d faces the active camera" % billboard_mode)

	var hd_image := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	var hd_texture := ImageTexture.create_from_image(hd_image)
	var hd_material := StandardMaterial3D.new()
	hd_material.albedo_texture = hd_texture
	var hd_mesh := MeshInstance3D.new()
	var hd_box := BoxMesh.new()
	hd_box.material = hd_material
	hd_mesh.mesh = hd_box
	add_child(hd_mesh)
	await get_tree().process_frame
	check(hd_mesh.get_active_material(0) == hd_material, "HD 3D textures keep their original material")
	var tower_scene := load("res://models/Nintendo 64 - Super Mario 64 - Locations - Tower of the Wing Cap/Wing Cap Tower/totwc_course.tscn") as PackedScene
	var tower := tower_scene.instantiate()
	add_child(tower)
	await get_tree().process_frame
	var tower_meshes := tower.find_children("*", "MeshInstance3D", true, false)
	var tower_filtered := 0
	var tower_unfiltered := 0
	for tower_node in tower_meshes:
		var tower_mesh := tower_node as MeshInstance3D
		for surface in tower_mesh.mesh.get_surface_count():
			var tower_material: Material = tower_mesh.get_active_material(surface)
			if tower_material is ShaderMaterial and tower_material.shader.code.contains("sample_three_point"):
				tower_filtered += 1
			elif tower_material is BaseMaterial3D and tower_material.albedo_texture != null:
				tower_unfiltered += 1
	check(tower_filtered > 0, "Tower textures receive tri-point filtering")
	check(tower_unfiltered == 0, "Tower textures do not retain bilinear materials")
	var grown_material := StandardMaterial3D.new()
	grown_material.albedo_texture = native_texture
	grown_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grown_material.grow = true
	grown_material.grow_amount = 0.003
	var grown_mesh := MeshInstance3D.new()
	var grown_box := BoxMesh.new()
	grown_box.material = grown_material
	grown_mesh.mesh = grown_box
	add_child(grown_mesh)
	await get_tree().process_frame
	var grown_filtered := grown_mesh.get_active_material(0) as ShaderMaterial
	check(grown_filtered != null, "Offset alpha material receives tri-point filtering")
	if grown_filtered != null:
		check(grown_filtered.shader.code.contains("VERTEX += NORMAL * grow_amount;"), "Tri-point shader preserves the cap-switch depth offset")
		check(is_equal_approx(float(grown_filtered.get_shader_parameter("grow_amount")), grown_material.grow_amount), "Tri-point material preserves the cap-switch offset amount")
	var shader_paths := [
		"res://assets/new_game_intro/actor_material.gdshader",
		"res://assets/bob_objects/actor_material.gdshader",
		"res://assets/castle_course_hill.gdshader",
		"res://assets/jrb_mountain_extend.gdshader",
		"res://assets/castle_environment/water.gdshader",
		"res://assets/star_select/star_body.gdshader",
		"res://assets/scrolling_uv.gdshader",
		"res://models/purple_coin_lambert.gdshader",
		"res://models/Nintendo 64 - Super Mario 64 - Locations - Peach's Castle Interior_ 1F/Peach's Castle Interior 1F/peach_bowser_portrait.gdshader",
	]
	for path in shader_paths:
		var shader := load(path) as Shader
		var shader_material := ShaderMaterial.new()
		shader_material.shader = shader
		var shader_mesh := MeshInstance3D.new()
		var shader_box := BoxMesh.new()
		shader_box.material = shader_material
		shader_mesh.mesh = shader_box
		add_child(shader_mesh)
		check(shader != null, "Custom shader loads for tri-point filtering: %s" % path)
	print("Tri-point filtering: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
