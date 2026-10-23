extends Node

# The three NinePatchRect children must have their name set to "A", "B", "Start"
# (as defined in touch_buttons.tscn). The script listens to gui_input on each.

func _ready():
    # Grab the three child controls by name
    for child in get_children():
        if child is Control:
            child.gui_input.connect(_on_button_gui_input)

func _on_button_gui_input(event):
    if event is InputEventMouse and event.pressed:
        # Determine which button was pressed by looking at the node name
        var button_name = null
        for child in get_parent().get_children():
            if child.name in ["A", "B", "Start"]:
                # The event originates from the control that received the input
                if child == event.target:
                    button_name = child.name
                    break

        if button_name:
            emit_signal("button_pressed", button_name)

signal button_pressed(name: String)   # "A", "B", or "Start"