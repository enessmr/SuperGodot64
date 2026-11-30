# HD font assets

Run `python scripts/assets/upgrade_fonts.py /path/to/Render96ex` from the project.
Dependencies: Pillow, fonttools, numpy, opencv-python.

The generator reads Render96's glyph declarations and uses the matching textures
already installed under `assets/textures` and `assets/file_select/texures`.
It rebuilds dialog, file-select, star-select, and save-menu atlases. Colored HUD
glyphs retain their colors; dialog and small menu glyphs remain tintable monochrome.
Logical advances and destination rectangles do not change. Atlas sampling scales
independently, including clipped dialog rows.

`assets/Mario64.ttf` contains monochrome outlines traced from the Render96 dialog
alpha masks, including lowercase, punctuation, accented characters, stars, and
controller symbols. Existing unmapped characters are retained. Controller icons
use U+E000–U+E008, matching the dialog encoder; U+E009 stores the combined
parentheses glyph. Colored HUD artwork stays in the bitmap fonts, not in this TTF.
The generator does not synthesize extra detail absent from the installed textures.

Validate with `python tests/font_assets_regression.py` and
`godot --headless --path . --script res://tests/font_import_regression.gd`.
