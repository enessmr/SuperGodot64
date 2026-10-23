extends Node3D

func _ready() -> void:
	_initialize.call_deferred()

func _initialize() -> void:
	var root := get_tree().root
	root.size = Vector2i(1600, 720)
	var menu := load("res://assets/file_select/file_select.tscn").instantiate() as Node3D
	root.add_child(menu)
	await get_tree().process_frame
	var menus: Node = menu.menus
	var transform: Transform2D = menus._canvas()
	var size := Vector2(root.get_visible_rect().size)
	var point := Vector2(160, 120)
	assert(menus._logical_size().is_equal_approx(size), "Overlay must cover the full expanded viewport")
	assert((transform * point).is_equal_approx(size * 0.5), "Designed menu center maps to the viewport center")
	var margin_point := Vector2(size.x - 10, size.y * 0.5)
	menu._pointer_position = margin_point
	menus.clamp_pointer()
	assert(menu._pointer_position.is_equal_approx(margin_point), "Clamp must preserve cursor in ultrawide margin")
	var logical_point: Vector2 = transform.affine_inverse() * menu._pointer_position
	assert(logical_point.x > 320, "Cursor outside 4:3 menu maps outside the designed hit region")
	print("Widescreen cursor assertions passed")
	get_tree().quit()
