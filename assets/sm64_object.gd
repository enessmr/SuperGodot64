extends Node3D
## Common native 30 Hz clock; simulation roots stay out of render interpolation.
const STEP := 1.0 / 30.0
const History = preload("res://assets/sm64_visual_interpolator.gd")
@export var interpolate := true
@export_flags("Act 1", "Act 2", "Act 3", "Act 4", "Act 5", "Act 6") var active_acts := 63
var act_enabled := true
@export var mario: LibSM64Mario
var accumulator := 0.0
var history := History.new()

func _ready() -> void:
	PhysicsInterpolationSetting.apply_to(self, false)
	var act := int(CustomGlobals.selected_star_id) if CustomGlobals.selected_star_id != null else 1
	act_enabled = (active_acts & (1 << clampi(act - 1, 0, 5))) != 0
	if not act_enabled:
		hide()
		process_mode = Node.PROCESS_MODE_DISABLED

func _physics_process(delta: float) -> void:
	if not is_instance_valid(mario) and get_tree().current_scene:
		mario = get_tree().current_scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	if not is_instance_valid(mario) or mario.id < 0:
		return
	accumulator += delta
	while accumulator + 0.0000001 >= STEP and not is_queued_for_deletion():
		accumulator -= STEP
		history.begin_tick()
		_tick()
		history.end_tick()

func _tick() -> void:
	pass

func _process(_delta: float) -> void:
	history.render(History.fraction(accumulator, interpolate))

func mario_position() -> Vector3:
	if not is_instance_valid(mario):
		return Vector3(INF, INF, INF)
	var pose := mario._mario_interpolator.mario_state_current
	return pose.position + mario.collision_position_offset if pose else mario.global_position

func sound(id: int) -> void:
	if LibSM64Global.mario_texture != null:
		LibSM64.play_sound(id, global_position, 1.0, get_instance_id())
