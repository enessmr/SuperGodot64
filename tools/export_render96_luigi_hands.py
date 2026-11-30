import pathlib
import re
import sys

if len(sys.argv) != 2:
    raise SystemExit('Usage: export_render96_luigi_hands.py PATH_TO_RENDER96')
RENDER96 = pathlib.Path(sys.argv[1])
SOURCE = (RENDER96 / 'actors/luigi/model.inc.c').read_text()
TARGET = pathlib.Path(__file__).resolve().parents[1] / 'assets/characters/coopdx_luigi/hands'
TARGET.mkdir(parents=True, exist_ok=True)
NAMES = {
    'left_fist': 'luigi_000_displaylist_003_left_hand_mesh',
    'right_fist': 'luigi_000_displaylist_004_right_hand_mesh',
    'left_open': 'luigi_002_switch_option_left_hand_open_mesh',
    'right_open': 'luigi_002_switch_option_right_hand_open_mesh',
    'left_peace': 'luigi_004_switch_option_left_hand_peace_mesh',
}


def extract(name):
    vertices = []
    for part, body in re.findall(r'Vtx\s+' + re.escape(name) + r'_vtx_(\d+)\[\d+\]\s*=\s*\{(.*?)\n\};', SOURCE, re.S):
        part = int(part)
        for x, y, z, u, v, nx, ny, nz in re.findall(
            r'\{\{\{\s*(-?\d+)\s*,\s*(-?\d+)\s*,\s*(-?\d+)\s*\},\s*0,\s*\{\s*(-?\d+)\s*,\s*(-?\d+)\s*\},\s*\{\s*0x([0-9A-Fa-f]+)\s*,\s*0x([0-9A-Fa-f]+)\s*,\s*0x([0-9A-Fa-f]+)',
            body,
        ):
            normal = [int(c, 16) for c in (nx, ny, nz)]
            normal = [c - 256 if c > 127 else c for c in normal]
            vertices.append(((int(x), int(y), int(z)), (int(u), int(v)), normal))
    assert vertices, name
    blocks = re.findall(r'Gfx\s+' + re.escape(name) + r'_tri_\d+\[\]\s*=\s*\{(.*?)\n\};', SOURCE, re.S)
    assert len(blocks) == 1, name
    base = 0
    faces = []
    for line in blocks[0].splitlines():
        load = re.search(r'gsSPVertex\(' + re.escape(name) + r'_vtx_\d+\s*\+\s*(\d+),', line)
        if load:
            base = int(load.group(1))
        tri = re.search(r'gsSP1Triangle\((\d+),\s*(\d+),\s*(\d+),', line)
        if tri:
            faces.append([base + int(tri.group(i)) for i in (1, 2, 3)])
        two = re.search(r'gsSP2Triangles\((\d+),\s*(\d+),\s*(\d+),\s*\d+,\s*(\d+),\s*(\d+),\s*(\d+),', line)
        if two:
            faces.extend([[base + int(two.group(i)) for i in (1, 2, 3)], [base + int(two.group(i)) for i in (4, 5, 6)]])
    assert faces and max(max(face) for face in faces) < len(vertices), name
    return vertices, faces


for short, name in NAMES.items():
    vertices, faces = extract(name)
    out = ['# Render96ex Luigi hand geometry, scaled at runtime to the CoopDX skeleton', 'o ' + short]
    for (x, y, z), uv, normal in vertices:
        out.append(f'v {x} {y} {z}')
    for position, (u, v), normal in vertices:
        out.append(f'vt {u / 1024:.6f} {1 - v / 1024:.6f}')
    for position, uv, (x, y, z) in vertices:
        out.append(f'vn {x / 127:.6f} {y / 127:.6f} {z / 127:.6f}')
    for face in faces:
        out.append('f ' + ' '.join(f'{i + 1}/{i + 1}/{i + 1}' for i in face))
    (TARGET / (short + '.obj')).write_text('\n'.join(out) + '\n')
    print(short, len(vertices), len(faces))
