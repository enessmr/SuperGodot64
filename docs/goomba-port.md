# Goombas

Instance `assets/goomba_spawner_3d.tscn` and choose **Single** or **Triple** in
the `formation` inspector property. `goomba_size` selects regular, huge, or
tiny Goombas. The battlefield uses two single and three triple spawners at
its existing object markers.

Triple formations follow `bhv_goomba_triplet_spawner_update` from
`src/game/behaviors/goomba.inc.c`: three positions on a 500-unit circle,
using the original 21845 angle increment and quantized trigonometric angles.
Spawners activate within 3000 SM64 units and unload beyond 4000. Defeated
slot bits survive unloading, so returning does not resurrect defeated Goombas.

`assets/goomba_3d.gd` adapts the decomp's walking, alert jump, pursuit, home
range, turning, size parameters, attack responses, squishing, knockback,
coin rewards, footsteps, and randomized blinking. Sources include
`src/game/behaviors/goomba.inc.c`, `src/game/obj_behaviors_2.c`,
`src/game/object_helpers.c`, `src/game/interaction.c`, and
`data/behavior_data.c` in the local SM64 checkout.

Behavior runs at 30 Hz. The model interpolates position, facing, and walking
animation for rendering while collision stays at the simulation pose.
Godot movement and floor/wall queries adapt the original object physics to
the project's collision bridge; this is not an execution of the native SM64
object behavior engine. Mario damage and bounce interactions use libsm64.

Run `godot --headless --path . tests/goomba_regression.tscn` to check
formations, activation hysteresis, defeated slots, animations, blinking,
Mario interactions, size-specific rewards, collision, interpolation,
30/60 Hz consistency, and patrols on battlefield terrain.
