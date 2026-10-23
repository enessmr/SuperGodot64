extends Node3D


func _ready() -> void:
	refresh_save_visual()

func refresh_save_visual() -> void:
	var slot := name.trim_prefix("ButtonFile").to_lower()

	if not SaveManager.is_valid_slot(slot):
		push_error("Invalid file select node name: " + name)
		return


	var data: Variant = SaveManager.load_file(slot)

	if data == null:
		data = SaveManager.empty_record()

	if data is Dictionary and data.get("empty", false):
		print(name, ": Empty")
		%Mesh1_NoFile.show()
		%Mesh1.hide()
	else:
		print(name, ": Loaded ", data)
		%Mesh1_NoFile.hide()
		%Mesh1.show()

# Use the imported meshes' world bounds so model scales and flipped axes
# cannot leave the clickable region in a different place than the file.
func create_selection_area(layer: int) -> void:
	var slot := name.trim_prefix("ButtonFile").to_lower()
	if not SaveManager.is_valid_slot(slot):
		return
	var bounds := AABB()
	var found := false
	for node in find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or not node.is_visible_in_tree():
			continue
		var mesh_bounds: AABB = node.global_transform * node.mesh.get_aabb()
		bounds = bounds.merge(mesh_bounds) if found else mesh_bounds
		found = true
	if not found:
		return
	var area := Area3D.new()
	area.name = "FileInteraction"
	area.top_level = true
	area.collision_layer = layer
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("save_slot", slot)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(bounds.size.x, 0.1), maxf(bounds.size.y, 0.1), maxf(bounds.size.z, 0.2))
	shape.shape = box
	area.add_child(shape)
	add_child(area)
	area.global_position = bounds.get_center()
