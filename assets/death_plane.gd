@icon("res://models/DeathPlane_ICON.svg")
class_name DeathPlane
extends DeathPlane3D

@export var secret_level_plane := false:
	set(value):
		secret_level_plane = value
		secret_course = value
# Retained for old scene serialization; detection now uses the mesh footprint.
@export var death_radius := 1.0
