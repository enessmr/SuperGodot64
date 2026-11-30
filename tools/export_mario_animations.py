"""Export SM64's Mario animation channels for the B3313 Luigi rig.

Usage: python3 tools/export_mario_animations.py /path/to/sm64/assets/anims
"""
import json
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
destination = Path(__file__).resolve().parents[1] / 'assets/characters/b3313_luigi/mario_animations.json'
arrays = {}
animations = {}
for path in sorted(source.glob('anim_*.inc.c')):
    body = path.read_text()
    for name, data in re.findall(r'static const (?:u16|s16)\s+(\w+)\[\]\s*=\s*\{(.*?)\};', body, re.S):
        arrays[name] = [int(value, 0) for value in re.findall(r'0x[0-9A-Fa-f]+|(?<!\w)-?\d+', data)]
    for name, data in re.findall(r'static const struct Animation\s+(anim_[0-9A-Fa-f]{2})\[\]\s*=\s*\{(.*?)\};', body, re.S):
        fields = [field.strip() for field in data.split(',') if field.strip()]
        if len(fields) < 8:
            raise ValueError(f'Unexpected header for {name}')
        animations[int(name[5:], 16)] = (int(fields[0], 0), int(fields[4], 0), fields[6], fields[7])
missing = sorted(set(range(0xD1)) - animations.keys())
if missing:
    raise ValueError(f'Missing Mario animations: {missing}')
result = {}
for number, (flags, frames, values_name, indices_name) in sorted(animations.items()):
    indices = arrays[indices_name]
    values = [v - 65536 if v >= 32768 else v for v in arrays[values_name]]
    if len(indices) != 126:
        raise ValueError(f'Animation {number:02X} has {len(indices)} index entries, expected 126')
    result[str(number)] = [flags, frames, indices, values]
destination.write_text(json.dumps(result, separators=(',', ':')) + '\n')
print(f'Wrote {len(result)} animations to {destination} ({destination.stat().st_size} bytes)')
