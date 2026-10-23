#!/usr/bin/env python3
"""Extract the three US file-select typefaces and its own cursor from a local decomp."""
from pathlib import Path
import json, re, sys
from PIL import Image
source = Path(sys.argv[1])
dest = Path(__file__).resolve().parents[2] / 'assets/file_select/native'
dest.mkdir(parents=True, exist_ok=True)
menu = (source/'levels/menu/leveldata.c').read_text()
segment = (source/'bin/segment2.c').read_text()
widths = json.loads((dest.parents[1]/'star_select/native_data.json').read_text())['character_widths']
def image(text, symbol):
    paths = re.findall(r'\b'+re.escape(symbol)+r'\[\]\s*=\s*\{\s*#include "([^"]+)"',text)
    path = [p for p in paths if '_eu.' not in p and '_jp.' not in p and '_cn.' not in p][-1]
    return Image.open(source/path.replace('.inc.c','.png')).convert('RGBA')
chars='0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'
punctuation={"'":'apostrophe', '.':'period', ',':'comma', '-':'dash', '&':'ampersand', '!':'exclamation', '?':'question'}
metadata={}
for name, height in [('hud',16),('dialog',16),('menu',8)]:
    glyphs={}
    if name=='hud':
        for ch in chars:
            if ch not in 'JQVXZ': glyphs[ch]=image(segment,'texture_hud_char_'+ch)
        for ch,symbol in {'★':'star','×':'multiply','$':'coin'}.items(): glyphs[ch]=image(segment,'texture_hud_char_'+symbol)
    else:
        text=menu if name=='menu' else segment
        prefix='texture_menu_font_char_' if name=='menu' else 'texture_font_char_us_'
        for ch,symbol in {**dict(zip(chars,chars)),**punctuation,'★':'star_filled','×':'multiply','$':'coin'}.items():
            if name=='dialog' and symbol=='dash': symbol='slash'
            glyph=image(text,prefix+symbol)
            if name=='dialog': glyph=glyph.transpose(Image.Transpose.TRANSVERSE)
            white=Image.new('RGBA',glyph.size,'white'); white.putalpha(glyph.getchannel('A'))
            glyphs[ch]=white
        if name=='menu':
            face=Image.new('RGBA',(16,8))
            face.paste(image(menu,prefix+'mface1'),(0,0));face.paste(image(menu,prefix+'mface2'),(8,0))
            glyphs['☺']=face
    atlas=Image.new('RGBA',(256,64)); data={}
    for i,(ch,glyph) in enumerate(glyphs.items()):
        x,y=i%16*16,i//16*height
        atlas.paste(glyph,(x,y))
        advance=12 if name=='hud' else widths.get(ch,{'★':8,'×':7,'$':8,'☺':16}.get(ch,6))
        data[ch]={'rect':[x,y,glyph.width,glyph.height], 'advance':advance}
    data[' ']={'advance':8 if name=='hud' else (4 if name=='menu' else widths[' '])}
    atlas.save(dest/(name+'.png')); metadata[name]=data
for state,symbol in [('idle','texture_menu_idle_hand'),('grab','texture_menu_grabbing_hand')]:
    image(menu,symbol).save(dest/('hand_'+state+'.png'))
(dest/'fonts.json').write_text(json.dumps(metadata,ensure_ascii=False,indent=2)+'\n')
print('Extracted US file-select HUD, dialog, menu fonts and both cursor states')
