extends Node3D
class_name YoshiEgg
## A solid egg that hatches when Mario lands on it from above.

@export var yoshi_scene: PackedScene = preload("res://assets/yoshi.tscn")
const EGG_HATCH_SFX: AudioStream = preload("res://assets/audio/rideable_yoshi/egg_hatch.mp3")
# Scale poses measured from the eight unused egg frames, in frame 0..7 order.
# Frame 1 matches the unscaled mesh; the other poses preserve its grounded base.
const IDLE_SCALES := [
	Vector3(1.20, 1.00, 1.20),
	Vector3(1.00, 1.00, 1.00),
	Vector3(1.07, 0.97, 1.07),
	Vector3(1.13, 0.92, 1.13),
	Vector3(1.15, 0.89, 1.15),
	Vector3(1.17, 0.84, 1.17),
	Vector3(1.20, 0.81, 1.20),
	Vector3(1.21, 0.81, 1.21),
]
const IDLE_FRAME_DURATION := 1.0 / 30.0
const HATCH_RESET_DURATION := 2.0 / 30.0
const HATCH_CRACK_DURATION := 1.0 / 30.0

var hatched := false
var hatching := false
var _mario: LibSM64Mario
var _handler: LibSM64SurfaceObjectsHandler
@onready var _collision_mesh: MeshInstance3D = $EggCollision
@onready var _visual: Node3D = $EggVisual
@onready var _whole_shell: MeshInstance3D = $EggVisual/Shell
@onready var _cracked_shell: MeshInstance3D = $EggVisual/CrackedShell
@onready var _shell_interior: MeshInstance3D = $EggVisual/ShellInterior
var _idle_time := 0.0

func _ready() -> void:
	_update_idle_scale()
	_bind.call_deferred()

func _process(delta: float) -> void:
	if hatching or hatched:
		return
	_idle_time += delta
	_update_idle_scale()

func _update_idle_scale() -> void:
	# The uploaded images were 7..0; the original animation runs 0..7.
	var frame_position := fposmod(_idle_time / IDLE_FRAME_DURATION, 8.0)
	var frame_index := int(floor(frame_position))
	var next_index := (frame_index + 1) % 8
	var blend := frame_position - float(frame_index)
	_visual.scale = IDLE_SCALES[frame_index].lerp(IDLE_SCALES[next_index], blend)

func _bind() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	_mario = scene.find_child("LibSM64Mario", true, false) as LibSM64Mario
	_handler = scene.find_child("LibSM64SurfaceObjectsHandler", true, false) as LibSM64SurfaceObjectsHandler
	# Castle startup loads grouped surfaces itself. Eggs spawned later need registration.
	if is_instance_valid(_handler) and LibSM64Global.mario_texture != null:
		_handler.load_surface_object(_collision_mesh)

func _physics_process(_delta: float) -> void:
	if hatching or hatched or yoshi_scene == null:
		return
	if not is_instance_valid(_mario):
		_bind()
	if not is_instance_valid(_mario) or _mario.id < 0:
		return
	var current: LibSM64MarioState = _mario._mario_interpolator.mario_state_current
	var previous: LibSM64MarioState = _mario._mario_interpolator.mario_state_previous
	if current == null or previous == null:
		return
	var current_feet: Vector3 = current.position + _mario.collision_position_offset
	if is_stomp(previous.position + _mario.collision_position_offset, current_feet, previous.velocity.y, current.velocity.y):
		_bounce_mario(current_feet)
		_hatch()

func is_stomp(previous_feet: Vector3, current_feet: Vector3, previous_vertical_speed: float, current_vertical_speed: float) -> bool:
	var bounds := global_transform * _collision_mesh.mesh.get_aabb()
	var center := bounds.get_center()
	var horizontal_radius := maxf(bounds.size.x, bounds.size.z) * 0.5 + 0.18
	var horizontal_distance := Vector2(current_feet.x - center.x, current_feet.z - center.z).length()
	return horizontal_distance <= horizontal_radius \
		and previous_feet.y > current_feet.y + 0.02 \
		and (previous_vertical_speed < -0.1 or current_vertical_speed < -0.1) \
		and previous_feet.y >= bounds.position.y + bounds.size.y * 0.65 \
		and current_feet.y >= bounds.position.y + bounds.size.y * 0.55 \
		and current_feet.y <= bounds.end.y + 0.25

func _bounce_mario(feet: Vector3) -> void:
	# INTERACT_BREAKABLE uses bounce_off_object(..., 30) for a hit from above.
	var top := (global_transform * _collision_mesh.mesh.get_aabb()).end.y
	feet.y = top
	_mario.teleport(feet - _mario.collision_position_offset)
	_mario.action = LibSM64.ACT_FREEFALL
	_mario.flags = (int(_mario.flags) & ~LibSM64.MARIO_UNKNOWN_08) as LibSM64.MarioFlags
	var bounce := _mario.velocity
	bounce.y = 30.0 / (LibSM64.scale_factor * LibSM64.tick_delta_time)
	_mario.velocity = bounce
	LibSM64.play_sound(LibSM64.SOUND_ACTION_BOUNCE_OFF_OBJECT, global_position)

func _hatch() -> void:
	if hatching or hatched:
		return
	hatching = true
	# Freeze the current idle pose and return to the egg's normal local scale.
	# The egg node keeps its scene scale (0.7 for the castle egg).
	var tween := create_tween()
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_visual, "scale", Vector3.ONE, HATCH_RESET_DURATION)
	tween.tween_callback(_show_cracked_shell)
	tween.tween_interval(HATCH_CRACK_DURATION)
	tween.tween_callback(_finish_hatch)

func _show_cracked_shell() -> void:
	_whole_shell.visible = false
	_cracked_shell.visible = true
	_shell_interior.visible = true

func _finish_hatch() -> void:
	if hatched:
		return
	hatched = true
	YoshiModAudio.play_at(self, EGG_HATCH_SFX, 6.0)
	# The mod calls spawn_mist_particles() when Yoshi is created.
	SM64ParticleSystem.ensure_for_node(self).emit_object_mist(global_position)
	var yoshi := yoshi_scene.instantiate() as Node3D
	if yoshi == null:
		return
	yoshi.position = (get_parent() as Node3D).to_local(global_position)
	if yoshi is Yoshi3D:
		yoshi.hatch_mount_delay = 1.0
	get_parent().add_child(yoshi)
	if yoshi is Yoshi3D:
		yoshi.current_hp = yoshi.max_hp
	queue_free()
