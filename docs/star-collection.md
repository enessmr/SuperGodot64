# Star collection

The celebration star and falling sparkles interpolate their native 30 Hz poses
on render frames, without changing orbit, sparkle lifetime, or exit timing.
The Mario-silhouette exit wipe also interpolates its shader progress. Paused
frame advance displays the current native pose. Zero-scale celebration frames
use safe transform interpolation instead of normalizing a zero basis.

The collectible starts `interact_star_or_key`'s native action selection immediately:
ground stars dance, airborne stars fall until they land, and swimming / metal-water
stars use the water dance. Mario drops held/ridden objects; an exit star clears
damage/healing counters and expires temporary caps as in SM64.

The native handler owns the 30 Hz dance clock, animation, peace sign (frame 40 on
land, 62 in water), collection fanfare and frame-42 voice. CameraRig continues
ticking the original Lakitu controller during collection. The host supplies the
course and star IDs for SM64's dance-camera table; authored `Camera_StarGrab`
markers are no longer required. During the dance Mario faces the native camera
position rather than its viewing yaw. After its spin, the celebration star turns
its imported eye surface toward the active camera position.

`PowerStar3D` owns the celebration star, original Mario-silhouette wipe and scene
return. The wipe begins at dance frame 80 and the course exits 32 ticks later.
TOTWC uses its existing success return; other courses return to the stored course
entrance without losing a life. Enable `no_exit` on stars that should leave Mario
in the course. These play the native return animation and restore course music.
The project's automatic save-at-pickup policy is retained, including for no-exit
stars; the original save-choice dialog is not shown.

The native source patches are `scripts/native/libsm64-star-collection.patch` and
`libsm64-godot-star-collection.patch`. The camera/audio builder applies both.
Linux native runtime and debug/release bindings are rebuilt. Restart the editor
and game after replacing them. Other platforms need the same native and binding
patches rebuilt before running these scripts.

Validation (use an isolated `XDG_DATA_HOME` under `/tmp`):

- `res://tests/star_collection_regression.tscn`: native actions, grounded/air/water
  grabs, duplicate-pickup protection, peace-sign timing, native camera, no-exit
  return animation, celebration star and exit wipe timing.
- `res://tests/totwc_regression.tscn`: full course startup and success/fall returns.
- `res://tests/star_save_regression.tscn`: saved stars, duplicate progress, coin
  scores and HUD refresh.
- `res://tests/lakitu_camera_regression.tscn`: native camera behavior and handoffs.
