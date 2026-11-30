extends CanvasLayer

@export var anim: AnimationPlayer
@export var power_meter: Control
@export_range(0.1, 2.0, 0.05) var power_meter_scale := 0.5
@export_range(0.25, 4.0, 0.05) var hud_scale := 1.0
@export var show_coin_counter := true

@export var _mario: LibSM64Mario = null:
	set(value):
		if is_instance_valid(_mario) and _mario != value:
			for binding in [["health_wedges_changed", _on_health_changed], ["lives_changed", _render_lives], ["coins_changed", _render_coins], ["stars_changed", _render_stars], ["stars_loaded", _render_stars]]:
				if _mario.is_connected(binding[0], binding[1]):
					_mario.disconnect(binding[0], binding[1])
		_mario = value
		_displayed_health = -1
		if is_node_ready():
			_find_mario()

const SM64_TICK := 1.0 / 30.0
const HUD_REFERENCE_HEIGHT := 648.0
const HUD_UNIT := HUD_REFERENCE_HEIGHT / 240.0
const HUD_GLYPH_SIZE := 16.0 * HUD_UNIT
const CAMERA_GLYPH_SIZE := 16.0 * HUD_REFERENCE_HEIGHT / 240.0
const CAMERA_ARROW_SIZE := 8.0 * HUD_REFERENCE_HEIGHT / 240.0
const EMPHASIZED_Y := 166.0
const NATIVE_VISIBLE_Y := 200.0

const HIDDEN := 0
const EMPHASIZED := 1
const DEEMPHASIZING := 2
const VISIBLE := 3
const HIDING := 4

var _state := HIDDEN
var _power_meter_y := EMPHASIZED_Y
var _previous_meter_y := EMPHASIZED_Y
var _visible_ticks := 0
var _stored_health := 8
var _meter_accumulator := 0.0
var _displayed_health := -1
var _race_timer: Render96HudText
var _race_timer_frames := 0
var _race_timer_accumulator := 0.0
var _race_timer_running := false
var _hud_general: Control
var _camera_icon: TextureRect
var _camera_mode_icon: TextureRect
var _camera_arrow: TextureRect
var _last_hud_viewport_size := Vector2.ZERO
var _last_hud_scale := -1.0
var _stacked_counters := false
var _glyph_alpha_rects: Dictionary = {}

const CAMERA_TEXTURE := preload("res://assets/textures/segment2/segment2.07B50.rgba16.png")
const LAKITU_TEXTURE := preload("res://assets/textures/segment2/segment2.07D50.rgba16.png")
const FIXED_TEXTURE := preload("res://assets/textures/segment2/segment2.07F50.rgba16.png")
const MARIO_TEXTURE := preload("res://assets/textures/segment2/mario_normal.rgba32.png")
const LUIGI_TEXTURE := preload("res://assets/textures/segment2/luigi_normal.rgba32.png")
const UP_TEXTURE := preload("res://assets/textures/segment2/segment2.08150.rgba16.png")
const DOWN_TEXTURE := preload("res://assets/textures/segment2/segment2.081D0.rgba16.png")

func _ready() -> void:
	_configure_power_meter_layout()
	_hud_general = get_node("HUD_general") as Control
	_configure_hud_scale()
	_race_timer = Render96HudText.new()
	_race_timer.name = "RaceTimer"
	_race_timer.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_race_timer.anchor_left = 1.0
	_race_timer.anchor_right = 1.0
	_race_timer.offset_left = -250.0
	_race_timer.offset_top = 42.0
	_race_timer.offset_right = -20.0
	_race_timer.offset_bottom = 78.0
	_race_timer.visible = false
	_hud_general.add_child(_race_timer)
	_create_camera_status()
	_find_mario()
	if is_instance_valid(power_meter):
		power_meter.hide()
	get_viewport().size_changed.connect(_configure_hud_scale)


