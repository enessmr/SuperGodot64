# SM64 particles

Every `LibSM64Mario` now creates `particle_system`, a world-space
`SM64ParticleSystem`. Its simulation advances once per native Mario tick, rather
than on `particle_flags_changed` (which does not fire for repeated identical
requests). Pause, frame advance, player deletion and teleports are handled by
that same lifecycle. The system pools visual nodes with a configurable maximum
of 512 live particles and interpolates position, rotation, size, opacity and bubble deformation between
30 Hz poses. The rare fish also interpolates its body/tail animation samples.

The implementation follows the 18 entries in
`sm64/src/game/object_list_processor.c:sParticleTypes`:
dust, vertical/horizontal collision stars, sparkles, bubbles, water splashes,
idle ripples, plunge bubbles, swimming wakes, burning Mario, shallow-water
waves/splashes, tree leaves/snow, surface snow/sand, pound mist, breath, and
punch triangles. Unused particle bits 2 and 19 have no emitter in the decomp
and are ignored here too.

Behavior parameters come from `data/behavior_data.c`, `ground_particles.inc.c`,
`collide_particles.inc.c`, `white_puff*.inc.c`, `water_objs.inc.c`,
`water_splashes_and_waves.inc.c`, `water_mist_particle.inc.c`,
`tree_particles.inc.c`, and `flame_mario.inc.c`. Cartoon stars and punch
triangles use the original display-list vertices, not replacement sprites.
The shallow-water fish uses extracted body/tail geometry, UVs, and the original
30-frame animation. Regenerate it with:

```sh
python scripts/assets/extract_particle_fish.py /path/to/sm64
```

Textures use `assets/textures`. The audit against
`~/Render96ex/build/us_pc/res/gfx/actors` found missing `mist`, `sand`, `leaves`,
and the rare `blue_fish`; those assets were copied. Existing textures were
preserved. Mesh dimensions use SM64 units divided by `LibSM64.scale_factor`, so
higher-resolution texture replacements keep the same physical size. Billboard
materials preserve node scale; waves and small splashes lie on the water plane.

## Object effects

Bob-omb fuse smoke and explosion frames, explosion aftermath (smoke or forty
underwater particles), water-bomb bursts, tree leaves, defeated Goomba mist,
and exclamation-box mist/rotating stars now use the shared system. Explosion
hitboxes, damage, sounds and gameplay timers remain in their object scripts.
Coin pickup sparkles, star-spawn sparkles and celebration trails also run through
the GDScript behavior engine. Their animation-state sequences are taken directly
from the decomp geo layouts, with no dependency on the authored
`assets/spriteframes/spriteframes_particles.tres` resource. Painting exits use
Mario's native particle flags without an additional custom trail.

For another object, positions are **Godot world coordinates**:

```gdscript
var fx := SM64ParticleSystem.for_node(self)
if fx:
    fx.emit_object_mist(global_position)
    fx.emit_break_stars(global_position, 3) # red/green/blue/yellow: 0..3
    fx.emit_small_splash(global_position, true)
```

`emit_coin_pickup(position)`, `emit_sparkle_spawn(position)` and
`emit_celebration_sparkle(position)` implement the corresponding in-game spawners.
Star-spawn effects use an independent native-rate clock so they continue during
the star cutscene's Mario time stop.

`emit_flags(flags, position, yaw)` can also request any of the Mario effects.
Its yaw is a +Z-forward SM64 heading in radians. Mario's wrapper face angle is
-X-forward; the integration converts it with `face_angle - PI / 2`.
`emit_flags` accepts repeat requests; the system controls effects with persistent
active flags and spawner delays itself.

Set `water_provider` to a node with `water_level_at(world_position)` for spatial
water queries. Otherwise, water uses Mario's current native water level. Invalid
water levels suppress splashes. Tree snow follows course 4/10 (CCM/SL), with an
explicit `snowy_trees` override available.

The native extension does not export Mario's hip bone transform. Burning fire
therefore follows an upright hip-relative attachment rather than reproducing
all animated hip rotations. Water queries use the fallback above unless a level
provides a spatial water service. This implements the Mario particle table and
the integrated object effects; environmental snow/lava fields and other enemy
behaviors are separate from that table.

## Preview and regression

Run `assets/particles/particle_gallery.tscn` for a looping 24-effect gallery.
It does not require the ROM. With a graphical display, append
`-- --capture=/tmp/particles.png` to save the first burst and quit.

```sh
godot --headless --path . res://tests/particle_system_regression.tscn
```

The regression checks all 18 effect lifetimes and textures, repeated unchanged
flags, star counts/motion, persistent water effects, fish geometry, capacity,
visual reuse, invalid water, and native pause/frame-advance/warp/deletion wiring.
