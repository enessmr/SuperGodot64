"""Check HD font coverage, native spacing, and colored/monochrome separation."""

import json
from pathlib import Path
import re
import unittest

from fontTools.ttLib import TTFont
from PIL import Image, ImageChops


ROOT = Path(__file__).resolve().parents[1]


class FontAssetsRegression(unittest.TestCase):
    def test_truetype_coverage(self):
        font = TTFont(ROOT / "assets/Mario64.ttf")
        mapping = font.getBestCmap()
        for character in "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz%×↔★☆…“”" + "".join(chr(0xE000 + index) for index in range(10)):
            with self.subTest(character=character):
                self.assertIn(ord(character), mapping)
                self.assertGreater(font["glyf"][mapping[ord(character)]].numberOfContours, 0)
        self.assertNotIn("COLR", font)
        self.assertNotIn("CBDT", font)

    def test_dialog_pixels(self):
        atlas = Image.open(ROOT / "assets/dialogs/font.png").convert("RGBA")
        self.assertEqual(atlas.size, (4096, 2048))
        data = json.loads((ROOT / "assets/dialogs/data.json").read_text())
        horizontal, vertical, width, height = data["glyphs"]["A"]["rect"]
        actual = atlas.crop((horizontal * 16, vertical * 16, (horizontal + width) * 16, (vertical + height) * 16))
        source = Image.open(ROOT / "assets/textures/segment2/font_graphics.05B80.ia4.png").transpose(Image.Transpose.TRANSVERSE)
        self.assertIsNone(ImageChops.difference(actual.getchannel("A"), source.getchannel("A")).getbbox())
        self.assertIsNone(ImageChops.difference(atlas.getchannel("R"), atlas.getchannel("G")).getbbox())

    def test_colored_hud_and_native_metrics(self):
        atlas = Image.open(ROOT / "assets/star_select/hud.png").convert("RGBA")
        self.assertEqual(atlas.size, (8192, 2048))
        self.assertIsNotNone(ImageChops.difference(atlas.getchannel("R"), atlas.getchannel("G")).getbbox())
        for face, height, advance in [("hud", 16, 12), ("dialog", 16, 7), ("menu", 8, 7)]:
            text = (ROOT / f"assets/star_select/{face}.fnt").read_text()
            scale = int(re.search(r' size=(\d+)', text)[1]) / height
            self.assertGreaterEqual(scale, 16)
            zero = re.search(r'^char id=48 .*$', text, re.M)[0]
            self.assertEqual(int(re.search(r'xadvance=(\d+)', zero)[1]) / scale, advance)


if __name__ == "__main__":
    unittest.main()
