#!/usr/bin/env python3
"""Extract BoB props using the same display-list reader as the intro actors."""
from pathlib import Path
import json, re, sys
base = Path(__file__).resolve().parents[2]
# Share the checked display-list/UV/light decoder without regenerating intro data.
reader = (base / 'scripts/assets/extract_new_game_intro.py').read_text()
namespace = {'__file__': str(base / 'scripts/assets/extract_new_game_intro.py')}
# king_bobomb_geo intentionally has one surplus GEO_CLOSE_NODE.
reader = reader.replace("stack.pop();last=stack[-1]", "stack.pop() if len(stack)>1 else None;last=stack[-1]")
# BoB display lists include block texture loads and unlit sprite geometry.
reader = reader.replace("'texture':'','on':False", "'texture':'','lit':True,'on':False")
reader = reader.replace("elif command=='gsDPSetTextureImage':", """elif command=='gsDPLoadTextureBlock':
     state['texture']=args[0]
     state['wrap_s']='G_TX_CLAMP' not in args[7];state['wrap_t']='G_TX_CLAMP' not in args[6]
    elif command in ['gsSPClearGeometryMode','gsSPSetGeometryMode'] and 'G_LIGHTING' in args[0]:
     state['lit']=command=='gsSPSetGeometryMode'
    elif command=='gsDPSetTextureImage':""")
reader = reader.replace("tuple(state['ambient']),state['wrap_s']", "tuple(state['ambient']),state['lit'],state['wrap_s']")
reader = reader.replace("{'texture':texture[0] if texture else ''", "{'unlit':not state['lit'],'texture':texture[0] if texture else ''")
reader = reader.replace("elif cmd=='GEO_ANIMATED_PART':", """elif cmd=='GEO_ANIMATED_PART':
   if switches:
    if switches[-1][1]: continue
    switches[-1][1]=True""")
reader = reader.replace("(src/f'actors/{actor}/model.inc.c').read_text()", "_model_source(src,actor)")
reader = reader.replace("(src/f'actors/{actor}/geo.inc.c').read_text()", "_geo_source(src,actor)")
def model_source(src, actor):
    if actor == 'bob_grill':
        generic = re.search(r'ALIGNED8 const Texture generic_09008800\[\] = \{.*?\};', (src/'bin/generic.c').read_text(), re.S)[0]
        return generic + (src/'levels/bob/grate_door/model.inc.c').read_text()
    return (src/f"actors/{'bobomb' if actor == 'bowling_ball' else actor}/model.inc.c").read_text()
def geo_source(src, actor):
    if actor == 'cannon_lid':
        return 'const GeoLayout cannon_lid_geo[] = {\n GEO_DISPLAY_LIST(LAYER_OPAQUE, cannon_lid_seg8_dl_080048E0),\n};'
    return (src/('levels/bob/grate_door/geo.inc.c' if actor == 'bob_grill' else f'actors/{actor}/geo.inc.c')).read_text()
namespace.update(_model_source=model_source, _geo_source=geo_source)
exec(reader.split("export('peach'")[0], namespace)
namespace['out'] = base / 'assets/bob_objects'
namespace['out'].mkdir(exist_ok=True)
for actor, geo, scale in [('wooden_signpost','wooden_signpost_geo',.25), ('heart','heart_geo',1), ('breakable_box','breakable_box_geo',1), ('bob_grill','bob_geo_000470',1), ('mushroom_1up','mushroom_1up_geo',1), ('bowling_ball','bowling_ball_geo',2.6), ('cannon_base','cannon_base_geo',1), ('cannon_barrel','cannon_barrel_geo',1), ('cannon_lid','cannon_lid_geo',1), ('chain_ball','metallic_ball_geo',2)]:
    namespace['export'](actor,geo,False)
    target = namespace['out'] / (actor + '.json')
    data=json.loads(target.read_text());data['scale']=scale
    if actor == 'breakable_box': data['nodes'][0]['meshes']=['breakable_box_seg8_dl_08012D48']
    target.write_text(json.dumps(data,separators=(',',':')))
# Use the same placement exporter for full actor refreshes and placement-only updates.
from extract_bob_placements import extract
src = Path(sys.argv[1])
(namespace['out'] / 'placements.json').write_text(json.dumps(extract(src), separators=(',', ':')) + '\n')

