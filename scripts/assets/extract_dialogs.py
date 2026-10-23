#!/usr/bin/env python3
"""Extract US dialog text and glyphs from a local, ROM-extracted SM64 checkout."""
import ast
import json
from pathlib import Path
import re
import subprocess
import sys
from PIL import Image

source = Path(sys.argv[1])
dest = Path(__file__).resolve().parents[2] / 'assets/dialogs'
dest.mkdir(parents=True, exist_ok=True)
segment = (source / 'bin/segment2.c').read_text()
width_text = (source / 'src/game/ingame_menu.c').read_text().split('u8 gDialogCharWidths[256] = {', 1)[1].split('};', 1)[0]
width_text = re.sub(r'//[^\n]*', '', width_text)
width_text = re.sub(r'#ifdef VERSION_EU.*?#else(.*?)#endif', r'\1', width_text, flags=re.S)
widths = [int(n) for n in re.findall(r'\b\d+\b', width_text)]
assert len(widths) == 256
symbols = {c:(c,i) for i,c in enumerate('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz')}
symbols.update({"'":('apostrophe',0x3e), '.':('period',0x3f), ',':('comma',0x6f), '-':('slash',0x9f), '/':('slash',0xd0), '&':('ampersand',0xe5), '!':('exclamation',0xf2), '%':('percent',0xf3), '?':('question',0xf4), '(':('open_parentheses',0xe1), ')':('close_parentheses',0xe3), '“':('double_quote_open',0xf5), '”':('double_quote_close',0xf6), '"':('double_quote_close',0xf6), '…':('ellipsis',0xf7), ':':('ellipsis',0xe6), '★':('star_filled',0xfa), '☆':('star_hollow',0xfd)})
for index,button in enumerate(['A','B','C','Z','R']):
 symbols[chr(0xe000+index)] = ('button_'+button,0x54+index)
for index,direction in enumerate(['up','down','left','right']):
 symbols[chr(0xe005+index)] = ('button_C_'+direction,0x50+index)
atlas = Image.new('RGBA',(256,128))
glyphs = {' ':{'advance':widths[0x9e]}}
for i,(char,(symbol,code)) in enumerate(symbols.items()):
 match = re.search(r'\btexture_font_char_us_'+re.escape(symbol)+r'\[\]\s*=\s*\{\s*#include "([^"]+)"',segment)
 assert match, symbol
 image = Image.open(source / match[1].replace('.inc.c','.png')).convert('RGBA').transpose(Image.Transpose.TRANSVERSE)
 glyph = Image.new('RGBA',image.size,'white'); glyph.putalpha(image.getchannel('A'))
 x,y = (i%16)*16,(i//16)*16
 atlas.paste(glyph,(x,y))
 glyphs[char]={'rect':[x,y,image.width,image.height], 'advance':widths[code]}
atlas.save(dest/'font.png')
text = subprocess.check_output(['cpp','-P','-DVERSION_US','-D_(x)=x',str(source/'text/us/dialogs.h')],text=True)
pattern = r'DEFINE_DIALOG\(DIALOG_(\d+),\s*\d+,\s*(\d+),\s*(\d+),\s*(\d+),\s*((?:"(?:\\.|[^"\\])*"\s*)+)\)'
dialogs = {}
for match in re.finditer(pattern,text):
 message = ''.join(ast.literal_eval(s) for s in re.findall(r'"(?:\\.|[^"\\])*"',match[5]))
 dialogs[str(int(match[1]))]={'lines':int(match[2]), 'left':int(match[3]), 'top':int(match[4]), 'text':message}
assert len(dialogs) >= 160, len(dialogs)
(dest/'data.json').write_text(json.dumps({'glyphs':glyphs,'dialogs':dialogs},ensure_ascii=False,indent=2)+'\n')
print(f'Extracted {len(dialogs)} dialogs and {len(glyphs)} glyphs')
