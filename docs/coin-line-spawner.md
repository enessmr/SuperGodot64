# CoinLineSpawner3D

Add `res://assets/coin_line_spawner_3d.tscn` to a level and set its Formation.
For a stationary hoop to fly through, drag `res://assets/totwc_coin_ring.tscn`
into your level. It presets **Formation = Ring Vertical** and **Flying = On**:
eight yellow coins with a 200-unit (2-meter) radius. The node sits at the
bottom of the ring; its center is 2 meters above it. Rotate the node to aim
the opening. Coins stay in place until collected. Place as many rings as you
want; this preset does not change the ToTWC course's coin placements.

Formations show yellow coin previews in the editor. Previews show the authored
positions before ground snapping; Flying rings use those positions at runtime.

The default horizontal line follows local -X (SM64 +Z in this extension).
Rotate the spawner to orient the layout; scaling does not alter spacing or coin size.

Ported from `/home/lfsuser/sm64/src/game/behaviors/coin.inc.c`:

- Horizontal line: five coins, 160 SM64 units apart, centered on the spawner.
- Vertical line: five coins, 128 units apart, starting at the spawner.
- Horizontal ring: eight coins, radius 300 units.
- Vertical ring: eight coins, radius 200 units, center raised 200 units.
- Arrow: eight coins using `sCoinArrowPositions`.
- Flying disables floor placement; vertical formations are always airborne.
- Ground probes start 300 units above each coin. Missing floors discard that slot.
- Spawn at distance below 2000 units; unload above 2100 units; re-arm next tick.
- Collected slot bits survive distance unloading. Initial bits can be set with Collected Mask.
- Coins give one yellow coin, use the original radius/height and animation cadence,
  and remain until collected or the formation unloads.

The native unit conversion uses `LibSM64.scale_factor`. Floor placement uses
Godot collision, including registered LibSM64 surfaces. Appearance and collection
sound/sparkles reuse Coin3D. Existing Coin3D does not render the original coin shadows
or implement the decomp's room visibility system.

Regression scene: `res://tests/coin_line_spawner_regression.tscn`.
