# Native Lakitu camera

The shared CameraRig now runs the original SM64 `src/game/camera.c` inside
libsm64. It no longer implements a separate follow controller in GDScript.
The imported source comes from decomp revision
`9921382a68bb0c865e5e45eb594d9c64db59b1af`; its camera algorithms, mode tables,
transitions, camera collision checks, C-button handling and R switching are
retained. The patch adapts includes, libsm64's surface type, and external game
services that this Godot project owns (dialogs, saves and object cutscenes).

CameraRig forwards controller input after each 30 Hz Mario simulation tick and
applies native Lakitu position/focus/roll to its own transform. Render interpolation
uses Mario's interpolation fraction without adding another follow algorithm.
Camera3D retains its authored local transform; the rig applies native FOV too.
At startup, the rig captures its authored transform together with the child
camera's local transform. Its position is interpreted as an offset from Mario's
spawn, and its orientation supplies the starting look direction. The new native
`camera_set_initial_view(mario_id, position, focus)` API initializes Lakitu's
camera, interpolation/history positions and yaw from that view. VCUTM's rig pitch
and scene-specific rig positions therefore affect the first view. Native
`camera.c` takes over afterward; this placement is not reapplied as a follow
offset or replayed after a cutscene lock. Disable **Use Scene Start View** on a rig
to use the original level's native camera initialization instead.

The existing Godot intro and authored cutscene locks retain ownership during
those cutscenes, and native Lakitu resumes afterward.

- C-Left / C-Right: original discrete camera turns, including original restrictions.
- C-Down: original far zoom, or exit C-Up.
- C-Up: return from far zoom, then enter the original C-Up camera and
  `ACT_FIRST_PERSON` when Mario's action allows it.
- R: original Lakitu/Mario angle switch, with the original zoom state handling.
- Movement stick in C-Up: native head/camera look, with original pitch/yaw limits.
- A/B or side/down C-buttons in C-Up: native exit behavior.

Camera controls use `libsm64_camera_actions_left`, `right`, `up`, `down` and `r`
(each with the `libsm64_camera_actions_` prefix). Configure their bindings in
**Project Settings > Input Map**. The defaults map arrows and the right stick to
C-buttons, and the right shoulder to the R camera switch. Assign a keyboard key
to the `r` action there as desired; the existing Mario crouch binding uses R.
The rig also exports each action name under **Camera Actions** for custom input
schemes. Runtime input setup does not add or restore camera bindings. Mouse motion can feed native C-Up
look input; it does not add a separate third-person orbit mode.

The rig exports native level, area, geo-camera mode and area center. Custom
levels default to SM64's free-roam mode with level 0, without applying another
level's hardcoded trigger boxes. ToTWC specifies level 29, area 1, mode 16 from
its original level/geo scripts. Other authored scenes can set their own original
level/mode/center when their geometry matches that level's coordinate frame.
Native surface collision uses the same world as Mario, including moving surfaces
and the original camera-only / no-camera-collision surface flags.

The native camera is a single active local-player Lakitu, as in SM64. The rig
suspends it for external cutscenes and resets it after a warp or scene change.

Rebuild Linux runtime and debug/release bindings with:

```sh
python3 scripts/native/build_libsm64_camera_audio.py /path/to/libsm64-godot /path/to/sm64
```

The pinned source revisions are checked by the builder. Existing carry, hand,
cap, alpha, interpolation and music patches are preserved. Restart Godot and any
running game after a rebuild. Other platform binaries need rebuilding with the
same patches before these new APIs can be used there.

Validation: `res://tests/lakitu_camera_regression.tscn` checks actual native output,
R/C controls, native `ACT_FIRST_PERSON`, authored VCUTM and translated starting
views, one-time native handoff, locks, intro handoff and the rig's exact
agreement with direct native output. `res://tests/totwc_regression.tscn` checks
native camera initialization along with the course entrance, music and exits.
