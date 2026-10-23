# Poundable poles and Chain Chomp

`assets/poundable_pole_3d.tscn` is the reusable post. Bob-omb Battlefield now instantiates four posts at its existing wooden-log markers. `assets/chain_chomp_3d.tscn` occupies the existing Chain Chomp marker and creates its own post. All posts can award five yellow coins unless `no_coins` is enabled.

Rules come from `src/game/behaviors/chain_chomp.inc.c` and `actors/poundable_pole/collision.inc.c` in the local SM64 decomp:

- Accumulate signed movement around the post, within 400 N64 units. More than three revolutions within 200 ticks awards five coins once; leaving the radius resets progress. Reversing direction subtracts progress. A sunk post cannot award circling coins.
- A real `ACT_GROUND_POUND_LAND` on the post starts sinking. Per-tick speed approaches zero from -70 by 25, producing -45 and -20 displacement. Three separate pounds clamp the post at -190. Holding the landing action cannot pound repeatedly.
- Collision uses the original 16 vertices and 22 triangles, scaled by the behavior's 0.5. The dynamic LibSM64 surface moves immediately with sinking. Pole visuals use the same scale.
- Chain Chomp has five segments: its position relative to an invisible pivot, followed by four visible metallic-ball billboards. Gravity and the distance-to-neighbor/pivot constraints are taken from the decomp. The pivot follows after release. Its own post is excluded from Chomp's Godot collision.
- Final pounding releases Chomp: a 60-tick wait, four hops, a lunge at the assigned/nearest gate, destruction of gate collision, and an escape jump. The gate lunge uses the native target offset and wall-hit behavior, then waits to land before the escape jump. This reproduces the gameplay sequence without native NPC-dialog/camera cutscenes.

Physics advances at 30 Hz; the visual history interpolates between authoritative behavior poses. Positions and native Mario actions use the current collision state. Coins add the post's original 20-unit `oCoinBaseVelY` to their normal launch speed; existing coin sources default to zero.

Validation: `tests/poundable_pole_regression.tscn` covers native platform landing, sinking, rewards, links, and release. `tests/chain_chomp_level_regression.tscn` exercises the actual Bob-omb Battlefield placement, terrain, and gate. `tests/coin_collection_regression.tscn` checks existing coin collection behavior.

Further movement, scaled hitbox, animation and cannon details: [Battlefield enemy and cannon port](bob-enemy-cannon-port.md).
