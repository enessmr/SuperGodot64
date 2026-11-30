extends RefCounted
## The HUD and small font use top-left screen coordinates. Dialog text uses
## the decomp's bottom-origin matrix translation, with an 8x16 glyph above it.
var glyphs: Dictionary
var textures: Dictionary = {}
const MENU = preload("res://assets/file_select/native/menu.png")
const DIALOG = preload("res://assets/file_select/native/dialog.png")
const HUD = preload("res://assets/file_select/native/hud.png")
const FONT_DATA = preload("res://assets/file_select/native/fonts.json")

func _init() -> void:
	glyphs = FONT_DATA.data
	textures = {"menu": MENU, "dialog": DIALOG, "hud": HUD}

func width(text: String, face := "menu") -> float:
	var result := 0.0
	for ch in text:
		result += float(glyphs[face].get(ch, glyphs[face][" "]).advance)
	return result

func draw(view: Control, text: String, at: Vector2, face := "menu", color := Color.WHITE) -> void:
	for ch in text:
		var glyph: Dictionary = glyphs[face].get(ch, glyphs[face][" "])
		if glyph.has("rect"):
			var rect: Array = glyph.rect
			var scale := float(textures[face].get_width()) / 256.0
			view.draw_texture_rect_region(textures[face], Rect2(at, Vector2(rect[2], rect[3])), Rect2(rect[0] * scale, rect[1] * scale, rect[2] * scale, rect[3] * scale), color)
		at.x += float(glyph.advance)
