# US SM64 star select

`assets/star_select.tscn` renders its camera, star meshes and canvas directly in
the main window at its current resolution. There is no SubViewport, viewport
texture, or low-resolution render target. It retains the 45-degree perspective
camera at native (0, 0, 1000), white background, original wooden COURSE medallion,
bitmap fonts and star geometry. The UI uses the original coordinate system as a
layout reference and keeps its proportions as the window resizes. Portrait
windows adjust the camera projection to match the UI; widescreen windows use
the full white background. The white transition covers the entire window. Course text, act text, mission numbers,
HUD digits and the coin record use the original US positions and character
advances, including the menu font's four-pixel spaces versus its centering
function's five-pixel spaces.

The implementation follows `src/menu/star_select.c`,
`handle_menu_scrolling()` in `src/game/ingame_menu.c` and the menu level script:

- Reveal collected missions and the next uncollected mission. Uncollected holes
  before later completed missions appear blue but cannot be selected.
- Initially select the first missing mission, or the last mission when complete.
- Apply native star coordinates, grow/shrink by 0.1 per frame up to 1.3, and rotate
  the selected star by 0x800 per 30 Hz frame. Other mission stars face forward.
- Draw and rotate the collected 100-coin star at native (370, 24, -300), scale 0.8.
- Match the horizontal stick threshold, bounded selection, initial hold delay
  and subsequent repeats. Movement and confirmation all use Input Map actions,
  exported under Menu Actions. A, B and Start confirm, as in the US game.
- Use the 16-frame white entrance, star-select music, greater-than-ten-frame
  confirmation delay, native selection/confirmation sounds and 16-frame exit.
- Preserve the native loaded-act clamp at the first missing mission, including
  when choosing a later collected mission.

Course names, mission names, mission count and IDs still come from the painting's
exported data through CustomGlobals. Native names provide defaults for standard
courses. Saved progress is evaluated in authored mission order, without sorting
arbitrary IDs. The coin badge defaults to save ID 7; when that ID is an authored
mission, it is treated as a mission rather than duplicated as a badge. The badge
ID can be changed or disabled on the star-select scene.

SaveManager stores a per-course maximum coin score when Mario collects a star.
Older saves without this data simply omit MY SCORE until a record is earned.
Existing star data and other save fields remain intact.

The dedicated star mesh uses the original display-list vertices, normals,
triangles, 0.25 geo scale, eye texture and environment-mapped gold surface.
Blue stars use the original light colors and alpha 120. Their blend against the
white menu background is precomposed in display color space so Godot's linear
Forward+ renderer doesn't wash them out. This is a Godot rendering of the native
assets and behavior; N64 RDP rasterization and hardware filtering are not emulated.

Regenerate source assets from an extracted US decomp with Pillow installed:

```sh
python3 scripts/assets/extract_star_select.py /path/to/sm64
```

No ROM is bundled by this extractor. The runtime uses the project's existing ROM
loading and native audio path. The data records source revision
`9921382a68bb0c865e5e45eb594d9c64db59b1af`.

`tests/star_select_regression.tscn` exercises all 64 six-mission progress masks,
custom IDs, native coordinates, animation, timing, action remapping, coin records
and a real scene transition. Run with isolated XDG_DATA_HOME under /tmp. Append
`-- --capture` with a rendered display to save `/tmp/sm64-star-select.png`.
`tests/painting_entry_regression.tscn` and `tests/star_save_regression.tscn` cover
actual painting entry and collection/save integration.
