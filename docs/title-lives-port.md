# Title screen and session lives

The splash now enters `assets/title_screen/title_screen.tscn`. Start (or
Enter) opens file select. Save and Quit returns to the regular head.

`export_mario_head.py` reads the local decomp's Goddard dynlists: six meshes,
69 nets/joints/lights, skin weights, material colors, and 25 animation tracks.
It preserves original samples, empty sequence slots, and one-based frame
indices. Regenerate the data with:

```
python scripts/assets/export_mario_head.py /home/lfsuser/sm64 assets/title_screen/mario_head.json
```

The cursor and lettering use a uniform height-based canvas transform,
shared with mouse hit testing, so widescreen windows do not stretch them.
The face uses a rough, nonmetallic material with subdued specular response.

The runtime uses Godot meshes and weighted joint matrices for display.
Simulation stays at 30 Hz; rendered joint transforms interpolate between
the last two complete ticks at display refresh rate. Face deformation,
grabs, star positions, and their lighting share the same interpolated pose.
Entry resets the history, and frame/sequence wraps blend poses rather than
interpolating unrelated animation frame numbers. The
animation controller is translated from `src/goddard/shape_helper.c`:
regular initialization, five nod cycles, cursor-follow/drag states, and the
dizzy sequence's switch at frame 166 to normal frame 69. Grabber groups,
restoring force, damping, and R-trigger freeze come from `joints.c`.
Each mouse-pulled region also has a bounded ellipsoid (separate ears, cap,
nose, jaw, and lip-corner limits), added by the port to prevent unlimited
stretching. The release flag stays pending while R pins a region: releasing
A without R plays the release sound, and releasing A with R defers it until
R is released. Releasing R first waits for A. Recovery triggers the sound
once, even if multiple pinned regions are released together. Mouse
or the movement controls position the hand; left click/A grabs the face.
The two animated stars use the original tracks and eight-frame textures.
Their visible quads remain 128 native units wide/high even with 512-pixel
replacement textures. File select consumes the incoming white cover and
reveals its menu with the original sixteen-frame fade from white.
The stars supply white and red directional lighting, aimed from their
animated positions toward the head, matching the normalized light vectors
in `draw_objects.c:Proc8017A980`. They replace the stationary key light and
have no distance attenuation. Lighting/rasterization use Godot rather than
the N64 display-list renderer.

The 12 background tiles and the delayed game-over replacement order come
from `src/menu/intro_geo.c`. Music variation, greeting/game-over voices,
20-frame star reveal, Start exit, and the idle timer follow `title_screen.c`
and `levels/intro/script.c`. The gameplay demo player is absent from this
port: at the 800-frame idle trigger, the empty list returns through the
splash, then the regular head. This is an explicit empty-list fallback;
it does not claim to play the decomp's recorded gameplay demos.

`CustomGlobals.session_lives` survives scene replacement. Loading course
progress never loads a lives value from disk. Selecting a file initializes
four lives, matching `init_mario_from_save_file` in `src/game/mario.c`.
Following `level_update.c`, a death warp tests for zero before ejection;
the normal death-exit landing subtracts one life, matching the four native
cutscene actions in `mario_actions_cutscene.c`. A zero-life death reloads
pending save progress and enters the dizzy title with the normal warp
fade. Explicit secret-course warp-floor returns preserve lives.

Locked cap boxes own their outline/mark display, remain intangible, and
select their cap's color (the fourth outline branch is yellow, not an
empty-state flag). Detached legacy displays are hidden. Matching switches
restore the solid mesh/collision; breaking hides the whole display, and
respawn restores home position on action 2 timer zero after action 5's
`timer > 300`, as in `exclamation_box.inc.c`.

Regression scenes: `box_behavior_regression`, `caps_water_cannon_regression`,
`death_plane_regression`, `title_lives_regression`, and `game_over_regression`.
`file_select_regression.gd` runs with `--script`. Set `XDG_DATA_HOME` to an
isolated `/tmp` directory for tests that write save fixtures. Optional
`-- --capture-title` and `-- --capture-caps` flags on the respective tests
save rendered screenshots under `/tmp` when using a display renderer.

Choosing a file now explicitly enlarges its tile during the sixteen-tick
flip. The orthographic menu camera cannot magnify objects moving toward it,
so the port uses the reciprocal-depth growth curve of the decomp's linear
forward motion. The final scale covers the viewport, with the grown tile
kept ahead of the near plane, before the white exit fade begins.
