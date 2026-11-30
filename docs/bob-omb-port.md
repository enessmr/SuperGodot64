# Bob-omb port

Reference: a local SM64 decomp checkout, commit `9921382`:

- `src/game/behaviors/bobomb.inc.c`: actions, held states, fuse, blink, loot.
- `src/game/obj_behaviors.c`: home gate and `object_step` physics.
- `src/game/interaction.c`: kick/trip, pickup and non-damaging contact.
- `src/game/behaviors/{explosion,corkbox}.inc.c`: explosion and respawning.
- `data/behavior_data.c`: setup, hitboxes and explosion damage.

`assets/bob_omb_3d.gd` runs these rules at 30 Hz through an accumulator, with
fixed movement distances independent of Godot's physics rate. Exported speeds
and gravity now use N64 units per frame, converted using `LibSM64.scale_factor`.
Default patrol/chase speeds are 5/20, gravity 2.5, friction 0.8, buoyancy 1.3.
On flat ground, `object_step` applies friction before movement, giving 4/16
units per tick. Turns use 320 toward home and 0x800 toward Mario.

Patrol aggro checks Mario within 400 units of the spawn home and within 0x2000
of the movement heading. Chase continues until an interaction, death or fuse
expiry. Fuse lighting persists across patrol, carrying, drops and throws.
The original checks elapsed fuse time >150 before incrementing. Behavior,
blink and fuse updates stop outside 4000 units of Mario; the action timer
continues, like the behavior interpreter. Stationary Bob-ombs skip patrol.

Actions retain the original numbers (0/1/2/3/100/101); held state is separate.
Kick launches at 25 forward/30 up, throw at 25/20. Landing triggers explosion.
Explosion growth is 1.0 through 1.8 over five action frames, multiplying the
model's original scale. The sixth action frame spawns a temporary explosion
and one moving yellow coin. The explosion applies two wedges of native damage
and expires after ten frames. Death keeps an invisible respawner at home;
Mario leaving its 3000-unit radius restores the Bob-omb. The already-awarded
coin flag survives respawn. Lava/death-plane deaths do not award a coin.

## Binding and presentation boundaries

`model_yaw_offset` is a visual correction in degrees, applied to the Model child.
It does not change patrol, chase, or throw headings, including for instances
with a 90-degree correction.

The extension has no native object/`heldObj` registration, so ownership stays
in Godot. Grabbing enters native `ACT_HOLD_IDLE`, `ACT_HOLD_WALKING`, or an
air/water carry action. Native carry animations and movement continue through
walking and jumping. The held visual stays at the hand marker's exact position.
Its pose updates every render frame without a second interpolation delay.
The carry pose rotates the Bob-omb's corrected +Z forward onto the marker's -X
throw axis, in both simulation and rendering. This does not rotate the hand
position or the throw axis.
Editing the marker adjusts the hold position immediately. Levels without a
marker use the original 60-unit height / 100-unit forward fallback.
A subsequent B press starts the native throw animation; release occurs
at frame 7 on the ground or frame 4 in the air. Throws follow the hand marker's local
-X axis, projected horizontally at release, with the original upward launch
speed. Model facing offsets do not rotate this direction.
The hand marker is resolved as HeldObjectPos, then HOP or Marker3D for older
levels. Levels without a hand marker fall back to Mario's heading. Damage/cutscenes and dropping
clear ownership and leave the carrying action. The fuse keeps counting.
`grab`, `throw_from_holder`, `drop_from_holder`, `kick` and
`receive_object_attack` remain available for other controllers; one Mario can
own only one Bob-omb.

The bundled Linux and Windows native libraries include
`scripts/native/libsm64-carry.patch`: three null-pointer guards let native carry
helpers operate with an externally held object. The public ABI is unchanged.
Source is pinned to libsm64 commit `fd11813208272b4271d92bd92feb8f3fdbe61be5`.
To reproduce, clone that revision locally and run
`python3 scripts/native/build_libsm64_carry.py LIBSM64_SOURCE SM64_DECOMP`.
Add `--windows` to rebuild `sm64.dll` using MinGW. The builder imports Mario
geometry from the local decomp checkout and keeps ROM texture loading intact.
Restart the game after replacing a native library. Other platform binaries
require the same source patch before enabling native carrying there.

Bob-omb collisions trigger mutual explosions. Other enemy controllers can
call `receive_object_attack`. Grabbable contact pushes Mario away without
health damage. Godot cylinder/triangle collision replaces the native collision
solver, so trajectories are not bit-exact. It uses the existing layer-32
libsm64 surface bridge, including the battlefield's decomp terrain.

Water behavior requires a `water_provider` exposing
`water_level_at(world_position)` in Godot units. Burning/death-plane surfaces
are recognized through their `LibSM64SurfacePropertiesComponent` or
`sm64_surface_type` collider metadata (1/10). `death_plane_y` provides a fallback.
The combined battlefield collider does not expose individual triangle types.

Fuse smoke uses the original RNG position draws and 8/2-frame cadence;
blinking uses `curr_obj_random_blink`'s 1% chance per 30 Hz frame: eyes close
on frames 1-5 and 11-15, open on 6-10, and reset at 16. The skinned mesh's
Surface 5 (index 4) gets a separate material per Bob-omb, switching only its
Albedo texture between the open eyes and the decomp's blink PNG. Surface order
is preserved. Smoke and explosion meshes are simple Godot visuals,
without the original sprite effects, camera shake or underwater bubbles.
Signals expose explosion, respawn, blink and smoke events.

The collision body and behavior stay at 30 Hz. The visual model and animation
interpolate between those behavior snapshots during rendering, independently of
Godot physics interpolation. This avoids alternating holds and jumps when the
physics rate exceeds 30 Hz, especially during chase. Spawn and respawn reset the
visual history; turning uses quaternion interpolation and looping animation
sampling crosses the clip boundary without reversing. The `interpolate` export
can disable this smoothing without changing behavior or collision.

Normal side contact moves only Mario. Bob-ombs exclude Mario's Godot collision
proxies from motion and floor probes, so chasing does not reflect off Mario as
if he were terrain. Contact uses Mario's simulation position and displaces him
outside the full combined hitbox without resetting interpolation. Intentional
kicks and grabs still follow the existing interaction rules.

## Regression

Run with Godot 4.8 and the bundled extension:

```sh
godot --headless --path . --audio-driver Dummy --fixed-fps 60 tests/bob_omb_regression.tscn
```

The suite uses the local ROM, native Mario, collision bridge and serialized
battlefield instance with all ancestor transforms. It covers timings at
30/60/120 Hz, action transitions, home/facing/activation gates, movement and
wall reflection, holding ownership, native kick/pickup/damage, growth, loot,
respawn, smoke cadence, hazards and real decomp terrain. It also runs the two
existing scene/animation test scripts. Visual playtesting is separate.
