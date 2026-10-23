# Exclamation boxes

The shared box implementation uses `src/game/behaviors/exclamation_box.inc.c`
from the local SM64 decomp. Yellow and cap boxes require an attack, upward
head hit, shell hit, or ground pound. Walking close to one does not open it.
Native and Godot collision are removed when hit and restored when a cap box
respawns. Existing mesh transforms are retained.

The box follows action 3 for eight 30 Hz ticks, starting at velocity 30 and
gravity -8. Its sine-driven squash and graphic offset match the original
formulas. Contents spawn on the next action tick at the logical position,
40 SM64 units above the original box, independently of the graphic offset.
Cap boxes wait until their action timer exceeds 300 before returning.

Box stars use `bhvSpawnedStar` in `sparkle_spawn_star.inc.c`, whose second
behavior byte is 1. This makes them vertical stars with their home at their
spawn point. `YellowBoxStarLocation` is therefore not a destination for them.
The first arc starts with velocity 50 and gravity -4, then the second uses
velocity 20 and gravity -1 with the original downward velocity limit. The
state tests run before movement, matching the decomp. Collection waits until
the sequence finishes. An existing `YellowBoxStar` retains its exported ID;
a dynamically created star uses the box's `star_id`. Previously collected
stars use the existing transparent star mesh. Visual interpolation follows
the 30 Hz simulation.

The native object cutscene and time-stop APIs are unavailable to Godot objects.
The port pauses Mario during the flight and restores his prior play mode when
the star settles or the motion node is removed. It does not reproduce the
native camera cutscene. Cap loot uses the gravity, terminal velocity, bounce
threshold, near-floor friction/slope acceleration, spin, landing squash and
flicker timers from `cap.inc.c` and `obj_behaviors.c`. Godot raycasts supply
ground/wall contacts; native water and quicksand behavior is not reproduced.
1-Up movement remains an adaptation rather than a full native behavior port.
Cap pickup is disabled through timer 20 and cap boxes release physical loot
rather than immediately granting a cap. Cap model scale is the original
`GEO_SCALE(..., 16384)` factor of 0.25; the inverted wing/metal exports are
corrected with a 180-degree X rotation. Rendering interpolates independent
30 Hz simulation snapshots, including the cap's spin and landing squash.

`ExclamationBoxSpawnableObjects` supports one, three, or ten coins, 1-Ups,
stars, shells, and the existing custom Bob-Omb choice. No level placement or
star destination markers need to move.

Verification: `godot --headless --path /mnt/nvme/SuperGodot64 res://tests/box_behavior_regression.tscn`.
