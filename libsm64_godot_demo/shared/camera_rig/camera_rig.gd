extends Node3D

# ============================================================
# INTRO CONSTANTS
# ============================================================
const SM64_TO_GODOT: float = 0.01
const TARGET_FPS: float = 30.0
const FRAME_TIME: float = 1.0 / TARGET_FPS

const INTRO_FLY_TO_PIPE_END: int = 820
const INTRO_PIPE_TO_DIALOG_END: int = 270

const INTRO_START_TO_PIPE_POSITION: Array[Vector3] = [
	Vector3(2122, 8762, 9114), Vector3(2122, 8762, 9114), Vector3(2122, 7916, 9114),
	Vector3(2122, 7916, 9114), Vector3(957, 5166, 8613), Vector3(589, 4338, 7727),
	Vector3(690, 3366, 6267), Vector3(-1600, 2151, 4955), Vector3(-1557, 232, 1283),
	Vector3(-6962, -295, 2729), Vector3(-6979, 131, 3246), Vector3(-6360, -283, 4044),
	Vector3(-5695, -334, 5264), Vector3(-5568, -319, 7933), Vector3(-3848, -200, 6278),
	Vector3(-965, -263, 6092), Vector3(1607, 2465, 6329), Vector3(2824, 180, 3548),
	Vector3(1236, 136, 945), Vector3(448, 136, 564), Vector3(448, 136, 564),
	Vector3(448, 136, 564), Vector3(448, 136, 564), Vector3(448, 136, 564)
]

const INTRO_START_TO_PIPE_FOCUS: Array[Vector3] = [
	Vector3(1753, 29800, 8999), Vector3(1753, 29800, 8999), Vector3(1753, 8580, 8999),
	Vector3(1753, 8580, 8999), Vector3(520, 5400, 8674), Vector3(122, 4437, 7875),
	Vector3(316, 3333, 6538), Vector3(-1526, 2189, 5448), Vector3(-1517, 452, 1731),
	Vector3(-6659, -181, 3109), Vector3(-6649, 183, 3618), Vector3(-6009, -214, 4395),
	Vector3(-5258, -175, 5449), Vector3(-5158, -266, 7651), Vector3(-3351, -192, 6222),
	Vector3(-483, -137, 6060), Vector3(1833, 2211, 5962), Vector3(3022, 207, 3090),
	Vector3(1250, 197, 449), Vector3(248, 191, 227), Vector3(48, 191, 227),
	Vector3(48, 191, 227), Vector3(48, 191, 227), Vector3(48, 191, 227)
]

const INTRO_START_TO_PIPE_FOCUS_SPEED: Array[float] = [
	50.0, 50.0, 50.0, 100.0, 50.0, 50.0, 50.0, 36.0, 50.0, 50.0,
	17.0, 20.0, 50.0, 36.0, 26.0, 25.0, 100.0, 26.0, 20.0, 50.0,
	0.0, 0.0, 0.0, 50.0 
]

const INTRO_PIPE_TO_DIALOG_POSITION: Array[Vector3] = [
	Vector3(-785, 625, 4527), Vector3(-785, 625, 4527), Vector3(-1286, 644, 4376),
	Vector3(-1286, 623, 4387), Vector3(-1286, 388, 3963), Vector3(-1286, 358, 4093),
	Vector3(-1386, 354, 4159), Vector3(-1477, 306, 4223), Vector3(-1540, 299, 4378),
	Vector3(-1473, 316, 4574), Vector3(-1328, 485, 5017), Vector3(-1328, 485, 5017),
	Vector3(-1328, 485, 5017), Vector3(-1328, 485, 5017), Vector3(-1328, 485, 5017)
]

