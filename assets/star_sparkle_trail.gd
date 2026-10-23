extends SM64ParticleSystem
## bhvCelebrationStarSparkle; uses the same GDScript behavior engine as Mario.
## The celebration controller supplies ticks, including native frame advance.
var _mario: LibSM64Mario

func _ready() -> void:
	register_as_world_system = false
	mario = _mario
	super._ready()

func emit_at(at: Vector3) -> void:
	emit_celebration_sparkle(at)

func advance_tick() -> void:
	tick(0, Vector3.ZERO, 0)
