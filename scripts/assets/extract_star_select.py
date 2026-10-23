#!/usr/bin/env python3
"""Reproduce US act-select assets from a locally extracted SM64 decomp.
Usage: python3 scripts/assets/extract_star_select.py /path/to/sm64
Requires Pillow; source textures must already be extracted from the user's ROM.
"""
from pathlib import Path
import json
import re
import shutil
import sys
from PIL import Image

SOURCE = Path(sys.argv[1])
DEST = Path(__file__).resolve().parents[2] / 'assets/star_select'
DEST.mkdir(parents=True, exist_ok=True)
menu = (SOURCE / 'levels/menu/leveldata.c').read_text()
segment = (SOURCE / 'bin/segment2.c').read_text()

def texture(source, symbol):
    matches = re.findall(r'\b' + re.escape(symbol) + r'\[\]\s*=\s*\{\s*#include "([^"]+)"', source)
    candidates = [name for name in matches if '_eu.' not in name and '_jp.' not in name and '_cn.' not in name]
    return Image.open(SOURCE / candidates[-1].replace('.inc.c', '.png')).convert('RGBA')

# Read US gDialogCharWidths, including punctuation, rather than approximate advances.
width_source = (SOURCE / 'src/game/ingame_menu.c').read_text().split('u8 gDialogCharWidths[256] = {',1)[1].split('};',1)[0]
width_source = re.sub(r'//[^\n]*', '', width_source)
width_source = re.sub(r'#ifdef VERSION_EU.*?#else(.*?)#endif', r'\1', width_source, flags=re.S)
widths = [int(value) for value in re.findall(r'\b\d+\b', width_source)]
assert len(widths) == 256
chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'
advances = dict(zip(chars, widths))
advances.update({char: widths[code] for char, code in {' ':0x9e, "'":0x3e, '.':0x3f, ',':0x6f, '-':0x9f, '&':0xe5, '!':0xf2, '?':0xf4}.items()})
extras = {"'":'apostrophe', '.':'period', ',':'comma', '-':'dash', '&':'ampersand', '!':'exclamation', '?':'question'}

def bitmap_font(name, glyphs, height, advance):
    atlas = Image.new('RGBA',(256,64))
    entries = []
    for i, (char, glyph) in enumerate(glyphs.items()):
        x, y = (i % 16)*16, (i // 16)*height
        # Text color is provided by the Label; the native IA textures supply alpha.
        if name != 'hud':
            alpha = glyph.getchannel('A')
            glyph = Image.new('RGBA',glyph.size,'white')
            glyph.putalpha(alpha)
        atlas.paste(glyph,(x,y))
        entries.append(f'char id={ord(char)} x={x} y={y} width={glyph.width} height={glyph.height} xoffset=0 yoffset=0 xadvance={advance(char)} page=0 chnl=15')
    entries.append(f'char id=32 x=0 y=0 width=0 height=0 xoffset=0 yoffset=0 xadvance={advance(" ")} page=0 chnl=15')
    atlas.save(DEST / f'{name}.png')
    (DEST / f'{name}.fnt').write_text('\n'.join([
        f'info face="SM64 US {name}" size={height} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=1 padding=0,0,0,0 spacing=0,0',
        f'common lineHeight={height} base={height} scaleW=256 scaleH=64 pages=1 packed=0',
        f'page id=0 file="{name}.png"', f'chars count={len(entries)}', *entries, '']))

small = {ch:texture(menu,'texture_menu_font_char_'+ch) for ch in chars}
small.update({ch:texture(menu,'texture_menu_font_char_'+symbol) for ch,symbol in extras.items()})
bitmap_font('menu',small,8,lambda ch:4 if ch==' ' else advances.get(ch,6))
dialog = {ch:texture(segment,'texture_font_char_us_'+ch).transpose(Image.Transpose.TRANSVERSE) for ch in chars}
dialog.update({ch:texture(segment,'texture_font_char_us_'+symbol).transpose(Image.Transpose.TRANSVERSE) for ch,symbol in {**extras, '-':'slash'}.items()})
bitmap_font('dialog',dialog,16,lambda ch:advances.get(ch,6))
hud = {ch:texture(segment,'texture_hud_char_'+ch) for ch in '0123456789'}
hud.update({'$':texture(segment,'texture_hud_char_coin'), 'x':texture(segment,'texture_hud_char_multiply')})
bitmap_font('hud',hud,16,lambda ch:8 if ch==' ' else 12)
for part in ('upper','lower'):
    texture(menu,'texture_menu_course_'+part).save(DEST / f'course_{part}.png')
for name in ('star_surface','star_eye'):
    shutil.copyfile(SOURCE / f'actors/star/{name}.rgba16.png',DEST / f'{name}.png')

source = (SOURCE / 'actors/star/model.inc.c').read_text()
def vertices(symbol):
    body = re.search(r'\b'+symbol+r'\[\].*?\{(.*?)\n\};',source,re.S)[1]
    rows=[]
    for line in body.splitlines():
        values = re.findall(r'-?0x[0-9a-f]+|-?\d+',line)
        if len(values)==10:
            p=[int(v,0) if 'x' in v else int(v) for v in values]
            normal=[v-256 if v>127 else v for v in p[6:9]]
            rows.append({'position':p[:3],'uv':p[4:6],'normal':normal})
    return rows

def triangles(symbol):
    body=re.search(r'\b'+symbol+r'\[\].*?\{(.*?)\n\};',source,re.S)[1]
    result=[]
    for args in re.findall(r'gsSP2Triangles\((.*?)\)',body):
        values=[int(v.strip(),0) for v in args.split(',')]
        result.extend([values[:3],values[4:7]])
    return result

courses=[]
for match in re.finditer(r'COURSE_ACTS\(.*?\)\)',(SOURCE/'text/us/courses.h').read_text(),re.S):
    strings=re.findall(r'_\("([^"]*)"\)',match[0])
    courses.append({'name':strings[0][3:], 'acts':strings[1:]})
(DEST/'native_data.json').write_text(json.dumps({
    'source_revision':'9921382a68bb0c865e5e45eb594d9c64db59b1af',
    'character_widths':advances,
    'body_vertices':vertices('star_seg3_vertex_0302B6F0'),
    'body_triangles':triangles('star_seg3_dl_0302B7B0'),
    'eye_vertices':vertices('star_seg3_vertex_0302B920'),
    'eye_triangles':triangles('star_seg3_dl_0302B9C0'),
    'courses':courses},indent=2)+'\n')
print(f'Extracted act-select fonts, plaque, textures, geometry and {len(courses)} courses to {DEST}')