const INTRO_PIPE_TO_DIALOG_FOCUS: Array[Vector3] = [
	Vector3(-1248, 450, 4596), Vector3(-1258, 485, 4606), Vector3(-1379, 344, 4769),
	Vector3(-1335, 366, 4815), Vector3(-1315, 370, 4450), Vector3(-1322, 333, 4591),
	Vector3(-1185, 329, 4616), Vector3(-1059, 380, 4487), Vector3(-1086, 421, 4206),
	Vector3(-1321, 346, 4098), Vector3(-1328, 385, 4354), Vector3(-1328, 385, 4354),
	Vector3(-1328, 385, 4354), Vector3(-1328, 385, 4354), Vector3(-1328, 385, 4354)
]

const INTRO_PIPE_TO_DIALOG_FOCUS_SPEED: Array[float] = [
	20.0, 59.0, 59.0, 20.0, 23.0, 40.0, 25.0, 21.0, 14.0, 21.0,
	0.0, 0.0, 0.0, 0.0, 20.0
]

# Native SM64 camera.c owns all movement, modes, collisions and C-button timing.
@export_group("Native SM64 Camera")
## SM64 level number. Zero uses the native general-purpose controller for custom levels.
@export var native_level := 0
@export_range(1, 4) var native_area := 1
@export_enum("Radial:1", "Behind Mario:3", "Close:4", "Fixed:13", "Eight Directions:14", "Free Roam:16", "Spiral Stairs:17") var native_mode := 16
@export var area_center := Vector3.ZERO
## Seed Lakitu once from the scene rig and child camera, relative to Mario's spawn.
@export var use_scene_start_view := true
@export var is_y_inverted := false
@export var sensitivity_mouse := Vector2(0.1, 0.1)
@export_range(0.0, 0.9) var deadzone := 0.25

@export_group("Camera Actions", "camera_actions_")
@export var camera_actions_left := &"libsm64_camera_actions_left"
@export var camera_actions_right := &"libsm64_camera_actions_right"
@export var camera_actions_up := &"libsm64_camera_actions_up"
@export var camera_actions_down := &"libsm64_camera_actions_down"
@export var camera_actions_r := &"libsm64_camera_actions_r"

@export_group("Debug Freecam")
## Debug builds only. F7 switches drivers. WASD moves, Q/E descends/ascends.
## Hold right mouse to look, Shift to boost, Ctrl to slow down.
@export var debug_freecam_enabled := true
@export_enum("SM64", "Freecam") var debug_camera_driver: int:
	get:
		return 1 if (_freecam_active if is_node_ready() else _freecam_requested) else 0
	set(value):
		if is_node_ready():
			set_freecam_active(value == 1)
		else:
			_freecam_requested = value == 1
@export_range(0.1, 200.0) var freecam_speed := 12.0
@export_range(1.0, 20.0) var freecam_boost := 4.0
@export_range(0.01, 1.0) var freecam_mouse_sensitivity := 0.15

const FREECAM_KEYS := {
	&"debug_freecam_toggle": KEY_F7,
	&"debug_freecam_forward": KEY_W, &"debug_freecam_back": KEY_S,
	&"debug_freecam_left": KEY_A, &"debug_freecam_right": KEY_D,
	&"debug_freecam_up": KEY_E, &"debug_freecam_down": KEY_Q,
	&"debug_freecam_boost": KEY_SHIFT, &"debug_freecam_slow": KEY_CTRL,
}
signal freecam_changed(active: bool)
var _freecam_active := false
var _freecam_requested := false
var _freecam_view := Transform3D.IDENTITY
var _freecam_return_transform := Transform3D.IDENTITY
var _freecam_return_fov := 45.0
var _freecam_return_mouse := Input.MOUSE_MODE_VISIBLE
var _freecam_looking := false
var _freecam_pitch := 0.0
var _freecam_yaw := 0.0

const BUTTON_A := 0x8000
const BUTTON_B := 0x4000
const BUTTON_Z := 0x2000
const BUTTON_R := 0x0010
const C_UP := 0x0008
const C_DOWN := 0x0004
const C_LEFT := 0x0002
const C_RIGHT := 0x0001
const C_UP_MODE := 0x2000

enum CameraMode { LAKITU, MARIO }
var camera_mode: CameraMode = CameraMode.LAKITU
var first_person := false
signal camera_mode_changed(mode: CameraMode)
signal first_person_changed(active: bool)
static var preferred_r_mode := 1

