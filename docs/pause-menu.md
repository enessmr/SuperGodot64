# SM64 pause menu

The shared `pausemenu.gd` now draws directly in the main window, using original
bitmap text, the colored PAUSE heading, screen shading, triangle cursors, native
sound effects, and a 30 Hz fade/scroll state. Arbitrary Mario freezes during
dialogs, star spawns, and cutscenes do not display the pause menu.

Pause uses `libsm64_menu_actions_start` (controller Start) or `ui_cancel`
(Escape). Override these through `pause_actions`. Mario's movement actions
navigate, A/`ui_accept` confirms, and B or the pause action resumes. The optional
`pause_frame_advance` debug action remains available. Physical keys are not
polled by the menu.

Courses display the course/act, saved star/coin records and animated red-coin
progress. CONTINUE, EXIT COURSE and SET CAMERA ANGLE WITH R are available only
for native `ACT_FLAG_PAUSE_EXIT` actions; airborne Mario can pause/resume but
cannot exit. The camera row selects LAKITU + MARIO or LAKITU + STOP. The native
`LibSM64.camera_set_r_mode(1 or 2)` calls the original `cam_select_alt_mode`;
CameraRig preserves that preference across resets and scene loads.

Castle scenes show the colored PAUSE heading and a wrapping score browser.
Up/down browse courses with earned stars and CASTLE SECRET STARS. Progress,
mission gaps, the next contiguous missing star, 100-coin badge, coin record and
secret-star count come from the active save. `menu_context` can explicitly choose
Course or Castle for custom levels.

Opening freezes the gameplay tree and Mario while the native audio producer
continues. Closing or removing the menu restores processing and mouse mode.
EXIT COURSE returns through the remembered entrance without life loss or a death
animation. Course exits stay in the castle and do not open Star Select. Successful
star returns release the native save-dialog waiting action to idle after landing;
star progress has already been saved at pickup. The old scene panel stays hidden to retain existing node connections.

Normal cap pickups keep their native pickup sound and "Here we go" voice.
Level initialization uses `LibSM64Mario.set_starting_cap(cap, seconds, play_music)`
instead. That equips the cap silently without a putting-on animation or action
change; cap timers, powers and optional music remain active. The binding also
exposes `LibSM64.mario_set_starting_cap(mario_id, cap, seconds=0, play_music=true)`.
The starting-cap patches supersede the earlier global voice-suppression patch.
The build script installs Linux libsm64 and debug/release bindings; restart the
editor and game to load the rebuilt libraries.

Regenerate the original PAUSE/star HUD textures from an extracted local ROM:

```sh
python3 scripts/assets/extract_pause_menu.py /path/to/sm64
```

`tests/pause_menu_regression.tscn` checks cap sound requests, whole-game pause,
uninterrupted audio, navigation, remapped input, native R preferences and a real
course exit preserving lives. Run with isolated `XDG_DATA_HOME` under `/tmp`.
Append `-- --capture` with a rendered display to capture
`/tmp/sm64-pause-course.png` and `/tmp/sm64-pause-castle.png`.
