extends CanvasLayer

@export var anim: AnimationPlayer
@export var power_meter: Control
@export_range(0.1, 2.0, 0.05) var power_meter_scale := 0.5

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

func _ready() -> void:
	_configure_power_meter_layout()
	_find_mario()
	if is_instance_valid(power_meter):
		power_meter.hide()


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
	for binding in [["health_wedges_changed", _on_health_changed], ["lives_changed", _render_lives], ["coins_changed", _render_coins], ["stars_changed", _render_stars], ["stars_loaded", _render_stars]]:
		if not _mario.is_connected(binding[0], binding[1]):
			_mario.connect(binding[0], binding[1])
	_update_health_bar()
	_render_lives()
	_render_coins()
	_render_stars()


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
	if not is_instance_valid(_mario):
		_find_mario()
		return
	_update_power_meter_animation(delta)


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
	var hud_scale := viewport_size.y / 240.0
	power_meter.scale = Vector2.ONE * hud_scale * power_meter_scale
	power_meter.position = Vector2(viewport_size.x * 0.5, (240.0 - y) * hud_scale)


const DIGIT_ANIMATIONS: Array[StringName] = [
	&"segment2.00000.rgba16",
	&"segment2.00200.rgba16",
	&"segment2.00400.rgba16",
	&"segment2.00600.rgba16",
	&"segment2.00800.rgba16",
	&"segment2.00A00.rgba16",
	&"segment2.00C00.rgba16",
	&"segment2.00E00.rgba16",
	&"segment2.01000.rgba16",
	&"segment2.01200.rgba16",
]

const MINUS_ANIMATION: StringName = &"segment2.02C00.rgba16"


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
	%Counter1.animation = DIGIT_ANIMATIONS[ones]
	%Counter1.frame = 0
	%Counter1.show()

	# Tens digit
	if value >= 10:
		%Counter2.animation = DIGIT_ANIMATIONS[tens]
		%Counter2.frame = 0
		%Counter2.show()
	else:
		%Counter2.hide()

	# Hundreds digit
	if value >= 100:
		%Counter3.animation = DIGIT_ANIMATIONS[hundreds]
		%Counter3.frame = 0
		%Counter3.show()
	else:
		%Counter3.hide()

	# Minus sign
	if negative:
		%Counter4.animation = MINUS_ANIMATION
		%Counter4.frame = 0
		%Counter4.show()
	else:
		%Counter4.hide()

func _render_coins() -> void:
	if not is_instance_valid(_mario):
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
		%Counter1C.animation = DIGIT_ANIMATIONS[ones]
		%Counter1C.frame = 0
		%Counter1C.show()

	# Tens digit
	if value >= 10:
		%Counter1C.animation = DIGIT_ANIMATIONS[tens]
		%Counter1C.frame = 0
		%Counter1C.show()
		%Counter2C.animation = DIGIT_ANIMATIONS[ones]
		%Counter2C.frame = 0
		%Counter2C.show()
	else:
		%Counter2C.hide()

	# Hundreds digit
	if value >= 100:
		%Counter1C.animation = DIGIT_ANIMATIONS[hundreds]
		%Counter1C.frame = 0
		%Counter1C.show()
		%Counter2C.animation = DIGIT_ANIMATIONS[tens]
		%Counter2C.frame = 0
		%Counter2C.show()
		%Counter3C.animation = DIGIT_ANIMATIONS[ones]
		%Counter3C.frame = 0
		%Counter3C.show()
	else:
		%Counter3C.hide()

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

	# Ones digit
	%Counter1S.animation = DIGIT_ANIMATIONS[ones]
	%Counter1S.frame = 0
	%Counter1S.show()

	# Tens digit
	if stars >= 10:
		%Counter2S.animation = DIGIT_ANIMATIONS[tens]
		%Counter2S.frame = 0
		%Counter2S.show()
	else:
		%Counter2S.hide()

	# Hundreds digit
	if stars >= 100:
		%Counter3S.animation = DIGIT_ANIMATIONS[hundreds]
		%Counter3S.frame = 0
		%Counter3S.show()
	else:
		%Counter3S.hide()
