extends Node3D

## Select the original course's checkerboard elevator dimensions and travel.
## Custom leaves the individual platforms' authored settings intact.
enum Course { BOB, WF, VCUTM, CUSTOM }
@export var course: Course = Course.BOB
@export var interpolate := true

func _enter_tree() -> void:
	for name in ["Platform1", "Platform2"]:
		get_node(name).set("interpolate", interpolate)
	if course == Course.CUSTOM:
		return
	# checkerboard_platform.inc.c and each course's bhvCheckerboardElevatorGroup.
	var ticks := 75 if course == Course.VCUTM else (65 if course == Course.WF else 40)
	var offset := 235.0 if course == Course.VCUTM else 145.0
	var speed := 11.6 if course == Course.VCUTM else 7.0
	var size := Vector3(1.2, 2.0, 1.2) if course == Course.VCUTM else Vector3(0.7, 1.5, 0.7)
	var surface_scale := size / Vector3(0.7, 1.5, 0.7)
	for index in 2:
		var platform := get_node("Platform%d" % (index + 1)) as AnimatableBody3D
		platform.set("movement_ticks", ticks)
		platform.set("arc_speed", speed)
		platform.position = Vector3(0, index * ticks * 10.0, offset * (-1.0 if index == 0 else 1.0)) / LibSM64.scale_factor
		platform.get_node("Model").scale = size
		platform.get_node("CollisionShape3D").scale = size
		# The native surface mesh was authored at BOB's dimensions.
		var surface := platform.get_node("Surface") as MeshInstance3D
		surface.scale = surface_scale
		surface.position = Vector3(0.0035, 0.0075, 0.0035) * surface_scale

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, interpolate)
