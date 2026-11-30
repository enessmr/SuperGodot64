extends Node3D

@export var start_cap := LibSM64.MarioFlags.MARIO_NORMAL_CAP

@onready var lib_sm_64_mario: LibSM64Mario = $LibSM64Mario

var _libsm64_was_init := false
var musik: int = 4
var _mesh11: MeshInstance3D


func _ready() -> void:
	_mesh11 = $Area1.find_child("Mesh11", true, false) as MeshInstance3D
	_enable_castle_vertex_colors()
	if not lib_sm_64_mario.stars_changed.is_connected(_update_mesh11_visibility):
		lib_sm_64_mario.stars_changed.connect(_update_mesh11_visibility)
	if not SaveManager.cap_switch_changed.is_connected(_update_mesh11_visibility):
		SaveManager.cap_switch_changed.connect(_update_mesh11_visibility)
	_update_mesh11_visibility()
	# DiscordRPC.app_id = 1544689931560026183
	# DiscordRPC.large_image = "game"
	# DiscordRPC.start_timestamp = int(Time.get_unix_time_from_system())
	# DiscordRPC.refresh()
	if %RomPickerDialog and not %RomPickerDialog.rom_loaded.is_connected(_on_rom_picker_dialog_rom_loaded):
		%RomPickerDialog.rom_loaded.connect(_on_rom_picker_dialog_rom_loaded)
	
	if LibSM64Global.rom.is_empty() and not SaveManager.has_cached_rom():
		%RomPickerDialog.pick_rom()
	else:
		if LibSM64Global.rom.is_empty():
			LibSM64Global.load_rom_file(SaveManager.get_rom_path())
		_init_libsm64() 


func _enable_castle_vertex_colors() -> void:
	var vertex_materials := {}
	var texture_alpha_modes := {}
	for node in $Area1.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		# Fast64 exports both lighting variants at identical coordinates.
		if mesh_node.name.ends_with("_dark"):
			mesh_node.hide()
			continue
		if mesh_node.mesh == null:
			continue
		if mesh_node.name.begins_with("Mesh9_"):
			# Keep the transparent sun circle clear of the opaque floor.
			mesh_node.position.y += 0.01
			mesh_node.sorting_offset = 0.01
		for surface in range(mesh_node.mesh.get_surface_count()):
			var material := mesh_node.get_active_material(surface) as BaseMaterial3D
			if material == null:
				continue
			var image_alpha := Image.ALPHA_NONE
			if material.albedo_texture != null:
				if texture_alpha_modes.has(material.albedo_texture):
					image_alpha = texture_alpha_modes[material.albedo_texture]
				else:
					var texture_image := material.albedo_texture.get_image()
					if texture_image != null:
						image_alpha = texture_image.detect_alpha()
					texture_alpha_modes[material.albedo_texture] = image_alpha
			var has_alpha := image_alpha != Image.ALPHA_NONE
			var is_ceiling := material.albedo_texture != null and material.albedo_texture.resource_path.get_file() == "tex_9008000.png"
			var is_circle := material.albedo_texture != null and material.albedo_texture.resource_path.get_file() == "tex_7000800.png"
			if material.vertex_color_use_as_albedo and not has_alpha and not is_ceiling and not is_circle:
				continue
			if not vertex_materials.has(material):
				var vertex_material := material.duplicate() as BaseMaterial3D
				vertex_material.vertex_color_use_as_albedo = true
				if image_alpha == Image.ALPHA_BLEND:
					vertex_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				elif image_alpha == Image.ALPHA_BIT:
					vertex_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					vertex_material.alpha_scissor_threshold = 0.5
				if is_ceiling:
					vertex_material.texture_repeat = false
				if is_circle:
					vertex_material.render_priority = 1
				vertex_materials[material] = vertex_material
			mesh_node.set_surface_override_material(surface, vertex_materials[material])

func _update_mesh11_visibility() -> void:
	if not is_instance_valid(_mesh11):
		return
	var stars := lib_sm_64_mario.stars_collected if is_instance_valid(lib_sm_64_mario) else int(SaveManager.active_save.get("stars", 0))
	_mesh11.visible = stars >= 1 and not SaveManager.cap_enabled(0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_toggle_mouse_lock()


func _toggle_mouse_lock() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_tree_exiting():
	if _libsm64_was_init:
		lib_sm_64_mario.delete()
		LibSM64Global.terminate()


func _init_libsm64() -> void:
	_libsm64_was_init = LibSM64Global.init()
	if not _libsm64_was_init:
		push_error("Failed to initialize LibSM64Global")
		return
	
	%LibSM64SurfaceObjectsHandler.load_all_surface_objects()
	%LibSM64StaticSurfacesHandler.load_static_surfaces()

	print("LibSM64: ROM size=", LibSM64Global.rom.size())
	print("LibSM64: mario_texture is null?", LibSM64Global.mario_texture == null)

	# create Mario
	lib_sm_64_mario.create()
	SaveManager.apply_to_mario(lib_sm_64_mario)
	print("LibSM64: Mario id=", lib_sm_64_mario.id, " action=", lib_sm_64_mario.action_name)
	if lib_sm_64_mario.id < 0:
		push_error("LibSM64: Mario failed to create (id < 0)")
	elif lib_sm_64_mario.action == LibSM64.ActionFlags.ACT_UNINITIALIZED:
		push_warning("LibSM64: Mario action uninitialized after create; waiting for first tick")

	%HUD._mario = lib_sm_64_mario

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	%LevelGlobals.music_index = musik
	if CustomGlobals.castle_welcome_pending:
		var welcome := preload("res://assets/castle_welcome.gd").new()
		add_child(welcome)
		welcome.completed.connect(%LevelGlobals.play_musik.bind(start_cap))
		welcome.configure(lib_sm_64_mario)
	else:
		%LevelGlobals.play_musik(start_cap)
	lib_sm_64_mario.set_starting_cap(start_cap)
	%LibSM64AudioStreamPlayer.play()
	$"Area1/Objects2/0xDD_Toad/toad".player = lib_sm_64_mario
	$"Area1/Objects2/0xDD_Toad2/toad".player = lib_sm_64_mario
	$"Area1/Objects2/0xDD_Toad3/toad".player = lib_sm_64_mario

	CustomGlobals.apply_course_exit(lib_sm_64_mario)


func _on_rom_picker_dialog_rom_loaded() -> void:
	_init_libsm64()
