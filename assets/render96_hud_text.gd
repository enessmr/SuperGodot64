class_name Render96HudText
extends Control
## Draws gameplay HUD text with the same HD glyphs as the lives, coin, and star counters.

const DIGITS: Array[Texture2D] = [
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
const LETTERS := {
	"A": preload("res://assets/textures/segment2/segment2.01400.rgba16.png"),
	"B": preload("res://assets/textures/segment2/segment2.01600.rgba16.png"),
	"C": preload("res://assets/textures/segment2/segment2.01800.rgba16.png"),
	"D": preload("res://assets/textures/segment2/segment2.01A00.rgba16.png"),
	"T": preload("res://assets/textures/segment2/segment2.03A00.rgba16.png"),
	"I": preload("res://assets/textures/segment2/segment2.02400.rgba16.png"),
	"M": preload("res://assets/textures/segment2/segment2.02C00.rgba16.png"),
	"E": preload("res://assets/textures/segment2/segment2.01C00.rgba16.png"),
	"F": preload("res://assets/textures/segment2/segment2.01E00.rgba16.png"),
	"G": preload("res://assets/textures/segment2/segment2.02000.rgba16.png"),
	"H": preload("res://assets/textures/segment2/segment2.02200.rgba16.png"),
	"K": preload("res://assets/textures/segment2/segment2.02800.rgba16.png"),
	"L": preload("res://assets/textures/segment2/segment2.02A00.rgba16.png"),
	"N": preload("res://assets/textures/segment2/segment2.02E00.rgba16.png"),
	"O": preload("res://assets/textures/segment2/segment2.03000.rgba16.png"),
	"P": preload("res://assets/textures/segment2/segment2.03200.rgba16.png"),
	"R": preload("res://assets/textures/segment2/segment2.03600.rgba16.png"),
	"S": preload("res://assets/textures/segment2/segment2.03800.rgba16.png"),
	"U": preload("res://assets/textures/segment2/segment2.03C00.rgba16.png"),
	"W": preload("res://assets/textures/segment2/segment2.04000.rgba16.png"),
	"Y": preload("res://assets/textures/segment2/segment2.04400.rgba16.png"),
	"J": preload("res://assets/textures/special/hud_j.rgba16.png"),
	"Q": preload("res://assets/textures/special/hud_q.rgba16.png"),
	"V": preload("res://assets/textures/special/hud_v.rgba16.png"),
	"Z": preload("res://assets/textures/special/hud_z.rgba16.png"),
	"X": preload("res://assets/textures/segment2/segment2.05600.rgba16.png"),
	"?": preload("res://assets/textures/segment2/segment2.05000.rgba16.png"),
	"★": preload("res://assets/textures/segment2/segment2.05C00.rgba16.png"),
	"$": preload("res://assets/textures/omm_texture_hud_coin.rgba32.png"),
	"'": preload("res://assets/textures/segment2/segment2.04800.rgba16.png"),
	"\"": preload("res://assets/textures/segment2/segment2.04A00.rgba16.png"),
}

@export var text := "":
	set(value):
		text = value
		queue_redraw()

@export var glyph_height := 28.0
@export var glyph_advance := 20.0


static func glyph_texture(character: String) -> Texture2D:
	character = character.to_upper()
	if character == "☆":
		return LETTERS["★"]
	if character == "*":
		return LETTERS["★"]
	if character.length() == 1 and character >= "0" and character <= "9":
		return DIGITS[character.to_int()]
	return LETTERS.get(character)


static func draw_hud_line(view: CanvasItem, at: Vector2, message: String,
		height := 12.0, color := Color.WHITE, max_width := 0.0) -> void:
	var text_value := message.to_upper()
	var advance := height * 0.78
	var natural_width := 0.0
	for character in text_value:
		natural_width += advance * (0.5 if character == " " else 1.0)
	var scale_factor := minf(1.0, max_width / natural_width) if max_width > 0.0 and natural_width > 0.0 else 1.0
	var glyph_size := height * scale_factor
	var cursor := at.x
	for character in text_value:
		if character == " ":
			cursor += advance * scale_factor * 0.5
			continue
		var glyph := glyph_texture(character)
		if glyph != null:
			view.draw_texture_rect(glyph, Rect2(cursor, at.y, glyph_size, glyph_size), false,
				color * Color(1, 1, 1, 0.4) if character == "☆" else color)
		elif character == "-" or character == "+":
			var center := Vector2(cursor + glyph_size * 0.5, at.y + glyph_size * 0.5)
			view.draw_line(center - Vector2(glyph_size * 0.3, 0), center + Vector2(glyph_size * 0.3, 0), color, maxf(1.0, glyph_size * 0.15))
			if character == "+":
				view.draw_line(center - Vector2(0, glyph_size * 0.3), center + Vector2(0, glyph_size * 0.3), color, maxf(1.0, glyph_size * 0.15))
		elif character == ":" or character == ".":
			view.draw_circle(Vector2(cursor + glyph_size * 0.5, at.y + glyph_size * 0.78), maxf(1.0, glyph_size * 0.08), color)
			if character == ":":
				view.draw_circle(Vector2(cursor + glyph_size * 0.5, at.y + glyph_size * 0.28), maxf(1.0, glyph_size * 0.08), color)
		elif character == "(" or character == ")":
			var center := Vector2(cursor + glyph_size * (0.58 if character == "(" else 0.42), at.y + glyph_size * 0.5)
			view.draw_arc(center, glyph_size * 0.38, -PI * 0.65 if character == "(" else -PI * 0.35,
				PI * 0.65 if character == "(" else PI * 1.35, 12, color, maxf(1.0, glyph_size * 0.12))
		elif character == ",":
			view.draw_line(Vector2(cursor + glyph_size * 0.55, at.y + glyph_size * 0.72),
				Vector2(cursor + glyph_size * 0.38, at.y + glyph_size), color, maxf(1.0, glyph_size * 0.12))
		else:
			view.draw_texture_rect(LETTERS["?"], Rect2(cursor, at.y, glyph_size, glyph_size), false, color)
		cursor += advance * scale_factor


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var start_x := size.x - text.length() * glyph_advance
	for index in text.length():
		var character := text.substr(index, 1)
		var glyph := glyph_texture(character)
		if glyph != null:
			var glyph_size := Vector2(glyph_advance, glyph_height)
			if character == "'" or character == "\"":
				glyph_size = Vector2(glyph_advance * 0.75, glyph_height * 0.75)
			draw_texture_rect(glyph, Rect2(start_x + index * glyph_advance, 0, glyph_size.x, glyph_size.y), false)
		elif character == "/":
			var left := start_x + index * glyph_advance
			var top := 1.0
			var bottom := glyph_height - 1.0
			var slash := PackedVector2Array([
				Vector2(left + glyph_advance * 0.72, top),
				Vector2(left + glyph_advance * 0.98, top),
				Vector2(left + glyph_advance * 0.28, bottom),
				Vector2(left + glyph_advance * 0.02, bottom),
			])
			draw_colored_polygon(slash, Color(0.12, 0.08, 0.18, 0.8))
			draw_colored_polygon(PackedVector2Array([
				slash[0], slash[1],
				Vector2(left + glyph_advance * 0.28, bottom - 3.0),
				Vector2(left + glyph_advance * 0.07, bottom - 3.0),
			]), Color(0.95, 0.94, 1.0))
