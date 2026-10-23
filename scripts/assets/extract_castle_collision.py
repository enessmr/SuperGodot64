#!/usr/bin/env python3
"""Extract castle grounds collision, retaining surface types and force values."""
from pathlib import Path
import json
import re
import sys

source = Path(sys.argv[1])
text = (source / "levels/castle_grounds/areas/1/collision.inc.c").read_text()
definitions = dict(re.findall(r"#define\s+(SURFACE_\w+)\s+(0x[0-9A-Fa-f]+)", (source / "include/surface_terrains.h").read_text()))
vertices = [[int(n.strip(), 0) for n in args.split(",")] for args in re.findall(r"COL_VERTEX\(([^)]+)\)", text)]
triangles = []
surface = None
remaining = 0
for command, args in re.findall(r"(COL_TRI_INIT|COL_TRI_SPECIAL|COL_TRI)\(([^)]+)\)", text):
    parts = [part.strip() for part in args.split(",")]
    if command == "COL_TRI_INIT":
        assert remaining == 0
        surface = int(definitions[parts[0]], 0)
        remaining = int(parts[1], 0)
    else:
        indices = [int(n, 0) for n in parts]
        assert all(0 <= n < len(vertices) for n in indices[:3])
        triangles.append([surface, indices[3] if len(indices) == 4 else 0, *indices[:3]])
        remaining -= 1
assert remaining == 0
water_boxes = [[int(n.strip(), 0) for n in args.split(",")] for args in re.findall(r"COL_WATER_BOX\(([^)]+)\)", text)]
target = Path(__file__).resolve().parents[2] / "assets/castle_collision.json"
target.write_text(json.dumps({"vertices": vertices, "triangles": triangles, "water_boxes": water_boxes}, separators=(",", ":")) + "\n")
print(f"Castle collision: {len(vertices)} vertices, {len(triangles)} triangles")
