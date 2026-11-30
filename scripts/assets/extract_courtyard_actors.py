#!/usr/bin/env python3
"""Extract the courtyard Boo and haunted cage from the local SM64 decomp."""
from pathlib import Path
import json
import sys

base = Path(__file__).resolve().parents[2]
reader = (base / "scripts/assets/extract_new_game_intro.py").read_text()
reader = reader.replace("stack.pop();last=stack[-1]", "stack.pop() if len(stack)>1 else None;last=stack[-1]")
reader = reader.replace("'texture':'','on':False", "'texture':'','lit':True,'on':False")
reader = reader.replace("elif command=='gsDPSetTextureImage':", """elif command=='gsDPLoadTextureBlock':
     state['texture']=args[0]
     state['wrap_s']='G_TX_CLAMP' not in args[7];state['wrap_t']='G_TX_CLAMP' not in args[6]
    elif command in ['gsSPClearGeometryMode','gsSPSetGeometryMode'] and 'G_LIGHTING' in args[0]:
     state['lit']=command=='gsSPSetGeometryMode'
    elif command=='gsDPSetTextureImage':""")
reader = reader.replace("tuple(state['ambient']),state['wrap_s']", "tuple(state['ambient']),state['lit'],state['wrap_s']")
reader = reader.replace("{'texture':texture[0] if texture else ''", "{'unlit':not state['lit'],'texture':texture[0] if texture else ''")
namespace = {'__file__': str(base / "scripts/assets/extract_new_game_intro.py")}
exec(reader.split("export('peach'")[0], namespace)
namespace['out'] = base / "assets/courtyard_objects"
namespace['out'].mkdir(exist_ok=True)
for actor, geo in [("boo", "boo_geo"), ("haunted_cage", "haunted_cage_geo")]:
    namespace['export'](actor, geo, False)
    path = namespace['out'] / (actor + ".json")
    data = json.loads(path.read_text())
    data['scale'] = 0.4 if actor == 'boo' else 1.0
    path.write_text(json.dumps(data, separators=(',', ':')) + '\n')
