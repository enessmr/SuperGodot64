class_name CapSwitch3D
extends "res://assets/sm64_object.gd"
## capswitch.inc.c: activate on standing; camera.c saves after the Yes response.
signal pressed
@export_enum("Wing:0", "Metal:1", "Vanish:2") var kind := 0
@export var show_dialog := true
var state := 1
var timer := 0
var top: MeshInstance3D
var visual: Node3D
var height_scale := 0.5
var handler: LibSM64SurfaceObjectsHandler
var _dialog_pending := false

func _ready() -> void:
	super._ready()
	visual = preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Cap Switch/Cap Switch/Switch.dae").instantiate()
	visual.scale = Vector3.ONE * 0.5
	visual.position.y = 0.71
	add_child(visual)
	for mesh in visual.find_children("*", "MeshInstance3D", true, false):
		# The import contains every geo-switch branch at the same position.
		mesh.visible = not str(mesh.name).ends_with("shade") and (str(mesh.name).begins_with("Mesh0") or str(mesh.name).begins_with("Mesh%d_" % (kind + 1)))
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			if material:
				material = material.duplicate()
				material.vertex_color_use_as_albedo = true
				material.roughness = 1.0
				if str(mesh.name) == "Mesh0":
					material.albedo_texture = load("res://assets/cap_switch_head.png")
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					material.texture_repeat = false
					material.grow = true
					material.grow_amount = 0.003
				mesh.set_surface_override_material(surface, material)
	top = MeshInstance3D.new()
	var collision := BoxMesh.new()
	collision.size = Vector3(2.915, 1.765, 2.535)
	top.mesh = collision
	top.visible = false
	top.position.y = 0.71 + 0.8825
	add_child(top)
	top.add_to_group("libsm64_surface_objects")
	var base_visual := preload("res://models/Nintendo 64 - Super Mario 64 - Map Objects - Cap Switch/Cap Switch/Base.dae").instantiate()
	base_visual.scale = Vector3.ONE * 0.5
	add_child(base_visual)
	for mesh in base_visual.find_children("*", "MeshInstance3D", true, false):
		var material := StandardMaterial3D.new()
		material.albedo_texture = load("res://assets/cap_switch_base.png")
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
	if SaveManager.cap_enabled(kind):
		state = 3
		height_scale = 0.1
		_update_scale()
	history.add_visual(visual)

func press() -> bool:
	if state != 1 or not SaveManager.unlock_cap(kind):
		return false
	state = 2
	timer = 0
	sound(LibSM64.SOUND_GENERAL_ACTIVATE_CAP_SWITCH)
	pressed.emit()
	return true

func _tick() -> void:
	if state == 1:
		var point := mario_position() - global_position
		if absf(point.x) <= 1.4575 and absf(point.z) <= 1.2675 and absf(point.y - top.position.y - 0.8825 * top.scale.y) < 0.15 and mario.velocity.y <= 0.0:
			press()
	elif state == 2:
		if timer < 5:
			height_scale = lerpf(0.5, 0.1, float(timer) / 4.0)
			_update_scale()
		else:
			state = 3
			_dialog_pending = show_dialog
		timer += 1
	elif state == 3 and _dialog_pending and preload("res://assets/sm64_dialog.gd").mario_ready_to_speak(mario):
		var dialog := preload("res://assets/sm64_dialog.gd").new()
		add_child(dialog)
		if dialog.show_dialog(mario, 10 + kind, {"response": true}):
			_dialog_pending = false
			dialog.response_chosen.connect(func(response: int):
				if response == 1:
					SaveManager.commit_pending_save()
			)
		else:
			dialog.queue_free()

func _update_scale() -> void:
	visual.scale.y = height_scale
	top.scale.y = height_scale / 0.5
	top.position.y = 0.71 + 0.8825 * top.scale.y
