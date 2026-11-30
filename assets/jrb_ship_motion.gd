extends Node3D

@export var surfaced := false
var _phase := 0.0

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, true)

func _physics_process(delta: float) -> void:
	if not surfaced:
		return
	_phase += delta * 30.0 * TAU * 0x100 / 65536.0
	# bhv_ship_part_3_loop rocks the surfaced hull by 0x400 angle units.
	rotation.x = sin(_phase) * TAU * 0x400 / 65536.0
	rotation.z = sin(_phase * 0.83) * TAU * 0x400 / 65536.0
