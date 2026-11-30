# CoopDX Luigi

`luigi.glb` was exported from `Luigi Coop Model Template.blend` in the
[Coop Deluxe character-template repository](https://github.com/coop-deluxe/character-template)
at commit `58149f1`. The mesh and armature are based on the playable Luigi model
in [sm64coopdx](https://github.com/coop-deluxe/sm64coopdx/tree/main/actors/luigi)
at commit `8cd6e59`.

The glTF export keeps the template's 209 numbered Mario animation actions and
uses simplified Godot-compatible materials. The playable and courtyard Luigi
visuals load this export. Luigi's unlock ritual and Render96ex audio remain in
`assets/characters/b3313_luigi`.

The alternate fist, open, and peace hand meshes in `hands/` were generated
from `actors/luigi/model.inc.c` in the local
[Render96ex source](https://github.com/Render96/Render96ex), with its matching
hand textures. `tools/export_render96_luigi_hands.py` regenerates the OBJ files.

To regenerate the GLB, open the template in Blender 5 and run
`tools/export_coopdx_luigi.py` with `--python`.
