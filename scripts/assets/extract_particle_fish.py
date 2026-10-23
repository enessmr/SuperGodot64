#!/usr/bin/env python3
"""Extract the rare shallow-water fish mesh and animation from an SM64 decomp.
Usage: python scripts/assets/extract_particle_fish.py /path/to/sm64
The resulting GDScript is standalone; the decomp is only needed to regenerate it.
"""
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
project = Path(__file__).resolve().parents[2]
model = (source / 'actors/blue_fish/model.inc.c').read_text()
anim = (source / 'actors/blue_fish/anims/anim_0301C298.inc.c').read_text()

def array(text, name):
    return re.search(r'\b' + name + r'\[\]\s*=\s*\{(.*?)\};', text, re.S)[1]

out = ['extends RefCounted', '## Generated from actors/blue_fish model and animation; see scripts/assets/extract_particle_fish.py.']
for name, address, dl in [('BODY','0301BDE0','0301BEC0'),('TAIL','0301C018','0301C0A8')]:
    rows = re.findall(r'\{\{\{\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\},\s*0,\s*\{\s*(-?\d+),\s*(-?\d+)\}', array(model, 'blue_fish_seg3_vertex_' + address))
    verts = ', '.join('Vector3(%s, %s, %s)' % row[:3] for row in rows)
    uvs = ', '.join('Vector2(%s / 1024.0, %s / 1024.0)' % row[3:] for row in rows)
    indices = []
    for call in re.findall(r'gsSP[12]Triangles?\((.*?)\)', array(model, 'blue_fish_seg3_dl_' + dl)):
        nums = [int(x.strip(), 0) for x in call.split(',')]
        indices.extend(nums[:3]); indices.extend(nums[4:7])
    out += [f'const {name}_VERTICES := [{verts}]',f'const {name}_UVS := [{uvs}]', f'const {name}_INDICES := {indices}']
values=[int(x,16) for x in re.findall(r'0x[0-9A-Fa-f]+',array(anim,'blue_fish_seg3_animvalue_0301C1B0'))]
values=[v-65536 if v>=32768 else v for v in values]
out += [f'const VALUES := {values}']
out += ['''
static func mesh(tail: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array(TAIL_VERTICES if tail else BODY_VERTICES)
	for i in vertices.size(): vertices[i] *= 0.25 / LibSM64.scale_factor
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(TAIL_UVS if tail else BODY_UVS)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(TAIL_INDICES if tail else BODY_INDICES)
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

static func pose(visual: MeshInstance3D, age: float, at: Vector3, yaw: float) -> void:
	var frame := int(floorf(age)) % 30
	var next := (frame + 1) % 30
	var fraction := age - floorf(age)
	var root := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, float(VALUES[31]) * TAU / 65536.0)
	var body := Basis(Vector3.BACK, lerp_angle(float(VALUES[62 + frame]) * TAU / 65536.0, float(VALUES[62 + next]) * TAU / 65536.0, fraction))
	visual.basis = root * body
	visual.position = at + root * Vector3(lerpf(float(VALUES[1 + frame]), float(VALUES[1 + next]), fraction) - 16, 0, 0) * 0.25 / LibSM64.scale_factor
	if visual.get_child_count() > 0:
		var tail := visual.get_child(0) as Node3D
		tail.position.x = 97.0 * 0.25 / LibSM64.scale_factor
		tail.rotation.z = lerp_angle(float(VALUES[32 + frame]) * TAU / 65536.0, float(VALUES[32 + next]) * TAU / 65536.0, fraction)
''']
(project/'assets/particles/shallow_water_fish.gd').write_text('\n'.join(out)+'\n')