signal lock
signal unlock

@onready var player := get_parent() as LibSM64Mario
@onready var camera: Camera3D = find_child("Camera3D", true, false)
var _locked := false
var _native_id := -1
var _last_buttons := 0
var _queued_buttons := 0
var _mouse_look := Vector2.ZERO
var _previous_view: Dictionary = {}
var _current_view: Dictionary = {}
var _last_player_position := Vector3.ZERO
var _scene_start_view := Transform3D.IDENTITY
var _scene_start_pending := true

# The existing authored introduction remains a cutscene owned by the rig.
var _intro_playing := false
var _intro_external := false
var _intro_stage := 0
var _intro_frame := 0
var _intro_timer := 0.0
var _spline_segment := 0
var _spline_progress := 0.1
var _current_position := Vector3.ZERO
var _current_focus := Vector3.ZERO
var _mario_start_position := Vector3.ZERO

func _ready() -> void:
	process_priority = 10
	# Native camera poses already receive a render-time interpolation pass.
	PhysicsInterpolationSetting.apply_to(self, false)
	if OS.is_debug_build():
		for action in FREECAM_KEYS:
			if not InputMap.has_action(action):
				InputMap.add_action(action)
				var key := InputEventKey.new()
				key.physical_keycode = FREECAM_KEYS[action]
				InputMap.action_add_event(action, key)
	if is_instance_valid(camera):
		var relative := global_transform.affine_inverse() * camera.global_transform
		_scene_start_view = transform * relative
	if is_instance_valid(player):
		player.simulation_tick_completed.connect(_on_mario_tick)
	if _freecam_requested:
		set_freecam_active(true)

func _camera_button_actions() -> Dictionary:
	return {camera_actions_up: C_UP, camera_actions_down: C_DOWN, camera_actions_left: C_LEFT, camera_actions_right: C_RIGHT, camera_actions_r: BUTTON_R}

func _buttons_down() -> int:
	var buttons := 0
	var mappings := _camera_button_actions()
	mappings[player.mario_inputs_button_a] = BUTTON_A
	mappings[player.mario_inputs_button_b] = BUTTON_B
	mappings[player.mario_inputs_button_z] = BUTTON_Z
	for action in mappings:
		if action == LuigiUnlock.R_ACTION:
			continue
		if InputMap.has_action(action) and Input.is_action_pressed(action):
			buttons |= mappings[action]
	return buttons

func _initialize_native() -> bool:
	if not is_instance_valid(player) or player.id < 0:
		return false
	if not LibSM64.camera_init(player.id, native_level, native_area, native_mode, area_center):
		return false
	if LibSM64.has_method("camera_set_r_mode"):
		LibSM64.call("camera_set_r_mode", preferred_r_mode)
	_native_id = player.id
	_last_player_position = player.global_position
	_last_buttons = 0
	if _scene_start_pending and use_scene_start_view:
		var eye := player.global_position + _scene_start_view.origin
		var focus := eye - _scene_start_view.basis.z.normalized() * maxf(_scene_start_view.origin.length(), 1.0)
		_current_view = LibSM64.camera_set_initial_view(_native_id, eye, focus)
	else:
		_current_view = LibSM64.camera_tick(_native_id, 0, 0, Vector2.ZERO)
	if _current_view.is_empty():
		_current_view = LibSM64.camera_tick(_native_id, 0, 0, Vector2.ZERO)
	_scene_start_pending = false
	_previous_view = _current_view.duplicate()
	return not _current_view.is_empty()

