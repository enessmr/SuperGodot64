# Castle grounds environment

The exterior creates `CastleWater` and `CastlePopulation` under
`castleSCALEVERTEX` at scene startup. Their metre coordinates share the castle
model's transform. The imported water snapshots are hidden, and authored empty
object placeholders are supplemented at runtime.

Source files in the local SM64 decomp:

- `levels/castle_grounds/areas/1/movtext.inc.c` and `src/game/moving_texture.c`:
  moat/lake rotating UVs, opposite vertex winding, 20/15 angle units per native
  tick, repeat scales 15/10, alpha 150; waterfall's 15 vertices, 17 triangles,
  alpha 180, and S offset of 70/1024 per tick. The shader quantizes sine-table
  angles and texture-coordinate integers, then blends consecutive samples.
- `water_mist.inc.c` and `bhvWaterMist2`: nine persistent horizontal 10.5-metre
  patches, water height plus 20 units, X/Z jitter spanning 150 units, and
  opacity 200..249. Render96's object interpolation helper smooths positions.
  These are the original waterfall mist effects, rather than an added generic
  particle emitter.
- `script.c`, `macro.inc.c`, and collision special objects: four sign dialogs,
  three roof 1-Ups, a tree/pole 1-Up, two hidden-life triggers and their reward,
  two coins, the cap box, cannon, 26 climbable trees, twelve butterflies, two
  rewarding butterfly-triplet spawners, three bird flocks and chirp sources,
  a twenty-fish lake school, and Yoshi's 120-star reward.
- `areas/1/7/collision.inc.c` and `areas/1/8/collision.inc.c`: original grille
  collision, including current forces. The moat grille disappears with
  `SaveManager.active_save.moat_drained`; the cannon grille disappears at 120
  stars. The moat warp is a non-solid trigger at (-3379,-815,-2025), so the
  undrained grille blocks entry. This supersedes the earlier raised solid warp
  platform described in `accuracy-audit.md`.

The water service also supplies Mario's water height and the existing splash,
bubble, and wave particle system. Dry ground outside the two water regions
returns no water. Drained water uses the original height -800.

Actor meshes, textures, hierarchy, and all animation clips are extracted from
the decomp. Animation and object poses use the shared Render96 interpolation
rules. Yoshi grants lives every fourth native tick up to 100, enables native
`ACT_SPECIAL_TRIPLE_JUMP`, walks to the departure point, and jumps off the roof.
His departure and special jump reward last until a new game session starts.

Regenerate local assets with:

```
python3 scripts/assets/extract_castle_environment.py /home/lfsuser/sm64
python3 scripts/assets/extract_castle_actors.py /home/lfsuser/sm64
```

Run `castle_environment_regression.tscn` with a temporary `XDG_DATA_HOME` for
the environment, population, save gates, native clocks, wildlife activation,
and reward checks. `castle_environment_visual.tscn` uses an actual renderer and
writes `/tmp/castle-waterfall.png`. Restart a running game to load scene changes.

This work covers the exterior. It does not add the separate interior basement
water-pillar puzzle, nor the ending/credits sequence. The drained-moat save
flag is consumed here; its interior puzzle must set it. Wildlife movement uses
Godot collision queries, so this is not a claim of bit-exact native object
physics across all interactions.