func _configure_hud_scale() -> void:
	if not is_instance_valid(_hud_general):
		return
	# Keep anchored children in an inverse sized layout so the Control glyphs
	# scale while right aligned HUD items stay at the viewport edge.
	var viewport_size := get_viewport().get_visible_rect().size
	if not is_finite(viewport_size.x) or not is_finite(viewport_size.y) \
			or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	if viewport_size == _last_hud_viewport_size and is_equal_approx(hud_scale, _last_hud_scale):
		return
	_last_hud_viewport_size = viewport_size
	_last_hud_scale = hud_scale
	var scale_factor := _viewport_hud_scale(viewport_size)
	_hud_general.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_hud_general.size = viewport_size / scale_factor
	_hud_general.position = Vector2.ZERO
	_hud_general.scale = Vector2.ONE * scale_factor
	_layout_counter_groups(_hud_general.size.x)


func _viewport_hud_scale(viewport_size: Vector2) -> float:
	# Keep a single counter row legible even in portrait windows.
	return maxf(minf(viewport_size.y / HUD_REFERENCE_HEIGHT * hud_scale, viewport_size.x / 240.0), 0.01)


func _glyph_bounds(group: Control, visible_only := false) -> Rect2:
	var bounds := Rect2()
	var first := true
	for glyph in group.get_children():
		if glyph is TextureRect and (glyph.visible or not visible_only):
			var visible_rect := _glyph_visible_rect(glyph)
			bounds = visible_rect if first else bounds.merge(visible_rect)
			first = false
	return bounds


func _glyph_alpha_rect(texture: Texture2D) -> Rect2:
	if texture == null:
		return Rect2(0, 0, 1, 1)
	var id := texture.get_instance_id()
	if not _glyph_alpha_rects.has(id):
		var image := texture.get_image()
		var used := image.get_used_rect() if image != null else Rect2i()
		_glyph_alpha_rects[id] = Rect2(used) if used.has_area() else Rect2(Vector2.ZERO, texture.get_size())
	return _glyph_alpha_rects[id]


func _glyph_visible_rect(glyph: TextureRect) -> Rect2:
	if glyph.texture == null:
		return glyph.get_rect()
	var used := _glyph_alpha_rect(glyph.texture)
	var ratio := glyph.size / glyph.texture.get_size()
	return Rect2(glyph.position + used.position * ratio, used.size * ratio)


func _place_hud_glyph(group: Control, name: String, native_x: float) -> void:
	var glyph := group.get_node(name) as TextureRect
	glyph.size = Vector2.ONE * HUD_GLYPH_SIZE
	# Texture files include uneven transparent margins. Align the visible art to
	# the native HUD slots, while retaining each glyph's original proportions.
	_set_glyph_visual_position(glyph, Vector2(native_x, 15.0) * HUD_UNIT)


func _set_glyph_visual_position(glyph: TextureRect, visual_position: Vector2) -> void:
	var used := _glyph_alpha_rect(glyph.texture)
	glyph.position = visual_position - used.position * glyph.size / glyph.texture.get_size()


func _groups_touch(first: Control, second: Control) -> bool:
	for first_glyph in first.get_children():
		if not first_glyph is TextureRect or not first_glyph.visible:
			continue
		var first_rect := _glyph_visible_rect(first_glyph)
		first_rect.position += first.position
		for second_glyph in second.get_children():
			if not second_glyph is TextureRect or not second_glyph.visible:
				continue
			var second_rect := _glyph_visible_rect(second_glyph)
			second_rect.position += second.position
			if first_rect.grow(0.01).intersects(second_rect):
				return true
	return false