func _on_mario_tick() -> void:
	LuigiUnlock._sync_chord()
	if not is_processing() or _locked or _intro_playing or _freecam_active or LuigiUnlock.input_blocked():
		return
	if _native_id != player.id:
		if not _initialize_native():
			return
	var pose := player._mario_interpolator.mario_state_current
	if pose != null and pose.position.distance_to(_last_player_position) > 20.0:
		_reset_native()
		_initialize_native()
	if pose != null:
		_last_player_position = pose.position
	var down := _buttons_down()
	var pressed := (down & ~_last_buttons) | _queued_buttons | (BUTTON_R if LuigiUnlock.take_camera_tap() else 0)
	_last_buttons = down
	down |= _queued_buttons
	_queued_buttons = 0
	var movement := Input.get_vector(player.mario_inputs_stick_left, player.mario_inputs_stick_right, player.mario_inputs_stick_up, player.mario_inputs_stick_down, deadzone)
	# Native N64 controller coordinates: +X right, +Y up.
	var stick := Vector2(movement.x, -movement.y)
	if first_person:
		stick += Vector2(_mouse_look.x, -_mouse_look.y) * sensitivity_mouse * 0.1
		if is_y_inverted:
			stick.y = -stick.y
	_mouse_look = Vector2.ZERO
	_previous_view = _current_view
	_current_view = LibSM64.camera_tick(_native_id, down, pressed, stick.limit_length())
	_sync_native_modes()

func _sync_native_modes() -> void:
	if _current_view.is_empty():
		return
	var new_mode: CameraMode = CameraMode.MARIO if int(_current_view.angle) == 1 else CameraMode.LAKITU
	if new_mode != camera_mode:
		camera_mode = new_mode
		camera_mode_changed.emit(camera_mode)
	var looking := (int(_current_view.movement_flags) & C_UP_MODE) != 0
	if looking != first_person:
		first_person = looking
		first_person_changed.emit(first_person)

func get_hud_camera_status() -> int:
	# sm64 camera.c:update_camera_hud_status: mode plus optional C-button glyph.
	if _current_view.is_empty():
		return 0
	var status := 4 if _intro_playing or _locked else (1 if camera_mode == CameraMode.MARIO else 2)
	var movement_flags := int(_current_view.get("movement_flags", 0))
	if movement_flags & 0x0002: # CAM_MOVE_ZOOMED_OUT
		status |= 8
	if movement_flags & C_UP_MODE:
		status |= 16
	return status

func _process(delta: float) -> void:
	if _freecam_active:
		if not debug_freecam_enabled:
			set_freecam_active(false)
		else:
			_process_freecam(delta)
			return
	if not is_instance_valid(player) or not is_instance_valid(camera):
		return
	if _intro_playing:
		if _intro_external:
			return
		_process_intro(delta)
		return
	if _locked:
		return
	if player.play_mode == LibSM64Mario.PlayMode.PAUSED:
		return
	if _native_id != player.id and not _initialize_native():
		return
	if _current_view.is_empty():
		return
	# Interpolate only the original 30 Hz poses, using Mario's render fraction.
	var alpha := player._calculate_lerp_t() if player.interpolate else 1.0
	var previous := _previous_view if not _previous_view.is_empty() else _current_view
	var eye: Vector3 = previous.position.lerp(_current_view.position, alpha)
	var focus: Vector3 = previous.focus.lerp(_current_view.focus, alpha)
	_apply_view(eye, focus, lerp_angle(float(previous.roll), float(_current_view.roll), alpha))
	camera.fov = float(_current_view.fov)

func _apply_view(eye: Vector3, focus: Vector3, roll := 0.0) -> void:
	if eye.distance_squared_to(focus) < 0.000001:
		return
	var up := Vector3.UP
	if absf((focus - eye).normalized().dot(up)) > 0.999999:
		up = Vector3.FORWARD
	var basis := Basis.looking_at(focus - eye, up)
	basis = basis.rotated((focus - eye).normalized(), roll)
	var relative := global_transform.affine_inverse() * camera.global_transform
	global_transform = Transform3D(basis, eye) * relative.affine_inverse()

