# Star collection and BOB painting exit

Bob-omb Battlefield returns mission stars through the castle's fixed
`BOBSuccess` marker. The position comes from castle warp node 0x32 in
`levels/castle_inside/script.c`: (-5422, 717, -461), expressed in the
imported castle's axes and meters. The recorded painting-entry pose no
longer determines this return's position or direction, including when
running BOB directly.

The castle includes an invisible floor behind the BOB painting at height
307, covering the original exit pocket and its connection to the room.
The imported castle lacked this backing floor. Native Mario stops executing
actions without a floor below him, so a warp into this pocket otherwise
stalls `ACT_EXIT_AIRBORNE`. The floor registers with both collision systems.

Collection retains the native dance clock: the wipe begins at tick 80 and
the scene return happens at tick 112. Painting returns start at rest and
use the native action's 16-tick delay, backward speed of 32 units per tick,
and landing detection. Lives are preserved. No-exit stars retain their
existing return to gameplay within the course.
Dialogue cannot take over Mario during collection; doing so would replace
the native dance action and leave its exit clock permanently stalled.

Collection sparkles spawn on dance ticks 1 through 35, fall 15 units each
tick, and expire after 13 ticks, following `celebration_star.inc.c`.
The painting ejection also emits a sparkle trail. Both effects advance
on Mario's simulation signal and avoid gameplay RNG and wall-clock timers.

Run with separate temporary save directories:

```
XDG_DATA_HOME=/tmp/bob-star-exit godot --headless --path . --audio-driver Dummy tests/bob_star_exit_regression.tscn
XDG_DATA_HOME=/tmp/star-collection godot --headless --path . --audio-driver Dummy tests/star_collection_regression.tscn
```