func _layout_counter_groups(logical_width: float) -> void:
	var lives := _hud_general.get_node("Lives") as Control
	var coins := _hud_general.get_node("Coins") as Control
	var stars := _hud_general.get_node("Stars") as Control
	coins.visible = show_coin_counter
	for group in [lives, coins, stars]:
		group.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		group.size = Vector2(40, 40)
		group.position = Vector2.ZERO
	# Render96ex hud.c: glyphs are 16 pixels wide and print_text advances
	# digits by 12 pixels. Keep the native coordinates until rows collide.
	_place_hud_glyph(lives, "Mario", 22)
	_place_hud_glyph(lives, "XM", 38)
	var negative := is_instance_valid(_mario) and _mario.lives < 0
	_place_hud_glyph(lives, "Counter4", 54 if negative else 90)
	for i in 3:
		_place_hud_glyph(lives, "Counter%d" % (i + 1), 54 + i * 12 + (12 if negative else 0))
	_place_hud_glyph(coins, "Coin", 168)
	_place_hud_glyph(coins, "XC", 184)
	for i in 3:
		_place_hud_glyph(coins, "Counter%dC" % (i + 1), 198 + i * 12)
	var star_x := logical_width / HUD_UNIT - 78.0
	_place_hud_glyph(stars, "Star", star_x)
	_place_hud_glyph(stars, "XS", star_x + 16)
	var stars_over_99 := is_instance_valid(_mario) and _mario.stars_collected >= 100
	for i in 3:
		_place_hud_glyph(stars, "Counter%dS" % (i + 1), star_x + (16 if stars_over_99 else 30) + i * 12)
	# On narrower viewports, keep all visible coin glyphs on screen before
	# testing whether they touch the lives or star glyphs.
	coins.position.x = minf(0.0, logical_width - 4.0 * HUD_UNIT - _glyph_bounds(coins, true).end.x)
	var placed: Array[Control] = [lives]
	var row_height := 24.0 * HUD_UNIT
	for group in [coins, stars]:
		if not group.visible:
			continue
		while true:
			var touching := false
			for previous in placed:
				if _groups_touch(group, previous):
					touching = true
					break
			if not touching:
				break
			group.position.y += row_height
		placed.append(group)
	_stacked_counters = coins.position.y > 0.0 or stars.position.y > 0.0


func _camera_texture(texture: Texture2D, position: Vector2, size: Vector2) -> TextureRect:
	var glyph := TextureRect.new()
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_SCALE
	glyph.texture = texture
	glyph.size = size
	_set_glyph_visual_position(glyph, position)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return glyph


func _create_camera_status() -> void:
	var status := Control.new()
	status.name = "CameraStatus"
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_general.add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	var native_offset := Vector2(-54.0, -(240.0 - 205.0)) * HUD_REFERENCE_HEIGHT / 240.0
	status.offset_left = native_offset.x
	status.offset_right = native_offset.x
	status.offset_top = native_offset.y
	status.offset_bottom = native_offset.y
	_camera_icon = _camera_texture(CAMERA_TEXTURE, Vector2.ZERO, Vector2.ONE * CAMERA_GLYPH_SIZE)
	_camera_icon.name = "Camera"
	status.add_child(_camera_icon)
	_camera_mode_icon = _camera_texture(LAKITU_TEXTURE, Vector2(CAMERA_GLYPH_SIZE, 0), Vector2.ONE * CAMERA_GLYPH_SIZE)
	_camera_mode_icon.name = "Mode"
	status.add_child(_camera_mode_icon)
	_camera_arrow = _camera_texture(UP_TEXTURE, Vector2(4, -8) * HUD_REFERENCE_HEIGHT / 240.0, Vector2.ONE * CAMERA_ARROW_SIZE)
	_camera_arrow.name = "Arrow"
	status.add_child(_camera_arrow)
	_camera_arrow.hide()
	status.hide()


func _configure_power_meter_layout() -> void:
	if not is_instance_valid(power_meter):
		return
	# Keep all textures local to the same meter origin. Serialized editor
	# offsets must not be multiplied into off-screen positions at runtime.
	power_meter.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	power_meter.size = Vector2.ZERO
	var left := power_meter.get_node("TextureRect") as TextureRect
	var right := power_meter.get_node("TextureRect2") as TextureRect
	var segments := power_meter.get_node("Control") as Control
	for control in [left, right, segments]:
		control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		control.scale = Vector2.ONE
	left.position = Vector2(-32, -32)
	left.size = Vector2(32, 64)
	right.position = Vector2(-1, -32)
	right.size = Vector2(32, 64)
	segments.position = Vector2(-1, 0)
	segments.size = Vector2.ZERO
	for segment in segments.get_children():
		if segment is TextureRect:
			segment.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			segment.scale = Vector2.ONE
			segment.position = Vector2(-16, -16)
			segment.size = Vector2(32, 32)


