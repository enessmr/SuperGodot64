extends Node3D

signal file_selected(slot: String)
const BUTTON_LAYER := 1 << 18
const CONFIRM_ACTION := &"libsm64_mario_inputs_button_a"
@export_file("*.tscn") var castle_scene := "res://assets/peach_castle.tscn"

var _libsm64_was_init := false
var _loading := false
var _pointed_area: Area3D
var _confirm_held := false
var _activation_ticks := 0
var mouse_collision: Area3D
var mouse_shape: CollisionShape3D
var _camera: Camera3D
var _pointer_position := Vector2.ZERO
var _picker: FileDialog
var _selected_button: Node3D
var _selection_origin := Transform3D.IDENTITY
var _selection_frame := 0
var _selection_accumulator := 0.0
var _selection_fading := false
var _selection_full_stretch := Vector3.ONE
var _selection_box_size := Vector3.ONE
var _selection_target := Vector3.ZERO
var _selection_completion: Callable
var _selection_reverse := false
var _file_click_consumed := false
var menus: Node

func _ready() -> void:
	CustomGlobals.TitleWindow = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_camera = $Camera3D
	_camera.current = true
	_pointer_position = get_viewport().get_mouse_position()
	_create_mouse_collision()
	for child in get_children():
		if child.has_method("create_selection_area"):
			child.create_selection_area(BUTTON_LAYER)
	if LibSM64Global.rom.is_empty() and SaveManager.has_cached_rom():
		LibSM64Global.load_rom_file(SaveManager.get_rom_path())
	if LibSM64Global.rom.is_empty():
		_picker = preload("res://libsm64_godot_demo/shared/rom_picker_dialog/rom_picker_dialog.tscn").instantiate()
		add_child(_picker)
		_picker.rom_loaded.connect(_start_audio)
		_picker.pick_rom()
	else:
		_start_audio()
	menus = preload("res://assets/file_select/file_select_menus.gd").new()
	menus.menu = self
	add_child(menus)
	# level_main_menu_entry_1 fades FROM white for sixteen ticks. Consume
	# the incoming reveal so the title's completed white cover cannot linger.
	CustomGlobals.pending_reveal.clear()
	CustomGlobals.transition.start("color", 16, Color.WHITE, true)

func _start_audio() -> void:
	if _libsm64_was_init:
		return
	_libsm64_was_init = LibSM64Global.init()
	if _libsm64_was_init:
		%LibSM64AudioStreamPlayer.play()
		LibSM64.play_music(LibSM64.SEQ_PLAYER_LEVEL, LibSM64.SEQ_MENU_FILE_SELECT)

func _create_mouse_collision() -> void:
	mouse_collision = Area3D.new()
	mouse_collision.name = "MouseCollision"
	mouse_collision.collision_layer = 0
	mouse_collision.collision_mask = BUTTON_LAYER
	mouse_collision.monitorable = false
	mouse_shape = CollisionShape3D.new()
	mouse_shape.name = "CollisionShape3D"
	var sphere := SphereShape3D.new()
	sphere.radius = 0.08
	mouse_shape.shape = sphere
	mouse_shape.disabled = true
	mouse_collision.add_child(mouse_shape)
	add_child(mouse_collision)
	mouse_collision.area_entered.connect(_on_mouse_area_entered)

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer_position = event.position
	if is_instance_valid(menus) and menus.handle_input(event):
		return
	if _loading or event.is_echo():
		return
	var mouse_confirm: bool = event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]
	if mouse_confirm or event.is_action(CONFIRM_ACTION) or event.is_action("libsm64_mario_inputs_button_b") or event.is_action("libsm64_menu_actions_start"):
		_confirm_held = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_action_pressed(CONFIRM_ACTION)
		if event.is_pressed():
			# Preserve short clicks even when press and release occur between ticks.
			_activation_ticks = 3
			_file_click_consumed = false

func _process(_delta: float) -> void:
	# Keep the cursor in full viewport coordinates, including widescreen margins.
	_pointer_position = get_viewport().get_mouse_position()

func _physics_process(_delta: float) -> void:
	if _loading:
		_selection_accumulator += _delta
		while _selection_accumulator >= LibSM64.tick_delta_time and _loading and not _selection_fading:
			_selection_accumulator -= LibSM64.tick_delta_time
			_tick_selection()
		return
	_move_mouse_collision(_pointer_position)
	var active := _confirm_held or _activation_ticks > 0
	mouse_shape.disabled = not active
	_activation_ticks = maxi(0, _activation_ticks - 1)
	# Also handles confirmation while already overlapping a file.
	if active:
		for area in mouse_collision.get_overlapping_areas():
			_on_mouse_area_entered(area)
			if _loading:
				break

