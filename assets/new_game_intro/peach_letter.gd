extends CanvasLayer
## ingame_menu.c print_peach_letter_message (US): automatic 271-tick letter.
const DIALOG = preload("res://assets/sm64_dialog.gd")
const LEFT = preload("res://assets/new_game_intro/letter_left.png")
const RIGHT = preload("res://assets/new_game_intro/letter_right.png")
const SIGNATURE = preload("res://assets/new_game_intro/signature.png")
const LAST_FRAME := 271
var frame := 0
var fade := 0.0
var tick_fade := 0.0
var view: Control
var text_view: Control
var signature_view: Control

class LetterView extends Control:
	var letter: CanvasLayer
	func _draw() -> void:
		letter.draw_letter(self)

class LetterTextView extends Control:
	var letter: CanvasLayer
	func _draw() -> void:
		letter.draw_text(self)

class SignatureView extends Control:
	var letter: CanvasLayer
	func _draw() -> void:
		letter.draw_signature(self)

func _ready() -> void:
	layer = 50
	view = LetterView.new()
	text_view = LetterTextView.new()
	signature_view = SignatureView.new()
	for canvas in [view, text_view, signature_view]:
		canvas.letter = self
		canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(canvas)
		canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func redraw() -> void:
	for canvas in [view, text_view, signature_view]:
		canvas.queue_redraw()

func tick() -> bool:
	if frame < 20:
		tick_fade += 10.0 / 255.0
	if frame > 250:
		tick_fade -= 10.0 / 255.0
	fade = tick_fade
	frame += 1
	redraw()
	return frame > LAST_FRAME

func _set_canvas_transform(canvas: Control) -> void:
	var screen := canvas.get_viewport_rect().size
	var factor := minf(screen.x / 320.0, screen.y / 240.0)
	canvas.draw_set_transform((screen - Vector2(320, 240) * factor) / 2.0, 0, Vector2.ONE * factor)

func draw_letter(canvas: Control) -> void:
	_set_canvas_transform(canvas)
	var white := Color(1, 1, 1, maxf(0, fade))
	canvas.draw_texture_rect(LEFT, Rect2(26, 40, 71, 163), false, white)
	canvas.draw_texture_rect(RIGHT, Rect2(97, 40, 72, 163), false, white)

func draw_text(canvas: Control) -> void:
	_set_canvas_transform(canvas)
	var lines: PackedStringArray = DIALOG.DATA.data.dialogs["20"].text.split("\n")
	for row in lines.size():
		var x := 38.0
		for character in lines[row]:
			var glyph: Dictionary = DIALOG.DATA.data.glyphs.get(character, DIALOG.DATA.data.glyphs["?"])
			if glyph.has("rect"):
				var r: Array = glyph.rect
				canvas.draw_texture_rect_region(DIALOG.FONT, Rect2(x, 98 + row * 16, r[2], r[3]), DIALOG.font_region(Rect2(r[0], r[1], r[2], r[3])), Color(20.0/255, 20.0/255, 20.0/255, maxf(0, fade)))
			x += float(glyph.advance)

func draw_signature(canvas: Control) -> void:
	_set_canvas_transform(canvas)
	canvas.draw_texture_rect(SIGNATURE, Rect2(116, 166, 64, 32), false, Color(200.0/255, 80.0/255, 120.0/255, maxf(0, fade)))