func _unhandled_input(event: InputEvent) -> void:
	if _handle_freecam_input(event):
		get_viewport().set_input_as_handled()
		return
	if _locked or _intro_playing or LuigiUnlock.input_blocked() or not is_instance_valid(player) or player.play_mode != LibSM64Mario.PlayMode.NORMAL:
		return
	if event.is_echo():
		return
	var mappings := _camera_button_actions()
	for action in mappings:
		if action == LuigiUnlock.R_ACTION:
			continue
		if InputMap.has_action(action) and event.is_action_pressed(action):
			_queued_buttons |= mappings[action]
	if event is InputEventMouseMotion and first_person and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_look += event.relative

func is_freecam_active() -> bool:
	return _freecam_active

func set_freecam_active(active: bool) -> bool:
	if active == _freecam_active:
		return true
	if active:
		if not OS.is_debug_build() or not debug_freecam_enabled or _locked or _intro_playing or not is_instance_valid(camera):
			return false
		if is_instance_valid(player) and player.play_mode != LibSM64Mario.PlayMode.NORMAL:
			return false
		_freecam_return_transform = global_transform
		_freecam_return_fov = camera.fov
		_freecam_view = camera.global_transform.orthonormalized()
		var angles := _freecam_view.basis.get_euler()
		_freecam_pitch = angles.x
		_freecam_yaw = angles.y
		_freecam_return_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_freecam_looking = false
		Input.mouse_mode = _freecam_return_mouse
		global_transform = _freecam_return_transform
		if is_instance_valid(camera):
			camera.fov = _freecam_return_fov
		# Discard taps from freecam; held keys must be released before becoming C-button taps.
		if is_instance_valid(player):
			_last_buttons = _buttons_down()
	_freecam_active = active
	_queued_buttons = 0
	_mouse_look = Vector2.ZERO
	freecam_changed.emit(active)
	return true

func _handle_freecam_input(event: InputEvent) -> bool:
	if not OS.is_debug_build() or not debug_freecam_enabled or get_tree().paused:
		return false
	if event.is_action_pressed(&"debug_freecam_toggle") and not event.is_echo():
		return set_freecam_active(not _freecam_active)
	if not _freecam_active:
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_freecam_looking = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _freecam_looking:
		_freecam_yaw -= deg_to_rad(event.relative.x * freecam_mouse_sensitivity)
		_freecam_pitch = clampf(_freecam_pitch - deg_to_rad(event.relative.y * freecam_mouse_sensitivity), deg_to_rad(-89.0), deg_to_rad(89.0))
		_freecam_view.basis = Basis.from_euler(Vector3(_freecam_pitch, _freecam_yaw, 0.0))
	return true

func _process_freecam(delta: float) -> void:
	if not is_instance_valid(camera) or get_tree().paused:
		return
	if DisplayServer.get_name() != "headless" and not get_window().has_focus():
		if _freecam_looking:
			_freecam_looking = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	var movement := Input.get_vector(&"debug_freecam_left", &"debug_freecam_right", &"debug_freecam_forward", &"debug_freecam_back")
	var direction := _freecam_view.basis * Vector3(movement.x, 0.0, movement.y)
	direction += Vector3.UP * Input.get_axis(&"debug_freecam_down", &"debug_freecam_up")
	var speed := freecam_speed
	if Input.is_action_pressed(&"debug_freecam_boost"):
		speed *= freecam_boost
	if Input.is_action_pressed(&"debug_freecam_slow"):
		speed *= 0.25
	_freecam_view.origin += direction.limit_length() * speed * delta
	_apply_view(_freecam_view.origin, _freecam_view.origin - _freecam_view.basis.z)

func toggle_camera_mode() -> void:
	if not _locked and not _intro_playing and not _freecam_active:
		_queued_buttons |= BUTTON_R

func enter_first_person() -> bool:
	if _freecam_active or _locked or _intro_playing or not is_instance_valid(player) or (player.action & LibSM64.ACT_FLAG_ALLOW_FIRST_PERSON) == 0:
		return false
	_queued_buttons |= C_UP
	return true

func exit_first_person() -> void:
	if first_person:
		_queued_buttons |= C_DOWN

