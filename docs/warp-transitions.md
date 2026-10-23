# Warp transitions and native exits

`assets/warp_transition.gd` owns a persistent CanvasLayer above the HUD and
dialogue. It holds the covered frame across scene replacement, then reveals
the destination after its Mario and collision are initialized. Running Mario
advances the effect on native simulation ticks, including frame advance;
menus and disappeared/disabled Mario use the 30 Hz physics clock.

The shader interpolates the previous/current native progress each render frame,
using Mario's remainder (or the fallback clock) and the physics interpolation
fraction. Completion and scene changes still happen on the original native
tick. Pausing/frame advance freezes the clock and displays the current tick;
the exported `interpolate` switch disables only visual smoothing.

The shader uses the existing segment2 star, circle, Mario and Bowser masks.
The three half masks are mirrored as in `screen_transition.c`. Texture radius
interpolation uses `duration - 1`; Bowser's terminal radius is 16 rather than
zero. Colors and durations follow `level_update.c` and `levels/menu/script.c`:

| Event | Closing transition | Destination reveal |
| --- | --- | --- |
| Painting entry | Delay 45 ticks, then white for 30 | Act selector white for 16 |
| Act confirmation | White for 16 | Spin-airborne entrance white for 26 |
| File selection | Button grows/flips for 16, then white for 16 | Growing white star for 16 |
| ToTWC look-up warp | White for 30 | Growing black star for 16 |
| Moat entrance | Shrinking black star for 20 | Growing black star for 16 |
| Door | Shrinking black circle for 20 | Growing black circle for 16 |
| Warp-floor fall | Shrinking black circle for 20 | Growing black star for 16 |
| Health death | Shrinking black Bowser for 48, menu Bowser laugh | Growing black star for 16 |
| Star collection | Existing Mario silhouette for 32 after dance tick 80 | Growing black star for 16 |

The file button follows `bhv_menu_button_growing_from_main_menu`: sixteen
linear translation ticks, yaw increments of 0x800, and pitch increasing for
eight ticks then decreasing for eight. Positions are adapted to the authored
menu camera. Door arrivals reuse the existing door animation curves and
collision controller, with Mario stationary 300 units beyond the destination
door in the first-person pose from `act_warp_door_spawn`. The native action
cannot be invoked directly because libsm64 has no native door object.

`libsm64-warp-requests.patch` replaces the native no-op warp shim with a
per-Mario pending operation. Godot consumes it through
`mario_take_warp_request`, so health deaths start the wipe on the original
animation's warp-trigger frame, including submerged and quicksand deaths.
`build_libsm64_camera_audio.py` reapplies the native and binding patches.
Restart Godot after rebuilding the shared libraries.

`libsm64-object-initialization.patch` zeroes the native Mario object allocation.
The port previously left raw interaction fields uninitialized on Linux, allowing
heap contents to trigger shockwave/shock actions on the first idle tick. Hub
scenes also set `spawn_in_air = false`, initializing the idle pose before the
first rendered frame. The castle interior uses native level 6, area 1 and
fixed mode 13, matching its `GEO_CAMERA`, without the overlapping authored
scene-view offset.

The moat entrance uses `bhvWarp`'s cylindrical hitbox: 600-unit radius from
behavior parameter 60, 50-unit height, and Mario's 37/160-unit hitbox overlap.
Walking, falling and swimming contacts can enter; it does not require the
idle actions reserved for fading teleporters. Detection uses simulation
positions rather than interpolated render positions.

Exit behavior follows destination warp types, rather than a generic secret
course exception:

| Course/event | Destination action | Initial Y / horizontal speed |
| --- | --- | --- |
| BOB death or unconnected warp-floor fall | `ACT_DEATH_EXIT` | 0 / -32 after its 16-tick wait |
| ToTWC health death, castle node 0x23 | `ACT_FALLING_DEATH_EXIT` | 0 / 0 |
| ToTWC warp floor, castle node 0x20 | `ACT_SPAWN_NO_SPIN_AIRBORNE` | 0 / 0; no life loss |
| ToTWC star, castle node 0x26 | `ACT_FALLING_EXIT_AIRBORNE` | 0 / 0 |
| VCUTM health death, grounds node 0x06 | `ACT_SPECIAL_DEATH_EXIT` | 64 / -24 after its 11-tick wait |
| VCUTM warp floor, grounds node 0x07 | `ACT_WATER_IDLE` | Swimming return; no life loss |
| VCUTM star, grounds node 0x08 | `ACT_SPECIAL_EXIT_AIRBORNE` | 64 / -24 after its 11-tick wait |

Speeds in this table are native units per tick. The native actions perform
the movement, landing and healing. The Godot life counter loses one life on
the death action's landing transition. The authored moat entrance has moved
relative to the original castle: its return markers retain the decomp offsets
from that entrance, including the 315-unit launch-height offset.

Validation uses isolated `XDG_DATA_HOME` directories under `/tmp` with
`tests/warp_transition_regression.tscn`, `tests/course_warp_regression.tscn`,
`tests/death_plane_regression.tscn`, `tests/painting_entry_regression.tscn`,
`tests/door_regression.tscn`, and the existing file-select and star suites.
`MALLOC_PERTURB_=165` with `tests/castle_startup_regression.tscn` also verifies
idle initialization under poisoned heap allocations and actual moat entry.

The moat trigger's 50-unit cylinder begins at the top of its authored entrance
box, not the box center. Native collision rounds its landed floor slightly above
the nominal top; using the center previously left Mario outside the trigger.
The origin derives from the entrance mesh at runtime, so it does not depend on
a serialized scene override surviving an editor save. Return markers use that
same origin. The regression now lands Mario through native physics before
testing entry, rather than placing him at a synthetic hitbox boundary.
