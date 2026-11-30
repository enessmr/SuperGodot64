extends Node3D
## Run with a renderer; -- --capture-prefix=/tmp/shadows writes comparison PNGs.
var failures := 0
var checks := 0
var light: DirectionalLight3D
var capture_prefix := ""
var actors: Array[Node3D] = []
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-prefix="): capture_prefix = arg.trim_prefix("--capture-prefix=")
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("66788a")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.1
	add_child(world)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 16
	camera.far = 40
	camera.position = Vector3(6,15,20)
	add_child(camera)
	camera.look_at(Vector3(6,0,3))
	camera.current = true
	light = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50,-30,0)
	light.shadow_enabled = true
	light.light_energy = 0.7
	light.directional_shadow_max_distance = 40
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	add_child(light)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(36,28)
	floor_mesh.mesh = plane
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_mesh.position = Vector3(6,-0.02,3)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.3,0.3,0.3)
	material.roughness = 1
	floor_mesh.material_override = material
	add_child(floor_mesh)
	var names := ["cannon_base","chain_chomp","king_bobomb","wooden_signpost"]
	for i in names.size():
		var actor = preload("res://assets/bob_objects/actor.gd").new()
		add_child(actor)
		actor.load_bob_actor(names[i])
		actor.position = Vector3(i*4,0,0)
		actors.append(actor)
		if not "--baseline" in OS.get_cmdline_user_args():
			for mesh in actor.meshes:
				check(mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,names[i]+" casts dynamic shadows")
	for i in 3:
		var object: Node3D
		if i == 0: object = preload("res://assets/goomba_3d.tscn").instantiate()
		elif i == 1: object = preload("res://assets/bob_omb_3d.tscn").instantiate()
		else: object = Coin3D.new()
		object.position = Vector3(2+i*4,1 if i == 2 else 0,6)
		add_child(object)
		object.set_process(false)
		object.set_physics_process(false)
		if object is Coin3D and not "--baseline" in OS.get_cmdline_user_args():
			check(not object.sprite.shaded and object.sprite.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"coin preserves its bright artwork and casts a cutout shadow")
	var yoshi := preload("res://models/yoshi3d.tscn").instantiate()
	yoshi.position = Vector3(18, 0, 6)
	add_child(yoshi)
	yoshi.set_process(false)
	yoshi.set_physics_process(false)
	if not "--baseline" in OS.get_cmdline_user_args():
		for mesh in yoshi.meshes:
			check(mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "yoshi casts dynamic shadows")
	if DisplayServer.get_name() == "headless":
		print("Directional shadows settings: %d checks, %d failures" % [checks,failures])
		get_tree().quit(1 if failures else 0)
		return
	light.shadow_enabled = false
	var without := await capture("without")
	light.shadow_enabled = true
	var with_shadows := await capture("with")
	light.rotation_degrees.y = 60
	var turned := await capture("turned")
	var shadow_pixels := 0
	var moved_pixels := 0
	for y in without.get_height():
		for x in without.get_width():
			var clear := without.get_pixel(x,y)
			var shadow := with_shadows.get_pixel(x,y)
			if clear.get_luminance() - shadow.get_luminance() > 0.08: shadow_pixels += 1
			if absf(shadow.get_luminance() - turned.get_pixel(x,y).get_luminance()) > 0.08: moved_pixels += 1
	check(shadow_pixels > 100,"directional light produces visible object shadows (%d pixels)" % shadow_pixels)
	check(moved_pixels > 100,"rotating directional light changes illumination/shadow placement (%d pixels)" % moved_pixels)
	print("Directional shadows render: %d checks, %d failures; %d shadow pixels, %d changed pixels" % [checks,failures,shadow_pixels,moved_pixels])
	get_tree().quit(1 if failures else 0)
func capture(suffix: String) -> Image:
	for i in 3: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image()
	if not capture_prefix.is_empty(): result.save_png(capture_prefix+"_"+suffix+".png")
	return result
