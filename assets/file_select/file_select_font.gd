extends RefCounted
## The HUD and small font use top-left screen coordinates. Dialog text uses
## the decomp's bottom-origin matrix translation, with an 8x16 glyph above it.
var glyphs: Dictionary
var textures: Dictionary = {}

func _init() -> void:
	glyphs = JSON.parse_string(FileAccess.get_file_as_string("res://assets/file_select/native/fonts.json"))
	for face: String in glyphs:
		textures[face] = ImageTexture.create_from_image(Image.load_from_file("res://assets/file_select/native/" + face + ".png"))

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
			view.draw_texture_rect_region(textures[face], Rect2(at, Vector2(rect[2], rect[3])), Rect2(rect[0], rect[1], rect[2], rect[3]), color)
		at.x += float(glyph.advance)
