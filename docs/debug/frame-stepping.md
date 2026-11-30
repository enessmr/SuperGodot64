# Debug frame stepping

## Implemented

- F9 enters or leaves global frame-stepping mode in debug builds.
- F advances one Godot physics frame while the mode is active. Mario's native simulation runs at 30 Hz, so at the normal 60 Hz physics rate it advances on every second physics frame.
- The gameplay scene is paused between steps. Rendering continues; audio is paused. Leaving restores the prior time scale and audio state.
- The mode refuses to steal an existing pause/menu freeze and automatically stops when the current scene changes.
- The older pause-menu F action remains the Mario-only debugger. Use F9 from normal gameplay for global stepping.

Regression scene: `res://tests/global_frame_step_regression.tscn`.

## Requested reverse mode: not implemented

The requirement is a maximum of **20 frames of complete internal game rollback**, with renderer resources excluded. A transform/animation history does not meet it.

Evidence in the current project:

- `LibSM64MarioState` exposes only the external Mario output. The native Mario object, controller edge state, animation state, action timers and camera globals are not exposed for complete snapshot restoration.
- Pickups remove nodes and update persistent saves. Restoring a position does not recreate an entity or undo those writes.
- Coins, teleports, warps and level globals suspend GDScript functions on timers/tweens/signals. Godot does not expose a script API for copying and restoring those suspended execution stacks.
- Native surface/collision handles refer to live objects; restoring their numerical IDs after deletion/recreation is unsafe.

A correct implementation requires:

1. A fixed simulation clock and explicit, serializable gameplay tasks replacing suspended gameplay coroutines; keep rendering/visual interpolation outside it.
2. Native SM64 snapshot/restore entry points covering all gameplay state and validating entity/surface generations; snapshots must remain in memory, never deserialize raw pointers from files.
3. Reversible entity lifetime and state for enemies, pickups, moving surfaces, timers, RNG, interactions, transitions and autoload game state. Delay/transactionalize save-file writes while the debug history can rewind them.
4. An atomic checkpoint ring containing the current state plus 20 predecessors, with whole-frame restore and branch truncation on forward simulation. Clear it across unsupported scene/native lifetime boundaries until those transitions also have reversible state.

Until that layer exists there is no reverse shortcut. The global stepping controller does not advertise partial pose restoration as full-game rewind.
