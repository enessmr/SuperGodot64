"""Rebuild font assets from local Render96 textures without changing layout metrics.

Usage: python scripts/assets/upgrade_fonts.py /path/to/Render96ex
Requires Pillow, fonttools, numpy, and opencv-python.
"""

import json
from pathlib import Path
import re
import sys

import cv2
import numpy as np
from PIL import Image
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(sys.argv[1])
DECLARATIONS = (SOURCE / "bin/segment2.c").read_text() + (SOURCE / "levels/menu/leveldata.c").read_text()
PATHS = dict(re.findall(r'(texture_\w+)\s*\[\]\s*=\s*"([^"]+)"', DECLARATIONS))
LOCAL = {path.name: path for directory in ["assets/textures", "assets/file_select/texures"] for path in (ROOT / directory).rglob("*.png")}
SYMBOLS = {
    "'": "apostrophe", "’": "apostrophe", ".": "period", ",": "comma",
    "-": "slash", "/": "slash", "&": "ampersand", "!": "exclamation",
    "%": "percent", "?": "question", "(": "open_parentheses", ")": "close_parentheses",
    "“": "double_quote_open", "”": "double_quote_close", '"': "double_quote_close",
    "…": "ellipsis", ":": "ellipsis", "★": "star_filled", "☆": "star_hollow",
    "$": "coin", "×": "multiply", "↔": "left_right_arrow", "~": "tilde", "·": "interpunct",
    "\ue009": "close_open_parentheses",
}
SYMBOLS.update({chr(0xE000 + index): "button_" + button for index, button in enumerate(["A", "B", "C", "Z", "R", "C_up", "C_down", "C_left", "C_right"])})


def texture(symbol):
    relative = PATHS[symbol] + ".png"
    path = LOCAL.get(Path(relative).name, SOURCE / relative)
    return Image.open(path).convert("RGBA")


def glyph(character, face):
    symbol = SYMBOLS.get(character, character)
    if face == "hud":
        symbol = {"★": "star", "*": "star", "×": "multiply", "x": "multiply", "$": "coin"}.get(character, character)
        return texture("texture_hud_char_" + symbol)
    if face == "menu":
        if character == "☺":
            left = texture("texture_menu_font_char_mface1")
            right = texture("texture_menu_font_char_mface2")
            result = Image.new("RGBA", (left.width + right.width, left.height))
            result.paste(left, (0, 0))
            result.paste(right, (left.width, 0))
            return result
        symbol = "dash" if character == "-" else symbol
        source = texture("texture_menu_font_char_" + symbol)
    else:
        source = texture("texture_font_char_us_" + symbol).transpose(Image.Transpose.TRANSVERSE)
    result = Image.new("RGBA", source.size, "white")
    result.putalpha(source.getchannel("A"))
    return result


def atlas(path, entries, face, logical_size, scale):
    result = Image.new("RGBA", tuple(value * scale for value in logical_size))
    for character, entry in entries.items():
        if "rect" not in entry:
            continue
        horizontal, vertical, width, height = entry["rect"]
        source = glyph(character, face)
        source = source.resize((width * scale, height * scale), Image.Resampling.LANCZOS)
        result.paste(source, (horizontal * scale, vertical * scale))
    result.save(ROOT / path)


def build_atlases():
    data = json.loads((ROOT / "assets/dialogs/data.json").read_text())
    atlas("assets/dialogs/font.png", data["glyphs"], "dialog", (256, 128), 16)
    data = json.loads((ROOT / "assets/file_select/native/fonts.json").read_text())
    for face, entries in data.items():
        atlas(f"assets/file_select/native/{face}.png", entries, face, (256, 64), 16 if face == "dialog" else 32)
    for face in ["dialog", "menu", "hud"]:
        path = ROOT / f"assets/star_select/{face}.fnt"
        lines = path.read_text().splitlines()
        height = 8 if face == "menu" else 16
        old_scale = int(re.search(r' size=(\d+)', lines[0])[1]) // height
        scale = 16 if face == "dialog" else 32
        entries = {}
        output = []
        metric_fields = {"size", "lineHeight", "base", "scaleW", "scaleH", "x", "y", "width", "height", "xoffset", "yoffset", "xadvance"}
        for line in lines:
            if line.startswith("char "):
                values = {key: int(value) for key, value in re.findall(r'(\w+)=(-?\d+)', line)}
                if values["width"]:
                    entries[chr(values["id"])] = {"rect": [values[key] // old_scale for key in ["x", "y", "width", "height"]]}
            line = re.sub(r'(\w+)=(-?\d+)', lambda match: f"{match[1]}={int(match[2]) * scale // old_scale}" if match[1] in metric_fields else match[0], line)
            output.append(line)
        atlas(f"assets/star_select/{face}.png", entries, face, (256, 64), scale)
        path.write_text("\n".join(output) + "\n")
    characters = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ$x*"
    entries = {character: {"rect": [index % 16 * 16, index // 16 * 16, 16, 16]} for index, character in enumerate(characters)}
    atlas("assets/save_menu/hud.png", entries, "hud", (256, 48), 32)


def build_truetype():
    path = ROOT / "assets/Mario64.ttf"
    font = TTFont(path, recalcTimestamp=False)
    mapping = font.getBestCmap().copy()
    order = font.getGlyphOrder()
    characters = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
    images = {ord(character): glyph(character, "dialog") for character in characters + "".join(SYMBOLS)}
    for symbol, relative in PATHS.items():
        match = re.search(r'character_([0-9A-Fa-f]{4})\.ia4$', relative)
        if match:
            images[int(match[1], 16)] = texture(symbol).transpose(Image.Transpose.TRANSVERSE)
    units = font["head"].unitsPerEm
    for codepoint, source in images.items():
        mask = np.array(source.getchannel("A"))
        contours, _ = cv2.findContours((mask >= 128).astype(np.uint8), cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
        pen = TTGlyphPen(None)
        for contour in contours:
            points = cv2.approxPolyDP(contour, 0.45, True).reshape(-1, 2)
            if len(points) < 3:
                continue
            coordinates = [(round(float(horizontal) * units / source.height), round((source.height - float(vertical)) * units / source.height)) for horizontal, vertical in points]
            pen.moveTo(coordinates[0])
            for point in coordinates[1:]:
                pen.lineTo(point)
            pen.closePath()
        name = mapping.get(codepoint, f"uni{codepoint:04X}")
        outline = pen.glyph()
        outline.recalcBounds(font["glyf"])
        font["glyf"][name] = outline
        if name not in order:
            order.append(name)
        old_advance = font["hmtx"].metrics.get(name, (round(units * 0.5), 0))[0]
        advance = max(old_advance, getattr(outline, "xMax", 0) + units // 32)
        font["hmtx"][name] = (advance, getattr(outline, "xMin", 0))
        mapping[codepoint] = name
    font.setGlyphOrder(order)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update(mapping)
    font.save(path)
    print(f"Mario64.ttf: {len(images)} Render96 outlines; {len(mapping)} mapped characters")


if __name__ == "__main__":
    build_atlases()
    build_truetype()
