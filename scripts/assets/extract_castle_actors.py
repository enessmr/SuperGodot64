#!/usr/bin/env python3
"""Export castle wildlife and all animation clips with the shared DL reader."""
from pathlib import Path
import json
import re
import sys

base = Path(__file__).resolve().parents[2]
namespace = {"__file__": str(base / 'scripts/assets/extract_bob_objects.py')}
prefix = (base / 'scripts/assets/extract_bob_objects.py').read_text().split("namespace['out'] =")[0]
exec(prefix, namespace)
namespace = namespace['namespace']
out = base / 'assets/castle_environment'
namespace['out'] = out
src = Path(sys.argv[1])
for actor, geo, scale in [('butterfly','butterfly_geo',.25), ('bird','birds_geo',.175), ('blue_fish','fish_geo',.25), ('yoshi','yoshi_geo',.25)]:
    namespace['export'](actor, geo, True)
    path = out / (actor+'.json')
    data = json.loads(path.read_text())
    data['scale'] = scale
    clips = []
    folder = src / f'actors/{actor}/anims'
    for name in re.findall(r'&(\w+)', (folder/'table.inc.c').read_text()):
        text = next(p.read_text() for p in folder.glob('anim*.inc.c') if re.search(r'\b'+name+r'\s*=',p.read_text()))
        arrays = {n:namespace['nums'](b) for n,b in re.findall(r'(\w+)\[\]\s*=\s*\{(.*?)\n\};',text,re.S)}
        body = re.search(r'\b'+name+r'\s*=\s*\{(.*?)\};',text,re.S)[1]
        refs = re.findall(r'\b\w*(?:animvalue|animindex|values|indices)\w*\b',body)
        header = namespace['nums'](body.split('ANIMINDEX')[0])
        clips.append(dict(frames=header[4], loop=not bool(header[0]&1), values=[v-65536 if v>=32768 else v for v in arrays[refs[-2]]], indices=arrays[refs[-1]]))
    data['animations'] = clips
    path.write_text(json.dumps(data,separators=(',',':'))+'\n')