func _reset_native() -> void:
	if _native_id >= 0:
		LibSM64.camera_disable(_native_id)
	_native_id = -1
	_current_view = {}
	_previous_view = {}
	_queued_buttons = 0
	_mouse_look = Vector2.ZERO
	if first_person:
		first_person = false
		first_person_changed.emit(false)

func set_locked(value: bool) -> void:
	if value and _freecam_active:
		set_freecam_active(false)
	if _locked == value:
		return
	_locked = value
	_reset_native()
	if _locked:
		lock.emit()
	else:
		unlock.emit()

func resume_from_object_cutscene(eye: Vector3, focus: Vector3) -> void:
	set_locked(false)
	if not _initialize_native(): return
	_current_view = LibSM64.camera_set_initial_view(_native_id,eye,focus)
	_previous_view = _current_view.duplicate()
	_apply_view(eye,focus)

func unlock_rig() -> void:
	set_locked(false)

func _exit_tree() -> void:
	set_freecam_active(false)
	_reset_native()

func play_lakitu_intro() -> void:
	_scene_start_pending = false
	_intro_playing = true
	set_locked(true)
	_intro_timer = 0.0
	_intro_stage = 0
	_intro_frame = 0
	_spline_segment = 0
	_spline_progress = 0.1
	_mario_start_position = player.global_position if is_instance_valid(player) else Vector3.ZERO
	_rebuild_spline_for_current_frame()
	_apply_current_frame()
	global_position = _current_position
	_set_camera_focus(_current_focus)

# Preserve the cutscene endpoint in every native camera history buffer. A
# reset followed by ordinary camera_init would restore the spawn-facing view.
func finish_lakitu_intro(eye: Vector3, focus: Vector3) -> void:
	_intro_playing = false
	_intro_external = false
	_scene_start_pending = false
	_reset_native()
	_locked = false
	if _initialize_native():
		var seeded := LibSM64.camera_set_initial_view(player.id, eye, focus)
		if not seeded.is_empty():
			_current_view = seeded
			_previous_view = seeded.duplicate()
			_last_player_position = player.global_position
	_apply_view(eye, focus)
	unlock.emit()

func _process_intro(delta: float) -> void:
	_intro_timer += delta

	var prev_position := _current_position
	var prev_focus := _current_focus

	while _intro_timer >= FRAME_TIME:
		_intro_timer -= FRAME_TIME

		prev_position = _current_position
		prev_focus = _current_focus

		_update_intro_frame_forward()

		if not _intro_playing:
			_intro_timer = 0.0
			break

	if not _intro_playing:
		return
	var alpha: float = clampf(_intro_timer / FRAME_TIME, 0.0, 1.0)

	var interpolated_position := prev_position.lerp(_current_position, alpha)
	var interpolated_focus := prev_focus.lerp(_current_focus, alpha)

	var mario_offset := Vector3.ZERO
	if is_instance_valid(player):
		mario_offset = player.global_position - _mario_start_position

	global_position = interpolated_position + mario_offset
	_set_camera_focus(interpolated_focus + mario_offset)


func _update_intro_frame_forward() -> void:
	_intro_frame += 1

	if _intro_stage == 0:
		if _intro_frame >= INTRO_FLY_TO_PIPE_END:
			_intro_stage = 1
			_intro_frame = 0
			_spline_segment = 0
			_spline_progress = 0.1

			_apply_pipe_to_dialog_frame()
			return

		_advance_start_to_pipe_spline()
		_apply_start_to_pipe_frame()

	elif _intro_stage == 1:
		if _intro_frame >= INTRO_PIPE_TO_DIALOG_END:
			finish_lakitu_intro(camera.global_position, _current_focus)
			return

		_advance_pipe_to_dialog_spline()
		_apply_pipe_to_dialog_frame()


# ============================================================
# APPLY FRAME & SPLINE
# ============================================================

func _apply_current_frame() -> void:
	if _intro_stage == 0:
		_apply_start_to_pipe_frame()
	else:
		_apply_pipe_to_dialog_frame()