func _find_mario() -> void:
	if not is_instance_valid(_mario):
		var mario := get_parent().get_node_or_null("LibSM64Mario") as LibSM64Mario
		if mario == null:
			mario = get_tree().get_first_node_in_group("libsm64_mario") as LibSM64Mario
		if mario == null:
			return
		_mario = mario
	for binding in [["health_wedges_changed", _on_health_changed], ["lives_changed", _render_lives], ["coins_changed", _render_coins], ["stars_changed", _render_stars], ["stars_loaded", _render_stars], ["icon_changed", _render_icons]]:
		if not _mario.is_connected(binding[0], binding[1]):
			_mario.connect(binding[0], binding[1])
	_update_health_bar()
	_render_lives()
	_render_coins()
	_render_stars()
	_render_icons()


func _on_health_changed(_health_wedges: int) -> void:
	_update_health_bar()


func _update_health_bar() -> void:
	if not is_instance_valid(_mario):
		return

	var health: int = clamp(_mario.health_wedges, 0, 8)
	if _displayed_health >= 0 and health > _displayed_health:
		_play_health_recovery_sound()
	_displayed_health = health

	%bar_full.visible = health == 8
	%bar_7.visible = health == 7
	%bar_6.visible = health == 6
	%bar_5.visible = health == 5
	%bar_4.visible = health == 4
	%bar_3.visible = health == 3
	%bar_2.visible = health == 2
	%bar_1.visible = health == 1

	if health <= 0:
		%bar_full.visible = false
		%bar_7.visible = false
		%bar_6.visible = false
		%bar_5.visible = false
		%bar_4.visible = false
		%bar_3.visible = false
		%bar_2.visible = false
		%bar_1.visible = false

func _play_health_recovery_sound() -> void:
	LibSM64.play_sound_global(LibSM64.SOUND_MENU_POWER_METER)


func _process(delta: float) -> void:
	_configure_hud_scale()
	if not is_instance_valid(_mario):
		_find_mario()
		return
	_update_camera_status()
	_update_power_meter_animation(delta)
	if _race_timer_running and _mario.play_mode == LibSM64Mario.PlayMode.NORMAL:
		_race_timer_accumulator += delta
		while _race_timer_accumulator >= SM64_TICK and _race_timer_frames < 17999:
			_race_timer_accumulator -= SM64_TICK
			_race_timer_frames += 1
		_render_race_timer()


func _update_camera_status() -> void:
	var status := _camera_icon.get_parent() as Control
	var rig := _mario.camera
	if not is_instance_valid(rig) or not rig.has_method("get_hud_camera_status"):
		status.hide()
		return
	var flags: int = rig.get_hud_camera_status()
	status.visible = flags != 0
	if flags == 0:
		return
	if flags & 4:
		_camera_mode_icon.texture = FIXED_TEXTURE
	elif flags & 1:
		_camera_mode_icon.texture = LUIGI_TEXTURE if _mario.use_luigi_visual else MARIO_TEXTURE
	else:
		_camera_mode_icon.texture = LAKITU_TEXTURE
	_camera_arrow.visible = (flags & (8 | 16)) != 0
	_camera_arrow.texture = DOWN_TEXTURE if flags & 8 else UP_TEXTURE
	_set_glyph_visual_position(_camera_mode_icon, Vector2(CAMERA_GLYPH_SIZE, 0))
	_set_glyph_visual_position(_camera_arrow, Vector2(4, 16 if flags & 8 else -8) * HUD_UNIT)


func start_race_timer() -> void:
	_race_timer_frames = 0
	_race_timer_accumulator = 0.0
	_race_timer_running = true
	_race_timer.visible = true
	_render_race_timer()


func stop_race_timer() -> void:
	_race_timer_running = false


func _render_race_timer() -> void:
	_race_timer.text = "TIME  %d'%02d\"%d" % [
		_race_timer_frames / 1800,
		(_race_timer_frames / 30) % 60,
		(_race_timer_frames % 30) / 3,
	]


