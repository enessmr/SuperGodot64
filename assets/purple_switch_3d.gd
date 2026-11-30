class_name PurpleSwitch3D
extends Node3D
## Cap-switch geometry and press motion for the Purple Coin unlock.

signal pressed

const PURPLE := Color(0.58, 0.25, 0.9)
const TOP_HALF_HEIGHT := 0.8825
const STEP := 1.0 / 30.0

var state := 1
var timer := 0
var visual: Node3D
var top: MeshInstance3D
var height_scale := 0.5
var mario: Node3D
var _accumulator := 0.0

func _ready() -> void:
	visual = preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Cap Switch/Cap Switch/Switch.dae").instantiate()
	visual.scale = Vector3.ONE * 0.5
	visual.position.y = 0.71
	add_child(visual)
	for mesh in visual.find_children("*", "MeshInstance3D", true, false):
		mesh.visible = not str(mesh.name).ends_with("shade") and (str(mesh.name) == "Mesh0" or str(mesh.name).begins_with("Mesh1_"))
		if not mesh.visible:
			continue
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var material := source.duplicate() as StandardMaterial3D
			material.vertex_color_use_as_albedo = false
			material.albedo_color = PURPLE
			material.roughness = 1.0
			if str(mesh.name) == "Mesh0":
				material.albedo_texture = preload("res://assets/cap_switch_head.png")
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				material.texture_repeat = false
			else:
				material.albedo_texture = null
			mesh.set_surface_override_material(surface, material)

	top = MeshInstance3D.new()
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(2.915, 1.765, 2.535)
	top.mesh = top_mesh
	top.visible = false
	top.position.y = 0.71 + TOP_HALF_HEIGHT
	add_child(top)
	top.add_to_group("libsm64_surface_objects")

	var base_visual := preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Cap Switch/Cap Switch/Base.dae").instantiate()
	base_visual.scale = Vector3.ONE * 0.5
	add_child(base_visual)
	for mesh in base_visual.find_children("*", "MeshInstance3D", true, false):
		var material := StandardMaterial3D.new()
		material.albedo_texture = preload("res://assets/cap_switch_base.png")
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		material.roughness = 1.0
		mesh.material_override = material

	var base_collision := MeshInstance3D.new()
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(2.915, 0.725, 2.535)
	base_collision.mesh = base_mesh
	base_collision.position.y = 0.3625
	base_collision.visible = false
	add_child(base_collision)
	base_collision.add_to_group("libsm64_surface_objects")

	var save_manager := get_node_or_null("/root/SaveManager")
	state = 3 if save_manager != null and save_manager.purple_switch_enabled() else 1
	height_scale = 0.1 if state == 3 else 0.5
	_update_scale()

func _physics_process(delta: float) -> void:
	var stage := get_tree().current_scene
	if not is_instance_valid(mario) and stage != null:
		mario = stage.find_child("LibSM64Mario", true, false) as Node3D
	if not is_instance_valid(mario) or mario.get("id") < 0:
		return
	_accumulator += delta
	while _accumulator >= STEP:
		_accumulator -= STEP
		_tick()

func _tick() -> void:
	if state == 1:
		var point := mario.global_position - global_position
		var top_y := top.position.y + TOP_HALF_HEIGHT * top.scale.y
		if absf(point.x) <= 1.4575 and absf(point.z) <= 1.2675 and absf(point.y - top_y) < 0.18 and (mario.get("velocity") as Vector3).y <= 0.0:
			var stage := get_tree().current_scene
			if stage != null and stage.has_method("press_purple_switch"):
				stage.press_purple_switch(self)
				state = 2
				timer = 0
				pressed.emit()
	elif state == 2:
		if timer < 5:
			height_scale = lerpf(0.5, 0.1, float(timer) / 4.0)
			_update_scale()
		else:
			state = 3
			var stage := get_tree().current_scene
			if stage != null and stage.has_method("purple_switch_ready_for_dialog"):
				stage.purple_switch_ready_for_dialog()
		timer += 1

func _update_scale() -> void:
	visual.scale.y = height_scale
	top.scale.y = height_scale / 0.5
	top.position.y = 0.71 + TOP_HALF_HEIGHT * top.scale.y