func _apply_start_to_pipe_frame() -> void:
	var position: Vector3 = _evaluate_spline(
		INTRO_START_TO_PIPE_POSITION, _spline_segment, _spline_progress
	)
	var focus: Vector3 = _evaluate_spline(
		INTRO_START_TO_PIPE_FOCUS, _spline_segment, _spline_progress
	)

	position.x = -position.x
	position.z = -position.z
	focus.x = -focus.x
	focus.z = -focus.z

	position += Vector3(-1328.0, 260.0, 4664.0)
	focus += Vector3(-1328.0, 260.0, 4664.0)

	_current_position = position * SM64_TO_GODOT
	var direction := focus - position
	var pitch := clampf(asin(direction.normalized().y), -0x3B00 * TAU / 65536.0, 0x3B00 * TAU / 65536.0)
	var yaw := atan2(direction.x, direction.z)
	focus = position + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * direction.length()
	_current_focus = focus * SM64_TO_GODOT


func _apply_pipe_to_dialog_frame() -> void:
	var position: Vector3 = _evaluate_spline(
		INTRO_PIPE_TO_DIALOG_POSITION, _spline_segment, _spline_progress
	)
	var focus: Vector3 = _evaluate_spline(
		INTRO_PIPE_TO_DIALOG_FOCUS, _spline_segment, _spline_progress
	)

	_current_position = position * SM64_TO_GODOT
	_current_focus = focus * SM64_TO_GODOT


func _evaluate_spline(points: Array[Vector3], segment: int, progress: float) -> Vector3:
	var max_segment: int = points.size() - 4
	if max_segment < 0:
		return Vector3.ZERO

	segment = clampi(segment, 0, max_segment)

	var p0: Vector3 = points[segment]
	var p1: Vector3 = points[segment + 1]
	var p2: Vector3 = points[segment + 2]
	var p3: Vector3 = points[segment + 3]

	var t: float = clampf(progress, 0.0, 1.0)
	var t2: float = t * t
	var t3: float = t2 * t

	var w0: float = pow(1.0 - t, 3) / 6.0
	var w1: float = t3 / 2.0 - t2 + 2.0 / 3.0
	var w2: float = -t3 / 2.0 + t2 / 2.0 + t / 2.0 + 1.0 / 6.0
	var w3: float = t3 / 6.0

	return (p0 * w0) + (p1 * w1) + (p2 * w2) + (p3 * w3)


func _rebuild_spline_for_current_frame() -> void:
	_spline_segment = 0
	_spline_progress = 0.1

	if _intro_stage == 0:
		for i in range(_intro_frame):
			_advance_start_to_pipe_spline()
	elif _intro_stage == 1:
		for i in range(_intro_frame):
			_advance_pipe_to_dialog_spline()


# camera.c move_point_along_spline interpolates the next two reciprocal speeds.
func _advance_intro_spline(speeds: Array[float]) -> void:
	if _spline_segment + 2 >= speeds.size():
		return
	var first := 1.0 / speeds[_spline_segment + 1] if speeds[_spline_segment + 1] != 0 else 0.0
	var second := 1.0 / speeds[_spline_segment + 2] if speeds[_spline_segment + 2] != 0 else 0.0
	_spline_progress += lerpf(first, second, _spline_progress)
	if _spline_progress >= 1.0:
		_spline_progress -= 1.0
		_spline_segment += 1

func _advance_start_to_pipe_spline() -> void:
	_advance_intro_spline(INTRO_START_TO_PIPE_FOCUS_SPEED)

func _advance_pipe_to_dialog_spline() -> void:
	_advance_intro_spline(INTRO_PIPE_TO_DIALOG_FOCUS_SPEED)


func _set_camera_focus(focus: Vector3) -> void:
	_apply_view(global_position, focus)

func set_r_mode(mode: int) -> void:
	preferred_r_mode = clampi(mode, 1, 2)
	if LibSM64.has_method("camera_set_r_mode"):
		LibSM64.call("camera_set_r_mode", preferred_r_mode)

func get_r_mode() -> int:
	return preferred_r_mode
