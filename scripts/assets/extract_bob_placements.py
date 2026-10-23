#!/usr/bin/env python3
"""Export BoB placements without regenerating actor meshes (local SM64 decomp)."""
import argparse
import json
import re
from pathlib import Path


def extract(source):
    def arguments(line):
        clean = re.sub(r'/\*.*?\*/', '', line)
        return [part.strip() for part in clean[clean.index('(') + 1:clean.rindex(')')].split(',')]

    area = source / 'levels/bob/areas/1'
    macros = []
    for line in (area / 'macro.inc.c').read_text().splitlines():
        if 'MACRO_OBJECT' not in line or 'MACRO_OBJECT_END' in line:
            continue
        args = arguments(line)
        macros.append(dict(preset=args[0], yaw=int(args[1]), position=list(map(int, args[2:5])), parameter=args[5] if len(args) > 5 else '0'))
    specials = []
    for line in (area / 'collision.inc.c').read_text().splitlines():
        if 'SPECIAL_OBJECT(' in line:
            args = arguments(line)
            specials.append(dict(preset=args[0], position=list(map(int, args[1:4]))))
    objects = []
    for line in (source / 'levels/bob/script.c').read_text().splitlines():
        if not re.match(r'\s*OBJECT(?:_WITH_ACTS)?\s*\(', line):
            continue
        args = arguments(line)
        acts = 63 if len(args) == 9 or args[9] == 'ALL_ACTS' else sum(1 << (int(n) - 1) for n in re.findall(r'ACT_(\d)', args[9]))
        objects.append(dict(model=args[0], position=list(map(int, args[1:4])), angles=list(map(int, args[4:7])), parameter=args[7], behavior=args[8], acts=acts))
    paths = {}
    for name, body in re.findall(r'const Trajectory (\w+)\[\] = \{(.*?)\};', (area / 'trajectory.inc.c').read_text(), re.S):
        paths[name] = [[int(n) for n in re.findall(r'-?\d+', args.split('/*pos*/')[-1])] for args in re.findall(r'TRAJECTORY_POS\((.*?)\)', body)]
    return dict(paths=paths, macros=macros, objects=objects, specials=specials)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--output', type=Path, default=Path(__file__).resolve().parents[2] / 'assets/bob_objects/placements.json')
    args = parser.parse_args()
    args.output.write_text(json.dumps(extract(args.source), separators=(',', ':')) + '\n')
