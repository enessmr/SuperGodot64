#!/usr/bin/env python3
"""Export Goddard dynlists, weights and original animation samples, without resampling."""
import argparse, json, re
from pathlib import Path


def export(source, output):
    files = list((source / 'src/goddard/dynlists').glob('*.c'))
    clean = lambda s: re.sub(r'/\*.*?\*/|//[^\n]*', '', s, flags=re.S)
    texts = {p.name: clean(p.read_text()) for p in files}
    arrays, infos, lists = {}, {}, {}
    for s in texts.values():
        for name, width, body in re.findall(r'(?:s16|u16)\s+(\w+)\[\]\[(\d+)\]\s*=\s*\{(.*?)\n\};', s, re.S):
            arrays[name] = [[int(x.strip(), 0) for x in row.split(',') if x.strip()] for row in re.findall(r'\{([^{}]+)\}', body)]
        for name, body in re.findall(r'struct AnimDataInfo\s+(\w+)\[\d*\]\s*=\s*\{(.*?)\n\};', s, re.S):
            infos[name] = [[typ, arrays.get(data)] for typ, data in re.findall(r'ARRAY_COUNT\(\w+\),\s*(\w+),\s*(\w+)', body)]
        for name, body in re.findall(r'struct DynList\s+(\w+)\[\d*\]\s*=\s*\{(.*?)\n\};', s, re.S):
            lists[name] = body
    # Empty sequence slots are meaningful: several joints stay at rest in
    # the dizzy sequence. Keep their indices rather than reusing sequence 0.
    for s in texts.values():
        for name, body in re.findall(r'struct AnimDataInfo\s+(\w+)\[\d*\]\s*=\s*\{(.*?)\n\};', s, re.S):
            entries = re.findall(r'\{\s*(?:ARRAY_COUNT\(\w+\)|0),\s*(GD_ANIM_\w+),\s*(\w+)\s*\}', body)
            infos[name] = [[typ, [] if data == 'NULL' else arrays[data]] for typ, data in entries]
    all_text = '\n'.join(texts.values())
    refs = dict(re.findall(r'struct Gd(?:Vtx|Face)Data\s+(\w+)\s*=\s*\{\s*ARRAY_COUNT\(\w+\),\s*0x1,\s*(\w+)', all_text))
    shapes = {}
    for name, body in lists.items():
        if not name.endswith('_shape'): continue
        pointers = re.findall(r'LinkWithPtr\(&?(\w+)\)', body)
        shape_name = re.search(r'MakeDynObj\(D_SHAPE,\s*(\w+)\)', body)
        if not shape_name or len(pointers) < 2: continue
        colors = [list(map(float, rgb.split(','))) for rgb in re.findall(r'SetDiffuse\(([^)]+)\)', body)]
        shapes[shape_name[1]] = {'vertices': arrays[refs[pointers[0]]], 'faces': arrays[refs[pointers[1]]], 'colors': colors}
    nodes, groups, animations = {}, {}, {}
    current = None
    joint_parent = None
    skin_shape = None
    for command, raw in re.findall(r'(\w+)\(([^()]*)\)', lists['dynlist_mario_master']):
        args = [a.strip() for a in raw.split(',')]
        if command == 'MakeDynObj':
            typ, name = args
            current = {'name': name, 'type': typ, 'parent': '', 'pos': [0,0,0], 'rot': [0,0,0], 'scale': [1,1,1], 'weights': []}
            nodes[name] = current
        elif command == 'MakeNetWithSubGroup':
            name = args[0]
            current = {'name': name, 'type': 'D_NET', 'parent': '', 'pos': [0,0,0], 'rot': [0,0,0], 'scale': [1,1,1], 'weights': []}
            nodes[name] = current
            joint_parent = name
        elif command == 'MakeAttachedJoint':
            name = args[0]
            current = {'name': name, 'type': 'D_JOINT', 'parent': joint_parent, 'pos': [0,0,0], 'rot': [0,0,0], 'scale': [1,1,1], 'weights': [], 'skin': skin_shape}
            nodes[name] = current
            joint_parent = name
        elif current is not None:
            if command == 'AttachTo': current['parent'] = args[1]
            elif command in ('SetRotation','SetAttachOffset','SetScale'):
                current[{'SetRotation':'rot','SetAttachOffset':'pos','SetScale':'scale'}[command]] = list(map(float,args))
            elif command == 'SetSkinShape': skin_shape = args[0]
            elif command == 'SetShapePtrPtr': current['sprite'] = args[0].lstrip('&')
            elif command == 'SetShapePtr': current['shape'] = args[0]
            elif command == 'SetSkinWeight': current['weights'].append([int(args[0]), float(args[1])/100])
            elif command == 'LinkWithPtr': groups[current['name']] = args[0].lstrip('&')
            elif command == 'SetNodeGroup': current['data_group'] = args[0]
            elif command == 'LinkWith' and current['type'] == 'D_ANIMATOR':
                animations[args[0]] = infos[groups[current['data_group']]]
    kept = [n for n in nodes.values() if n['type'] in ('D_NET','D_JOINT','D_LIGHT')]
    for n in kept:
        if n['name'] in animations: n['animation'] = animations[n['name']]
    output.write_text(json.dumps({'shapes':shapes,'nodes':kept}, separators=(',',':')))
    print(f'{len(shapes)} shapes, {len(kept)} nets/joints, {len(animations)} original animation tracks -> {output}')

if __name__ == '__main__':
    parser=argparse.ArgumentParser(); parser.add_argument('decomp',type=Path); parser.add_argument('output',type=Path)
    args=parser.parse_args(); export(args.decomp,args.output)
