#!/usr/bin/env python3
"""Extract castle grounds moving textures and placements from the local decomp."""
from pathlib import Path
import json
import re
import shutil
import sys

src = Path(sys.argv[1])
out = Path(__file__).resolve().parents[2] / "assets/castle_environment"
out.mkdir(exist_ok=True)
area = src / "levels/castle_grounds/areas/1"
text = (area / "movtext.inc.c").read_text()
def numbers(args):
    return [int(x.strip(), 0) for x in args.split(",")]
quads = []
for name, body in re.findall(r'static Movtex (\w+)\[\] = \{(.*?)\};', text, re.S):
    quads.append(dict(name=name, speed=int(re.search(r'MOV_TEX_ROT_SPEED\(\s*(\d+)', body)[1]),
                      scale=int(re.search(r'MOV_TEX_ROT_SCALE\(\s*(\d+)', body)[1]),
                      clockwise='ROTATE_COUNTER_CLOCKWISE' not in body,
                      points=[numbers(a) for a in re.findall(r'MOV_TEX_4_BOX_TRIS\(([^)]+)\)', body)]))
vertices = [numbers(a) for a in re.findall(r'MOV_TEX_TRIS\(([^)]+)\)', text)]
triangles = []
for command, args in re.findall(r'(gsSP2Triangles|gsSP1Triangle)\(([^)]+)\)', text):
    nums = numbers(args)
    triangles.append(nums[:3])
    if command == 'gsSP2Triangles': triangles.append(nums[4:7])
def args(line):
    clean = re.sub(r'/\*.*?\*/', '', line)
    return [x.strip() for x in clean[clean.index('(')+1:clean.rindex(')')].split(',')]
objects = []
for line in (src / 'levels/castle_grounds/script.c').read_text().splitlines():
    if re.match(r'\s*OBJECT\(', line):
        a = args(line)
        objects.append(dict(model=a[0], position=list(map(int,a[1:4])), angles=list(map(int,a[4:7])), parameter=a[7], behavior=a[8]))
macros = []
for line in (area / 'macro.inc.c').read_text().splitlines():
    if 'MACRO_OBJECT' in line and 'MACRO_OBJECT_END' not in line:
        a=args(line)
        macros.append(dict(preset=a[0], yaw=int(a[1]), position=list(map(int,a[2:5])), parameter=a[5] if len(a)>5 else '0'))
specials = []
for line in (area / 'collision.inc.c').read_text().splitlines():
    if 'SPECIAL_OBJECT' in line:
        a=args(line)
        specials.append(dict(preset=a[0],position=list(map(int,a[1:4]))))
data=dict(quads=quads, waterfall_vertices=vertices, waterfall_triangles=triangles, waterfall_speed=70, objects=objects, macros=macros, specials=specials)
definitions = dict(re.findall(r'#define\s+(SURFACE_\w+)\s+(0x[0-9A-Fa-f]+)',(src/'include/surface_terrains.h').read_text()))
grilles = {}
for name, folder in [('moat','7'),('cannon','8')]:
    collision = (area/folder/'collision.inc.c').read_text()
    verts = [numbers(a) for a in re.findall(r'COL_VERTEX\(([^)]+)\)',collision)]
    triangles = []
    surface = 0
    for command, args in re.findall(r'(COL_TRI_INIT|COL_TRI_SPECIAL|COL_TRI)\(([^)]+)\)',collision):
        if command == 'COL_TRI_INIT': surface = int(definitions[args.split(',')[0].strip()],0)
        else:
            a=numbers(args)
            triangles.append([surface,a[3] if len(a)>3 else 0,*a[:3]])
    grilles[name] = dict(vertices=verts,triangles=triangles)
data['grilles'] = grilles
(out/'environment.json').write_text(json.dumps(data,separators=(',',':'))+'\n')
shutil.copy2(src/'textures/segment2/segment2.11C58.rgba16.png', out/'water.rgba16.png')
shutil.copy2(src/'actors/mist/mist.ia16.png', out/'mist.ia16.png')
print(f'Castle environment: {len(quads)} water regions, {len(data["waterfall_triangles"])} waterfall triangles, {len(objects)} objects, {len(macros)} macros')
