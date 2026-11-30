extends SceneTree

func _initialize() -> void:
	var failures := 0
	for face in ["hud", "dialog", "menu"]:
		var font := load("res://assets/star_select/%s.fnt" % face) as FontFile
		var size := 8 if face == "menu" else 16
		var advance := 12 if face == "hud" else 7
		if font == null or not is_equal_approx(font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, advance):
			push_error("HD %s font must retain native logical advance" % face)
			failures += 1
	var mario_font := load("res://assets/Mario64.ttf") as FontFile
	for character in "★☆×↔%…" + String.chr(0xe000):
		if not mario_font.has_char(character.unicode_at(0)):
			push_error("Mario64.ttf missing glyph: " + character)
			failures += 1
	print("Font import: %d failures" % failures)
	quit(1 if failures else 0)