func _step_power_meter(health: int, swimming: bool) -> void:
	_previous_meter_y = _power_meter_y
	# hud.c: handle_power_meter_actions is skipped while the meter hides.
	if _state != HIDING:
		if health < 8 and _stored_health == 8 and _state == HIDDEN:
			_state = EMPHASIZED
			_power_meter_y = EMPHASIZED_Y
			_previous_meter_y = EMPHASIZED_Y
			_visible_ticks = 0
		if health == 8 and _stored_health == 7:
			_visible_ticks = 0
		if health == 8 and _visible_ticks > 45:
			_state = HIDING
		# Additional damage keeps the emphasis timer at the latest loss.
		if health < _stored_health and _state == EMPHASIZED:
			_visible_ticks = 0
		_stored_health = health
		if swimming:
			if _state == HIDDEN or _state == EMPHASIZED:
				_state = DEEMPHASIZING
				_power_meter_y = EMPHASIZED_Y
				_previous_meter_y = EMPHASIZED_Y
			_visible_ticks = 0
	if _state == HIDDEN:
		return
	match _state:
		EMPHASIZED:
			if _visible_ticks == 45:
				_state = DEEMPHASIZING
		DEEMPHASIZING:
			var speed := 5.0
			if _power_meter_y > 180:
				speed = 3.0
			if _power_meter_y > 190:
				speed = 2.0
			if _power_meter_y > 195:
				speed = 1.0
			_power_meter_y += speed
			if _power_meter_y > NATIVE_VISIBLE_Y:
				_power_meter_y = NATIVE_VISIBLE_Y
				_state = VISIBLE
		HIDING:
			_power_meter_y += 20.0
			if _power_meter_y > 300:
				_state = HIDDEN
				_visible_ticks = 0
	_visible_ticks += 1


func _update_power_meter_animation(delta: float) -> void:
	if not is_instance_valid(power_meter):
		return
	_meter_accumulator += maxf(delta, 0.0)
	while _meter_accumulator + 0.0000001 >= SM64_TICK:
		_meter_accumulator = maxf(0.0, _meter_accumulator - SM64_TICK)
		_step_power_meter(clampi(_mario.health_wedges, 0, 8), (int(_mario.action) & LibSM64.ACT_FLAG_SWIMMING) != 0)
	power_meter.visible = _state != HIDDEN
	var y := lerpf(_previous_meter_y, _power_meter_y, clampf(_meter_accumulator / SM64_TICK, 0, 1))
	# SM64 HUD Y increases upward; Godot screen Y increases downward.
	var viewport_size := power_meter.get_viewport_rect().size
	var meter_scale := HUD_REFERENCE_HEIGHT / 240.0 * _viewport_hud_scale(viewport_size)
	power_meter.scale = Vector2.ONE * meter_scale * power_meter_scale
	var meter_y := (240.0 - y) * viewport_size.y / 240.0
	if _stacked_counters:
		var counter_bottom := 0.0
		for name in ["Lives", "Coins", "Stars"]:
			var group := _hud_general.get_node(name) as Control
			if not group.visible:
				continue
			counter_bottom = maxf(counter_bottom, group.position.y + _glyph_bounds(group, true).end.y)
		meter_y = maxf(meter_y, (counter_bottom + 12.0) * _hud_general.scale.y + 32.0 * power_meter.scale.y)
	power_meter.position = Vector2(viewport_size.x * 0.5, meter_y)


const DIGIT_TEXTURES = [
	preload("res://assets/textures/segment2/segment2.00000.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00200.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00400.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00600.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00800.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00A00.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00C00.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.00E00.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.01000.rgba16.png"),
	preload("res://assets/textures/segment2/segment2.01200.rgba16.png"),
]

const MINUS_TEXTURE := preload("res://assets/textures/segment2/segment2.02C00.rgba16.png")
const MARIO_CAPLESS_TEXTURE := preload("res://assets/textures/segment2/mario_capless.rgba32.png")
const LUIGI_CAPLESS_TEXTURE := preload("res://assets/textures/segment2/luigi_capless.rgba32.png")

