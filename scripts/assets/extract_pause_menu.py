#!/usr/bin/env python3
"""Extract the original colored PAUSE heading from a local SM64 checkout."""
from pathlib import Path
import re
import sys
from PIL import Image
source = Path(sys.argv[1])
text = (source / 'bin/segment2.c').read_text()
atlas = Image.new('RGBA', (80,16))
for i,char in enumerate('PAUSE'):
    match = re.search(r'\btexture_hud_char_'+char+r'\[\]\s*=\s*\{\s*#include "([^"]+)"', text)
    assert match, char
    glyph = Image.open(source / match[1].replace('.inc.c','.png')).convert('RGBA')
    atlas.paste(glyph,(i*16,0))
dest = Path(__file__).resolve().parents[2] / 'assets/pause_menu'
dest.mkdir(parents=True,exist_ok=True)
atlas.save(dest/'pause.png')

match = re.search(r'\btexture_hud_char_star\[\]\s*=\s*\{\s*#include "([^"]+)"', text)
Image.open(source / match[1].replace('.inc.c','.png')).save(dest/'star.png')
