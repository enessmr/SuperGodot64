# Bob-omb Battlefield population

`assets/bob_objects/battlefield_objects.gd` supplements the battlefield scene after Mario and native surfaces initialize. The local decomp supplies 88 macros (`levels/bob/areas/1/macro.inc.c`), 30 script objects (`levels/bob/script.c`), 17 special trees (`collision.inc.c`), and the original trajectories.

Refresh placement data without rebuilding actor meshes:

```sh
python3 scripts/assets/extract_bob_placements.py /home/lfsuser/sm64
```

Refresh original actor display lists, animations, textures and collision:

```sh
python3 scripts/assets/extract_bob_objects.py /home/lfsuser/sm64
```

Native `(x, y, z)` maps to Godot `(-z, y, x) / 100`. Raw display-list geometry uses `native_yaw - PI/2`; coin formation offsets already use converted axes, so their roots use native yaw without a second quarter turn.

## Props and geometry

The 13 signs run `DROP_TO_FLOOR` against actual battlefield collision before registering the original sign collision mesh. The sign's front follows native yaw. A/B input opens the original dialog before native Mario consumes it as a jump/punch; rear-side reads are rejected.

Large breakable boxes use the cork texture (animation state 1) and the original 200-unit collision mesh. Active punches/kicks must face the box. Ground pounds and strong attacks break it; a nearby attack flag alone does not.

Small cork boxes use scale 0.4, producing an 80-unit cube. They are grabbable objects rather than solid platforms, share the same carry ownership slot as Bob-ombs and King Bob-omb, follow the rendered hand position, and preserve native carry actions while jumping. Ground throws release on frame 7; air throws on frame 4, with 40/20 forward/up speed. Gravity is 2.5 units per tick. Floor landings bounce rather than break the box; wall impacts break it into three coins. Released boxes flash after 810 ticks and disappear after 900; their home respawner waits until Mario leaves the 3000-unit radius.

The exporter preserves block texture loads and lighting state. King Bob-omb's body, arms and hands retain the original billboard display lists instead of replacement spheres. The shader follows `geo_process_billboard`: joint origin is preserved while rotation and inherited GEO_SCALE are reset. The heart, 1-ups, bowling balls, pink buddies and race flag use their original textured assets. Bowling-ball simulation stays at the ground origin with a 130-unit graphical offset; slope acceleration replaces a constant artificial speed increase.

The grill uses the original two 320-unit leaves and collision, including their 640-unit height. The switch compresses for three ticks, then the leaves open through 0x4000 over 64 ticks. Advice buddies use dialogs 002/001 in act 1 and 003 in later acts; only the separate cannon buddy unlocks cannons.

The scene's caged star is reused as mission 6 at its decomp position; population does not add a duplicate or animate it from the level origin. The sky-island box and its star both use mission 3. Regular Koopa scenes default to normal behavior; the act-2 race instance explicitly enables race mode.

The missing seventeenth tree and paired B/C and D/E fading warps are supplemented. Authored enemies and formations are reused; fallback creation supports every macro type and reports unsupported presets.

## Further behavior audit

The 100/100 secret and hidden-life trigger cylinders include Mario's 37-unit radius and 160-unit height. Intangible actions cannot consume them. The tree one-up macro is a proximity spawner: within 700 units it creates a mushroom 50 units above its origin, with separate triggers at the original height and 200 units below. Both triggers must be touched. The launched mushroom turns toward Mario using wrapped pitch angles after its initial spin. Hidden running one-ups disappear after wall impacts or leaving their 3000-unit range; static one-ups become visible again when Mario returns.

Recovery hearts enqueue four native healing frames per full spin, retaining native gradual healing and HUD/audio updates. Deceleration resets accumulated spin only below the minimum speed, matching the source boundary.

Bowling balls register with Koopa's race avoidance and expose their world-space velocity. Goombas and their spawners, Bob-omb fuses, Koopa progression, and water cannons/bombs pause with Mario during dialogs. Tree climbing audio uses animation-frame crossings; sliding audio refreshes every native tick.

See [boss, Chomp and cannon details](bob-enemy-cannon-port.md) for the related interaction audit.

## Verification

Run with Godot and the bundled native library. Use `XDG_DATA_HOME` under `/tmp` for tests that initialize the actual level or touch saves.

- `tests/battlefield_pickups_regression.tscn`: native Mario and actual battlefield placements; all five secret and four hidden-life triggers, pole-life activation/height/overlap, intangible pickup rejection, static-life visibility, wall disappearance, homing pitch, queued heart healing, bowling-ball race avoidance, and dialog pause/resume.
- `tests/battlefield_props_regression.tscn`: actual terrain and native Mario; all signs' grounded positions, yaw, collision and read input; cork pickup/carry/jump/throw, landing, wall break, three-coin loot, ownership and respawn; large crate collision and facing; original textures, grill motion and star IDs.
- `tests/battlefield_population_regression.tscn`: macro/tree coverage across six acts, act masks, duplicates and fallback creation. Placement coverage alone does not certify gameplay.
- `tests/battlefield_warp_regression.tscn`: native level initialization, grill registration, both warp pairs in both directions, arrival actions and rearming.
- `tests/bob_star_exit_regression.tscn`, `tests/box_behavior_regression.tscn`, `tests/koopa_regression.tscn`: surrounding collection, box and Koopa behavior.

Godot raycasts and adapters still replace native object registration/physics. Boss AI, object motion, camera choreography and effects are not bit-exact decomp execution. The source-based rendering and listed interactions have dedicated checks; a complete mission-by-mission visual/gameplay parity audit remains separate.
