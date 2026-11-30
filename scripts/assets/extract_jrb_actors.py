#!/usr/bin/env python3
"""Export JRB actor display lists and textures from the local SM64 source."""
from pathlib import Path
import json
import re
import sys

base = Path(__file__).resolve().parents[2]
source = Path(sys.argv[1])
target = base / "assets/jrb_actors"
target.mkdir(exist_ok=True)
reader = (base / "scripts/assets/extract_new_game_intro.py").read_text()
reader = reader.replace(
    "out=Path(__file__).resolve().parents[2]/'assets/new_game_intro'",
    "out=Path(__file__).resolve().parents[2]/'assets/jrb_actors'",
)
reader = reader.replace("'texture':'','on':False", "'texture':'','lit':True,'on':False")
reader = reader.replace(
    "elif command=='gsDPSetTextureImage':",
    """elif command=='gsDPLoadTextureBlock':
     state['texture']=args[0]
     state['wrap_s']='G_TX_CLAMP' not in args[7];state['wrap_t']='G_TX_CLAMP' not in args[6]
    elif command in ['gsSPClearGeometryMode','gsSPSetGeometryMode'] and 'G_LIGHTING' in args[0]:
     state['lit']=command=='gsSPSetGeometryMode'
    elif command=='gsDPSetTextureImage':""",
)
reader = reader.replace("tuple(state['ambient']),state['wrap_s']", "tuple(state['ambient']),state['lit'],state['wrap_s']")
reader = reader.replace("{'texture':texture[0] if texture else ''", "{'unlit':not state['lit'],'texture':texture[0] if texture else ''")
reader = reader.replace("stack.pop();last=stack[-1]", "stack.pop() if len(stack)>1 else None;last=stack[-1]")
reader = reader.replace("(src/f'actors/{actor}/model.inc.c').read_text()", "_model_source(src, actor)")
reader = reader.replace("(src/f'actors/{actor}/geo.inc.c').read_text()", "_geo_source(src, actor)")

def model_source(src, actor):
    if actor == "jrb_inside_ship":
        return "\n".join((src / path).read_text() for path in [
            "bin/water.c", "levels/jrb/areas/2/1/model.inc.c",
            "levels/jrb/areas/2/2/model.inc.c", "levels/jrb/areas/2/3/model.inc.c",
        ])
    folder = "treasure_chest" if actor.startswith("treasure_chest_") else actor
    return (src / f"actors/{folder}/model.inc.c").read_text()

def geo_source(src, actor):
    if actor == "jrb_inside_ship":
        return (src / "levels/jrb/areas/2/geo.inc.c").read_text()
    folder = "treasure_chest" if actor.startswith("treasure_chest_") else actor
    return (src / f"actors/{folder}/geo.inc.c").read_text()

namespace = {"__file__": str(base / "scripts/assets/extract_new_game_intro.py"), "sys": sys,
             "_model_source": model_source, "_geo_source": geo_source}
exec(reader.split("export('peach'")[0], namespace)
for actor, geo in [
    ("blue_fish", "fish_geo"),
    ("clam_shell", "clam_shell_geo"),
    ("seaweed", "seaweed_geo"),
    ("unagi", "unagi_geo"),
]:
    namespace["export"](actor, geo, True)
for actor, geo in [
    ("treasure_chest_base", "treasure_chest_base_geo"),
    ("treasure_chest_lid", "treasure_chest_lid_geo"),
]:
    namespace["export"](actor, geo, False)
namespace["export"]("jrb_inside_ship", "jrb_geo_000AFC", False)

# The clam uses one animation to snap shut and another to reopen. Keep both.
clam_path = target / "clam_shell.json"
clam = json.loads(clam_path.read_text())
clam_animations = []
for name in re.findall(r"&(\w+)", (source / "actors/clam_shell/anims/table.inc.c").read_text()):
    animation_source = next(
        path.read_text() for path in (source / "actors/clam_shell/anims").glob("anim*.inc.c")
        if re.search(r"\b" + name + r"\s*=", path.read_text())
    )
    arrays = {
        key: namespace["nums"](body)
        for key, body in re.findall(r"(\w+)\[\]\s*=\s*\{(.*?)\n\};", animation_source, re.S)
    }
    body = re.search(r"\b" + name + r"\s*=\s*\{(.*?)\};", animation_source, re.S)[1]
    refs = re.findall(r"\b\w*(?:animvalue|animindex)\w*\b", body)
    values = [value - 65536 if value >= 32768 else value for value in arrays[refs[-2]]]
    clam_animations.append({
        "frames": namespace["nums"](body.split("ANIMINDEX")[0])[4],
        "loop": False,
        "values": values,
        "indices": arrays[refs[-1]],
    })
clam["animations"] = clam_animations
clam_path.write_text(json.dumps(clam, separators=(",", ":")))
