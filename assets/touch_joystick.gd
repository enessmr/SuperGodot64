extends CanvasLayer

var base_rect
var knob_rect
var max_drag_distance = 40.0

func _ready():
	base_rect = get_node("base")
	knob_rect = get_node("knob")
	connect("gui_input", self, "_on_gui_input")

func _on_gui_input(event):
	if event is InputEventMouse and event.pressed:
		var pos = event.position - base_rect.global_position
		pos = pos.clamp_length(max_drag_distance, max_drag_distance)
		knob_rect.global_position = pos
		emit_signal("direction_changed", pos / max_drag_distance)
	elif event is InputEventScreenDrag:
		var delta = event.position - base_rect.global_position
		delta = delta.clamp_length(max_drag_distance, max_drag_distance)
		knob_rect.global_position = delta
		emit_signal("direction_changed", delta / max_drag_distance)
	elif event is InputEventScreenDragEnd:
		knob_rect.global_position = Vector2()
		emit_signal("direction_changed", Vector2())

signal direction_changed(direction: Vector2)