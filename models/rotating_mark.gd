extends MeshInstance3D

func _process(delta: float) -> void:
	rotate_y(deg_to_rad(180.0) * delta)