func _render_lives() -> void:
	if not is_instance_valid(_mario):
		return

	var lives: int = _mario.lives
	var negative: bool = lives < 0
	var value: int = abs(lives)

	# LibSM64 normally won't produce huge values, but keep the HUD
	# within the three numeric character slots.
	value = min(value, 999)

	var ones: int = value % 10
	var tens: int = (value / 10) % 10
	var hundreds: int = (value / 100) % 10

	# Ones digit
	%Counter1.texture = DIGIT_TEXTURES[ones]
	%Counter1.show()

	# Tens digit
	if value >= 10:
		%Counter2.texture = DIGIT_TEXTURES[tens]
		%Counter2.show()
	else:
		%Counter2.hide()

	# Hundreds digit
	if value >= 100:
		%Counter3.texture = DIGIT_TEXTURES[hundreds]
		%Counter3.show()
	else:
		%Counter3.hide()

	# Minus sign
	if negative:
		%Counter4.texture = MINUS_TEXTURE
		%Counter4.show()
	else:
		%Counter4.hide()
	_layout_counter_groups(_hud_general.size.x)

func _render_coins() -> void:
	if not show_coin_counter or not is_instance_valid(_mario):
		return

	var coins: int = _mario.coin_count
	var value: int = clamp(coins, 0, 999)

	var ones: int = value % 10
	var tens: int = (value / 10) % 10
	var hundreds: int = (value / 100) % 10

	# Coin icon
	%Coin.show()

	# X
	%XC.show()

	# Ones digit
	if value <= 10:
		%Counter1C.texture = DIGIT_TEXTURES[ones]
		%Counter1C.show()

	# Tens digit
	if value >= 10:
		%Counter1C.texture = DIGIT_TEXTURES[tens]
		%Counter1C.show()
		%Counter2C.texture = DIGIT_TEXTURES[ones]
		%Counter2C.show()
	else:
		%Counter2C.hide()

	# Hundreds digit
	if value >= 100:
		%Counter1C.texture = DIGIT_TEXTURES[hundreds]
		%Counter1C.show()
		%Counter2C.texture = DIGIT_TEXTURES[tens]
		%Counter2C.show()
		%Counter3C.texture = DIGIT_TEXTURES[ones]
		%Counter3C.show()
	else:
		%Counter3C.hide()
	_layout_counter_groups(_hud_general.size.x)

func _render_stars() -> void:
	if not is_instance_valid(_mario):
		return

	var stars: int = clamp(_mario.stars_collected, 0, 999)

	var ones: int = stars % 10
	var tens: int = (stars / 10) % 10
	var hundreds: int = (stars / 100) % 10

	%Star.show()

	# SM64 hides the X once the count reaches 100.
	if stars < 100:
		%XS.show()
	else:
		%XS.hide()

	# Digits occupy the HUD slots from left to right.
	var first_digit := ones
	if stars >= 100:
		first_digit = hundreds
	elif stars >= 10:
		first_digit = tens
	%Counter1S.texture = DIGIT_TEXTURES[first_digit]
	%Counter1S.show()

	# Tens for three digits, ones for two digits.
	if stars >= 10:
		%Counter2S.texture = DIGIT_TEXTURES[tens if stars >= 100 else ones]
		%Counter2S.show()
	else:
		%Counter2S.hide()

	# Ones digit for three digits.
	if stars >= 100:
		%Counter3S.texture = DIGIT_TEXTURES[ones]
		%Counter3S.show()
	else:
		%Counter3S.hide()
	_layout_counter_groups(_hud_general.size.x)

func _render_icons() -> void:
	if _mario.use_luigi_visual == false:
		if SaveManager.no_hat():
			%Mario.texture = MARIO_CAPLESS_TEXTURE
		elif not SaveManager.no_hat():
			%Mario.texture = MARIO_TEXTURE
	elif _mario.use_luigi_visual == true:
		if SaveManager.no_hat():
			%Mario.texture = LUIGI_CAPLESS_TEXTURE
		elif not SaveManager.no_hat():
			%Mario.texture = LUIGI_TEXTURE