func _move_mouse_collision(screen_position: Vector2) -> void:
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 200.0, BUTTON_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit: Dictionary = PhysicsSpaceQuery3D.intersect_ray(self, query)
	if hit.is_empty():
		_pointed_area = null
		mouse_collision.global_position = origin - direction * 2.0
	else:
		_pointed_area = hit.collider as Area3D
		mouse_collision.global_position = hit.position + direction * 0.04

func _on_mouse_area_entered(area: Area3D) -> void:
	if _loading or _file_click_consumed or mouse_shape.disabled or area != _pointed_area:
		return
	if area.has_meta("menu_action"):
		_file_click_consumed = true
		menus.navigate(str(area.get_meta("menu_action")))
	elif area.has_meta("save_slot"):
		_file_click_consumed = true
		var slot := str(area.get_meta("save_slot"))
		if not menus.activate_slot(slot):
			_select_file(slot)

func _select_file(slot: String) -> void:
	if _loading or not _libsm64_was_init:
		return
	if not SaveManager.select_file(slot):
		return
	CustomGlobals.start_game()
	CustomGlobals.new_game_intro = SaveManager.selected_new_game
	_loading = true
	mouse_shape.set_deferred("disabled", true)
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_STAR_SOUND)
	file_selected.emit(slot)
	begin_selection(get_node("ButtonFile" + slot.to_upper()), _enter_castle)

func begin_selection(button: Node3D, completion: Callable) -> void:
	_loading = true
	_activation_ticks = 0
	_file_click_consumed = true
	mouse_shape.set_deferred("disabled", true)
	_selection_frame = 0
	_selection_accumulator = 0.0
	_selection_fading = false
	_selection_reverse = false
	_selection_completion = completion
	_selected_button = button
	_selection_origin = button.transform
	var area := _selected_button.get_node("FileInteraction") as Area3D
	var bounds: BoxShape3D = area.get_child(0).shape
	_selection_box_size = bounds.size
	_update_selection_fit()
	if _libsm64_was_init:
		LibSM64.play_sound_global(LibSM64.SOUND_MENU_CAMERA_ZOOM_IN)

func _update_selection_fit() -> void:
	var window := get_viewport().get_visible_rect().size
	# Ask the camera for its actual visible dimensions instead of assuming
	# its `size` property always describes the vertical span.
	var span := _camera.project_position(window, 1.0) - _camera.project_position(Vector2.ZERO, 1.0)
	_selection_full_stretch = Vector3(absf(span.x) / _selection_box_size.x, absf(span.y) / _selection_box_size.y, 1.0)
	_selection_full_stretch.z = minf(_selection_full_stretch.x, _selection_full_stretch.y)
	var depth := maxf(1.0, _selection_box_size.z * _selection_full_stretch.z + _camera.near + 0.25)
	_selection_target = _camera.project_position(window * 0.5, depth)

func _selection_growth(ratio: float) -> Vector3:
	return Vector3(
		1.0 / lerpf(1.0, 1.0 / _selection_full_stretch.x, ratio),
		1.0 / lerpf(1.0, 1.0 / _selection_full_stretch.y, ratio),
		1.0 / lerpf(1.0, 1.0 / _selection_full_stretch.z, ratio)
	)

func _tick_selection() -> void:
	if not _loading or _selection_fading:
		return
	_update_selection_fit()
	_selection_frame += 1
	var ratio := minf(float(_selection_frame) / 16.0, 1.0)
	if _selection_reverse:
		ratio = 1.0 - ratio
	_selected_button.position = _selection_origin.origin.lerp(_selection_target, ratio)
	# Original Z advances linearly: perspective makes growth accelerate as
	# the tile approaches the screen, rather than scaling at a constant rate.
	var growth := _selection_growth(ratio)
	var pitch := minf(ratio, 1.0 - ratio) * PI * (-1.0 if _selection_reverse else 1.0)
	_selected_button.basis = _selection_origin.basis.scaled_local(growth) * Basis(Vector3.UP, ratio * PI) * Basis(Vector3.RIGHT, pitch)
	if _selection_frame == 16:
		_selection_fading = true
		_selection_completion.call()

func reverse_selection(completion: Callable) -> void:
	_loading = true
	_selection_reverse = true
	_selection_frame = 0
	_selection_accumulator = 0.0
	_selection_fading = false
	_selection_completion = completion

func finish_menu_selection(restore := true) -> void:
	if restore and is_instance_valid(_selected_button):
		_selected_button.transform = _selection_origin
	_loading = false
	_selection_fading = false
	_activation_ticks = 0
	_confirm_held = false

func _enter_castle() -> void:
	CustomGlobals.change_scene_with_transition(castle_scene, "color", 16, Color.WHITE, "star", 16, Color.WHITE)

func on_scene_warp_failed() -> void:
	finish_menu_selection()

func _exit_tree() -> void:
	if _libsm64_was_init:
		%LibSM64AudioStreamPlayer.stop()
		LibSM64.stop_background_music(LibSM64.SEQ_MENU_FILE_SELECT)
		LibSM64Global.terminate()
