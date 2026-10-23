# Tree climbing

`assets/tree.gd` adapts the decomp's `bhvTree` hitbox, `interact_pole`, and
pole actions from `src/game/mario_actions_automatic.c`. Existing battlefield
tree meshes already use this script.

- Airborne action IDs `0x80..0x9F` can grab the 80-unit radius, 500-unit tall
  hitbox, including Mario's 37-unit interaction radius. Walking cannot grab.
- Slow grabs use the short animation. Fast grabs spin with the original US
  4096 initial yaw velocity and 80% decay before settling.
- Up climbs at `stickY / 8` units per 30 Hz tick, turning toward camera yaw.
  Left/right turns while holding. Down accelerates a spiral slide, capped
  at 4096 angle units and 16 vertical units per tick.
- Climbing stops 100 units below the hitbox top. Strong up starts the
  handstand; down plays its reverse transition. Root-height offsets come
  from the original handstand animation values.
- A jumps away from the trunk using a native wall kick, or jumps from the
  handstand using the native top-of-pole jump. Z releases while holding.
  Sliding to the ground returns to standing. B does not release.
  The release tick forwards the real controls: hold A for a higher leap,
  release it early for a shorter leap, and use the stick to steer in the air.

Native pole actions dereference an object pointer that this extension does
not provide. Mario's optional `external_motion_controller` delegates each
native tick to the tree while attached. The tree sets native position,
angle, and animation, and uses libsm64's empty automatic-dialog handler to
continue geometry, health, and cap timers without native movement. Only
the returned Godot state exposes pole action IDs. Releasing restores normal
native movement. This depends on the bundled libsm64 dialog handler being
a stub; native pole actions themselves are never executed.

The normal Mario pose/mesh interpolator remains active, with a reset only
at initial attachment. Floor, wall, and ceiling checks use the shared
collision geometry, excluding the tree's own mesh. Leaf particles are a
Godot approximation of the decomp's leaf flag; climb/slide/grab sounds use
the original sound IDs.
Tree sounds use the native global source because positional playback retains
a pointer to the GDExtension's temporary position buffer. Sliding is refreshed
every simulation tick, and climbing sounds follow animation-frame crossings.

Validation: `godot --headless --path . tests/tree_regression.tscn` exercises
native geometry, climbing, transitions, controls, collision clearance,
30/60 Hz interpolation, pausing, ownership, and cleanup.
