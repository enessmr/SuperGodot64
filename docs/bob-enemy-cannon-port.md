# Battlefield boss, Chain Chomp and cannon corrections

References are the local SM64 decomp's `data/behavior_data.c`, `src/game/interaction.c`, `src/game/behaviors/{king_bobomb,chain_chomp,cannon,cannon_door,water_bomb_cannon}.inc.c`, and the original actor display lists/collision.

## King Bob-omb

The boss cylinder is 100 units in radius and height; Mario adds 37 units of radius and extends 160 units above his feet. Pickup checks use the simulation pose. King's own capture only applies inside his front +/-60-degree cone. Outside that cone, Mario can pick him up while facing him within +/-60 degrees. This permits side and rear pickups and rejects front pickups, out-of-range pickups, airborne dives and attempts to hold two objects.

B input is latched before native Mario can consume it as a punch. A native punch already in progress also attempts pickup. Carrying enters native heavy-object locomotion and observes native `ACT_HEAVY_THROW`; release happens on frame 13 with 20 forward/50 up velocity. Summit landings remove health; off-hill landings trigger a return instead.

Mario escapes the boss's hold with eleven A taps or fresh stick deflections; B does not count. The boss plays his pickup animation, carries Mario, turns toward native yaw zero, and releases him on throw frame 31. A full throw uses native 50/50 forward/up velocity and `ACT_THROWN_FORWARD`; escape uses 10/10 and a 35-tick grab cooldown. Captured movement preserves Mario's interpolation history. Walking away below the summit resets the encounter, health and boss music.

## Chain Chomp

`obj_set_hitbox` scales the 80/160 cylinder by the behavior's scale 2: actual radius/height are 160/320. The display-list scale is GEO_SCALE 0.25 times behavior scale 2, or 0.5. Chain billboards use scale 2 and the 40-unit graphical offset. Bob-omb contact uses the corresponding combined hitboxes.

The source has no wall radius while chained. A Godot solid capsule previously changed the lunge trajectory and caught on the post and terrain. Floor movement now probes the actual terrain, excluding its own post. Wall radius 200 applies after the release wait.

Native turn/lunge timing is tied to the original 20-frame jaw animation. Ground turns use 0x400; airborne turns use 400 and reset the wait timer. Turn hops launch at 10/20 with gravity -4. The aligned delay waits at animation frame zero, then launches at 140/20 with gravity zero. Tether restriction stops the forward lunge, starts the 30-unit recoil, alternates signed chain lengths and approaches recoil to zero by 0.8 units per tick. Normal gravity resumes in the turn state. An object attack instead launches vertically at 300 with gravity -4.

After the post is buried, four randomly signed hops precede the gate lunge. Gate impact reflects and reduces forward velocity; the escape jump begins after landing. Native escape X/Z `(3288,-1770)` converts to Godot `(17.7,32.88)`, correcting the previous opposite destination. Chain activation/unloading follows the 3000/4000-unit distances.

Object motion still uses the Godot terrain/collision adapter. The release camera/NPC-dialog choreography is not a full native camera port.

## Cannons

Models now use exported decomp geometry rather than imported Blender/GLB axes. The source barrel points along local +Y. Base and barrel transforms are assigned in world space, so old upside-down scene roots do not invert them. Native yaw maps to world yaw minus PI/2; barrel pitch rotates +Y toward the firing direction.

`bhvCannon` subtracts 340 units before `SET_HOME`, then defines a 150/150 interaction cylinder. Entry tests therefore use the recessed base position, not the lid height. Mario has to fall into the opening. The lid uses its original two-triangle collision and textured display list. During opening it drops by 0.5 units per tick, then moves along native world +X (Godot +Z). The surface handler is resolved from the containing level so the lid can be unloaded even when packed-scene children initialize before `current_scene` changes.

Water cannons use the original 220/300 cylinder push with `push_by`, avoiding repeated interpolation-resetting teleports. Recoil follows the source muzzle axis; water shots follow the barrel's +Y axis.

## Checks

- `tests/bob_enemy_cannon_regression.tscn`: real native Mario; boss range/facing and actual B pickup, heavy walking/throw timing, cannon yaw/pitch under flipped roots, lid shape/registration/motion, cylinder push, jaw-gated lunges, tether recoil, scaled hitboxes, and actual falls into all five act-1 player-cannon pits.
- `tests/chain_chomp_bob_omb_regression.tscn`: blast/tether response and scaled contact boundaries.
- `tests/chain_chomp_level_regression.tscn`: real battlefield gate destruction and escape.
- `tests/poundable_pole_regression.tscn`, `tests/caps_water_cannon_regression.tscn`, `tests/object_interpolation_regression.tscn`, and `tests/bob_omb_regression.tscn`: surrounding interactions and interpolation.

Native tests run with `XDG_DATA_HOME` under `/tmp`. Physics-space queries in the Bob-omb regression run from physics callbacks; a fixture's explicit home override is applied after its initial floor drop.


## Chain Chomp release cutscene

Burying the post requests the `CUTSCENE_STAR_SPAWN` sequence used by
`chain_chomp_released_trigger_cutscene`. A Godot-owned controller waits for
Mario's stationary/moving dialog eligibility, locks the camera rig, and owns
Mario's native `ACT_WAITING_FOR_DIALOG` pose while the Chomp continues ticking.
The native `usedObj` pointer cannot refer to a Godot object, so the controller
turns Mario toward the Chomp and advances the safe native dialog-wait action.
It does not tick `ACT_READING_NPC_DIALOG` with a missing native NPC pointer.

Following `camera.c`, the eye remains at the saved position and the focus
approaches the Chomp's scaled hitbox top with factor 0.1 each native tick.
The Chomp performs the original wait, four hops, gate break and escape. Its
landing starts the fifteen-tick return shot, then normal Mario/Lakitu control
resumes from the saved view. Interruption frees the same ownership and prevents
a second object from taking over an active cutscene.

`tests/chain_chomp_level_regression.tscn` checks the full sequence on real
battlefield terrain, action eligibility, held movement input, camera focus,
gate collision removal, return timing, and interrupted-cutscene cleanup.
The release wait compares wrapped yaw differences, matching native s16 angle
semantics even after accumulated patrol rotations. The level test starts three
full turns plus a quarter turn from Mario; `-- --negative-yaw` covers negative
rotations as well. Both must complete all four hops and return player control.
