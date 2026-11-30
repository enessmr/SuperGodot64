extends "res://assets/sm64_object.gd"
## bhvCastleFlagWaving: native mesh, random initial phase, 30 Hz animation.
@export var native_units := false
var actor: Node3D
var frame := 0.0
var previous_frame := 0.0

func _ready() -> void:
	super._ready()
	if act_enabled:
		process_mode = Node.PROCESS_MODE_ALWAYS
	actor = preload("res://assets/new_game_intro/native_actor.gd").new()
	actor.asset_folder = "res://assets/castle_flag/"
	add_child(actor)
	actor.load_actor("castle_flag")
	# The castle course stores coordinates in original SM64 units.
	if native_units:
		actor.scale *= 100.0
	frame = float(int(SM64RNG.random_float() * 28.0))
	previous_frame = frame
	actor.pose_between(frame, frame, 1.0)
	add_to_group("castle_flags")

func _tick() -> void:
	previous_frame = frame
	if is_instance_valid(mario) and mario.play_mode == LibSM64Mario.PlayMode.PAUSED:
		return
	frame = fposmod(frame + 1.0, float(actor.data.frames))

func _process(_delta: float) -> void:
	if is_instance_valid(actor):
		actor.pose_between(previous_frame, frame, History.fraction(accumulator, interpolate))
