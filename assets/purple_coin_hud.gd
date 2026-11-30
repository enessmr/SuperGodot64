extends Control
## Petari PurpleCoinCounter layout and count-up behavior, adapted to Godot.
## Source layout: LayoutData/PurpleCoinCounter.arc (608 x 456).

const COIN = preload("res://assets/petari_purple_hud/coin.png")
const X_ICON = preload("res://assets/textures/segment2/segment2.05600.rgba16.png")
const RENDER96_HUD_TEXT = preload("res://assets/render96_hud_text.gd")
const BASE_SIZE := Vector2(608, 456)
const APPEAR_FRAMES := 20
const COUNT_INTERVAL := 3
const RUMBLE_FRAMES := 15

@export var hd_goal_tint := false

var _layout: Control
var _hundred_picture: Render96HudText
var _digits: Array[TextureRect] = []
var _digit_shadows: Array[TextureRect] = []
var _target := 0
var _displayed := 0
var _frame_time := 0.0
var _appear_frame := 0
var _count_cooldown := 0
var _rumble_frame := RUMBLE_FRAMES
var _screen_scale := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var filter := ColorRect.new()
	filter.name = "CometScreenFilter"
	filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(filter)
	filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var filter_material := ShaderMaterial.new()
	filter_material.shader = preload("res://assets/purple_coin_vignette.gdshader")
	filter_material.set_shader_parameter("filter_texture", preload("res://assets/petari_purple_hud/comet_filter.png"))
	filter.material = filter_material

	_layout = Control.new()
	_layout.name = "PurpleCoinCounter"
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.size = BASE_SIZE
	add_child(_layout)
	# Positions and original images follow Petari's BRLYT panes.
	_picture("ShaCoin", COIN, Rect2(42, 75, 32, 40), Color(0.05, 0.025, 0.09, 0.58))
	_picture("PicCoin", COIN, Rect2(45, 72, 32, 40))
	_picture("ShaX", X_ICON, Rect2(73, 83, 24, 24), Color(0.05, 0.025, 0.09, 0.58))
	_picture("PicX", X_ICON, Rect2(76, 80, 24, 24))
	_hud_text("ShaIconHundred", "/100", Rect2(188, 83, 48, 24), Color(0.05, 0.025, 0.09, 0.58))
	_hundred_picture = _hud_text("PicIconHundred", "/100", Rect2(191, 80, 48, 24))
	_apply_goal_tint()
	for index in 3:
		var shadow := _picture("ShaNumber%d" % index, null,
			Rect2(97 + index * 28, 79, 32, 32), Color(0.06, 0.03, 0.11, 0.72))
		shadow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_digit_shadows.append(shadow)
		var digit := _picture("TxtNumber%d" % index, null,
			Rect2(100 + index * 28, 76, 32, 32))
		digit.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_digits.append(digit)
	_render_number()
	resized.connect(_update_scale)
	_update_scale()


func _picture(node_name: String, texture: Texture2D, bounds: Rect2,
		color := Color.WHITE) -> TextureRect:
	var picture := TextureRect.new()
	picture.name = node_name
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(picture)
	picture.texture = texture
	picture.position = bounds.position
	picture.size = bounds.size
	picture.modulate = color
	return picture


func _hud_text(node_name: String, value: String, bounds: Rect2,
		color := Color.WHITE) -> Render96HudText:
	var label := RENDER96_HUD_TEXT.new() as Render96HudText
	label.name = node_name
	label.position = bounds.position
	label.size = bounds.size
	label.glyph_height = bounds.size.y
	label.glyph_advance = bounds.size.x / value.length()
	label.text = value
	label.modulate = color
	_layout.add_child(label)
	return label


func set_hd_goal_tint(enabled: bool) -> void:
	hd_goal_tint = enabled
	_apply_goal_tint()


func _apply_goal_tint() -> void:
	if is_instance_valid(_hundred_picture):
		_hundred_picture.modulate = Color(0.75, 0.48, 1.0) if hd_goal_tint else Color.WHITE


func _update_scale() -> void:
	_screen_scale = minf(size.x / BASE_SIZE.x, size.y / BASE_SIZE.y)
	_layout.scale = Vector2.ONE * _screen_scale
	_update_motion()


func set_count(amount: int, goal: int, animate := true) -> void:
	_target = clampi(amount, 0, goal)
	if not animate:
		_displayed = _target
		_render_number()


func _process(delta: float) -> void:
	_frame_time += delta
	while _frame_time >= 1.0 / 60.0:
		_frame_time -= 1.0 / 60.0
		_step()


func _step() -> void:
	if _appear_frame < APPEAR_FRAMES:
		_appear_frame += 1
	if _count_cooldown > 0:
		_count_cooldown -= 1
	elif _displayed < _target and _appear_frame >= APPEAR_FRAMES:
		_displayed += 1
		_count_cooldown = COUNT_INTERVAL
		_rumble_frame = 0
		_render_number()
	if _rumble_frame < RUMBLE_FRAMES:
		_rumble_frame += 1
	_update_motion()


func _update_motion() -> void:
	if not is_instance_valid(_layout):
		return
	var progress := float(_appear_frame) / APPEAR_FRAMES
	var ease_out := 1.0 - pow(1.0 - progress, 3.0)
	var rumble := 0.0
	if _rumble_frame < RUMBLE_FRAMES:
		rumble = sin(_rumble_frame * 2.0) * 8.0 * (1.0 - float(_rumble_frame) / RUMBLE_FRAMES)
	_layout.position = Vector2((-50.0 * (1.0 - ease_out)) * _screen_scale,
		rumble * _screen_scale)
	_layout.modulate.a = clampf(progress * 2.0, 0.0, 1.0)
	for digit in _digits:
		digit.modulate = Color(1.0, 0.82, 1.0) if _rumble_frame < 5 else Color.WHITE


func _render_number() -> void:
	if _digits.is_empty():
		return
	var number := "%03d" % _displayed
	for index in 3:
		var value := int(number[index])
		var glyph: Texture2D = RENDER96_HUD_TEXT.glyph_texture(str(value))
		_digits[index].texture = glyph
		_digit_shadows[index].texture = glyph
