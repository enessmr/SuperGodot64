#!/usr/bin/env python3
"""Export the castle flag using the shared native display-list decoder."""
from pathlib import Path
import json

base = Path(__file__).resolve().parents[2]
reader_path = base / "scripts/assets/extract_new_game_intro.py"
reader = reader_path.read_text().split("export('peach'")[0]
reader = reader.replace("stack.pop();last=stack[-1]", "stack.pop() if len(stack)>1 else None;last=stack[-1]")
reader = reader.replace("actors/{actor}/model.inc.c", "levels/castle_grounds/areas/1/11/model.inc.c")
reader = reader.replace("actors/{actor}/geo.inc.c", "levels/castle_grounds/areas/1/11/geo.inc.c")
reader = reader.replace("actors/{actor}/anims/table.inc.c", "levels/castle_grounds/areas/1/11/anim.inc.c")
reader = reader.replace("actors/{actor}/anims", "levels/castle_grounds/areas/1/11")
namespace = {"__file__": str(reader_path)}
exec(reader, namespace)
namespace["out"] = base / "assets/castle_flag"
namespace["out"].mkdir(exist_ok=True)
namespace["export"]("castle_flag", "castle_grounds_geo_000660")
target = namespace["out"] / "castle_flag.json"
data = json.loads(target.read_text())
data["scale"] = 24576 / 65536  # GEO_SCALE
target.write_text(json.dumps(data, separators=(",", ":")) + "\n")
