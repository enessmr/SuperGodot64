#!/usr/bin/env python3
"""Extract the course-complete HUD alphabet from local, ROM-extracted textures."""
from pathlib import Path
import re
import sys
from PIL import Image
source = Path(sys.argv[1])
segment = (source / 'bin/segment2.c').read_text()
dest = Path(__file__).resolve().parents[2] / 'assets/save_menu'
dest.mkdir(parents=True, exist_ok=True)
chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'
symbols = {c:c for c in chars}
symbols.update({'$':'coin', 'x':'multiply', '*':'star'})
atlas = Image.new('RGBA', (256, 48))
for i, symbol in enumerate(symbols.values()):
    matches = re.findall(r'\btexture_hud_char_' + symbol + r'\[\]\s*=\s*\{\s*#include "([^"]+)"', segment)
    matches += re.findall(r'\btexture_hud_char_' + symbol + r'\s*\[\]\s*=\s*"([^"]+)"', segment)
    names = [n for n in matches if '_jp.' not in n and '_eu.' not in n and '_cn.' not in n]
    path = names[-1]
    path = path.replace('.inc.c', '.png') if path.endswith('.inc.c') else path + '.png'
    glyph = Image.open(source / path).convert('RGBA')
    atlas.paste(glyph, ((i % 16) * 16, (i // 16) * 16))
atlas.save(dest / 'hud.png')