namespace['export']('king_bobomb','king_bobomb_geo',True)
namespace['export']('koopa_flag','koopa_flag_geo',True)
namespace['export']('chain_chomp','chain_chomp_geo',True)
chomp_path = namespace['out']/'chain_chomp.json'
chomp_data = json.loads(chomp_path.read_text()); chomp_data['scale'] = 0.5
chomp_path.write_text(json.dumps(chomp_data, separators=(',', ':')))
namespace['export']('bobomb','bobomb_buddy_geo',True)
buddy_path = namespace['out']/'bobomb.json'
buddy_data = json.loads(buddy_path.read_text()); buddy_data['scale'] = 0.375
buddy_path.write_text(json.dumps(buddy_data, separators=(',', ':')))

king_path=namespace['out']/'king_bobomb.json'
king=json.loads(king_path.read_text());animations=[]
for name in re.findall(r'&(\w+)',(src/'actors/king_bobomb/anims/table.inc.c').read_text()):
    text=next(p.read_text() for p in (src/'actors/king_bobomb/anims').glob('anim*.inc.c') if re.search(r'\b'+name+r'\s*=',p.read_text()))
    arrays={n:namespace['nums'](b) for n,b in re.findall(r'(\w+)\[\]\s*=\s*\{(.*?)\n\};',text,re.S)}
    body=re.search(r'\b'+name+r'\s*=\s*\{(.*?)\};',text,re.S)[1]
    refs=re.findall(r'\b\w*(?:animvalue|animindex)\w*\b',body)
    header = namespace['nums'](body.split('ANIMINDEX')[0])
    animations.append({'frames':header[4], 'loop':not bool(header[0] & 1), 'values':[v-65536 if v>=32768 else v for v in arrays[refs[-2]]], 'indices':arrays[refs[-1]]})
king['animations']=animations
king_path.write_text(json.dumps(king,separators=(',',':')))

# GEO_BILLBOARD resets rotation and inherited GEO_SCALE in SM64's renderer.
for actor in ['king_bobomb', 'bobomb', 'mushroom_1up', 'bowling_ball', 'chain_ball']:
    target = namespace['out'] / (actor + '.json')
    data = json.loads(target.read_text())
    billboards = []
    depth = 0
    billboard_depths = []
    pending = False
    for command, args in re.findall(r'(GEO_\w+)\((.*?)\)', geo_source(src, actor), re.S):
        if command == 'GEO_BILLBOARD':
            pending = True
        elif command == 'GEO_OPEN_NODE':
            depth += 1
            if pending:
                billboard_depths.append(depth)
                pending = False
        elif command == 'GEO_CLOSE_NODE':
            if billboard_depths and billboard_depths[-1] == depth:
                billboard_depths.pop()
            depth -= 1
        elif command == 'GEO_DISPLAY_LIST' and billboard_depths:
            billboards.append(args.split(',')[-1].strip())
    if actor in ['mushroom_1up', 'bowling_ball', 'chain_ball']:
        billboards = data['nodes'][0]['meshes']  # BILLBOARD() in behavior_data.c
    data['billboards'] = billboards
    data['billboard_scale'] = 2.6 if actor == 'bowling_ball' else (2.0 if actor == 'chain_ball' else 1.0)
    target.write_text(json.dumps(data, separators=(',', ':')))

# Export collision rather than approximating the meshes with unrelated boxes.
collisions = {}
for name, relative in [('sign', 'actors/wooden_signpost/collision.inc.c'), ('box', 'actors/breakable_box/collision.inc.c'), ('grill', 'levels/bob/grate_door/collision.inc.c'), ('cannon_lid', 'actors/cannon_lid/collision.inc.c')]:
    text = (src/relative).read_text()
    vertices = [[int(n) for n in args.split(',')] for args in re.findall(r'COL_VERTEX\((.*?)\)', text)]
    triangles = [[int(n) for n in args.split(',')] for args in re.findall(r'COL_TRI\((.*?)\)', text)]
    collisions[name] = dict(vertices=vertices, triangles=triangles)
(namespace['out'] / 'collision.json').write_text(json.dumps(collisions, separators=(',', ':')) + '\n')
