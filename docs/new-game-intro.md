# New games and deferred saves

An unused slot is selected in memory. Selecting it, initializing Mario, watching
its intro, and collecting progress do not create a save file. Stars, cap switches,
and cannon flags update the session buffer. The star save menu and the cap
switch's **Yes** response commit that buffer. **Continue without saving** keeps
progress in memory; selecting a different game reloads committed data.

File existence is determined by committed progress, not star count. A committed
zero-star cap-switch save is an existing game and skips the intro. Erasing a slot
removes its save file.

The opening follows the US decomp's `camera.c`, `intro_peach.inc.c`,
`intro_lakitu.inc.c`, `cloud.inc.c`, `mario_actions_cutscene.c`, and
`ingame_menu.c`. It includes the timed parchment letter, Peach's voice and music,
a 35-frame FOV reset, the 820-frame flyover, native Mario pipe-exit actions, and
the 270-frame pipe-camera phase with dialog 33 at frame 250. Camera and actor
updates share Mario's native 30 Hz clock, with camera, FOV, actor transforms,
animated joints, pipe and cloud render poses interpolated between samples.
The camera path is translated to the
castle's Mario spawn. Animated joints use the decomp's XYZ matrix; object
rotations use its ZXY matrix.

`CustomGlobals.apply_scene_entry` must preserve the intro action when its
deferred callback runs after Mario's creation.

Actor geometry, textures, animation tracks, pipe geometry, and spline tables are
extracted by `scripts/assets/extract_new_game_intro.py`. The native bridge and
reproducible build are in `scripts/native/libsm64-new-game-intro.patch`,
`libsm64-godot-new-game-intro.patch`, and `build_libsm64_camera_audio.py`.
Linux debug and release libraries include the intro bridge. Restart any running
Godot editor/game after rebuilding native libraries.

Run regression scenes with an isolated user directory, for example:

```sh
XDG_DATA_HOME=/tmp/sm64-intro-test godot --headless --path . res://tests/new_game_intro_regression.tscn
XDG_DATA_HOME=/tmp/sm64-save-test godot --headless --path . res://tests/new_file_deferred_save_regression.tscn
```

`tests/new_game_intro_visual_check.tscn` renders exact intro frames in the castle
and writes PNGs under `/tmp`. It also requires an isolated user directory and a
graphical Godot renderer.

Actor materials use the source display-list tile clamp/wrap settings, texture
coordinate scale/shift and half-texel centers, with linear filtering. All Lakitu
textures clamp. The extracted Lights1 ambient/diffuse colors are applied in view
space independently of scene shadows. Peach's four eye textures follow
`geo_switch_peach_eyes`. Clouds use five depth-tested sphere lobes rather than
camera-facing sprites or overlays. At completion, the native camera's position,
focus, yaw and smoothing history are seeded from the final cutscene view.

The first-visit bridge encounter is implemented by `bridge_lakitu.gd`, following
`camera_lakitu.inc.c` and the shoulder camera in `camera.c`. It keeps the original
strict trigger bounds in course coordinates, the descending orbit and speed
thresholds, Lakitu's music and dialog 34, and his departure. It never writes a
save. Saved games skip the first-visit encounter; entering the castle clears the
session flag. Player control returns after a smooth 15-tick camera transition.

Pixel text uses nearest filtering. Peach's letter draws text on its own canvas,
separate from the linearly filtered parchment and handwritten signature. Dialogs
use nearest-filtered glyphs, including the original directional C-button symbols.

Bowser's first castle welcome is `castle_welcome.gd`: original US dialog 21,
`SOUND_OBJ_BOWSER_INTRO_LAUGH`, and `SEQ_EVENT_KOOPA_MESSAGE` on the environment
player, matching `act_warp_door_spawn` / `act_reading_automatic_dialog` in
`mario_actions_cutscene.c` and `play_dialog_sound` in `src/audio/external.c`.
Every interior arrival can trigger it, independent of floor or doorway. It waits
for the entrance animation, reveal, and other dialogs; castle music starts on
completion without resetting the camera. A successful display consumes the
session flag and stages `castle_welcome_seen` in the active record; only a later
confirmed progress save writes it. Saving outside before entering the castle
keeps the welcome available, while Lakitu's bridge retains its new-file rules.
Existing saves without this field retain the decomp's already-visited default.
`tests/castle_welcome_regression.tscn` checks arrival gating, different floors,
repeat prevention, camera preservation, and deferred persistence.

Locked-door warnings now use `interact_door` / `interact_warp_door` from
`interaction.c`: dialogs 22/23 for missing/wrong keys, and 24–29 for star
requirements 1/3/8/30/50/70. Dialog substitution shows the remaining star count.
The shared dialog renderer plays Bowser's intro laugh and environment sequence
for dialogs 21–29, as `play_dialog_sound` does. A warning rearms only after Mario
leaves door contact; the 70-star door permits entry after its warning. Castle
star doors require stars rather than keys, and the two key doors distinguish
basement and upstairs keys while accepting legacy `castle_key` records.

The outside intro initializes Mario's facing from his local -X axis toward the
actual front entrance. The final 50 ticks before dialog 33 orbit to the door
side of Mario, at a 3.53-unit horizontal distance, and seed the native camera
with that view when control returns. This final framing follows the requested
door-side view; the earlier flyover retains the decomp splines and timing.

All doors now default to `full_game_required = true` and display “You will need
to wait for the full game to unlock this door.” instead of opening, regardless
of stars, keys, door model, or warp destination. The notice retains Bowser's
dialog audio and rearms after leaving contact. The original requirements and
animations remain available when the full-game gate is disabled.

Door exceptions use per-instance `full_game_required = false`: both hallway
wood doors, the zero-star Bob-omb Battlefield door, both panels of the castle
1F entrance/exit on each side, and the courtyard entrance/exit on each side.
Other doors retain the full-game notice.
