extends Control
## Draws the compact four-row SM64EX-style controls list.

var manager

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	if is_instance_valid(manager):
		manager.draw_settings(self)
