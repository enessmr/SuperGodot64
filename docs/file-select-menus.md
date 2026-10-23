# File-select Copy, Score and Erase

Reference: `/home/lfsuser/sm64/src/menu/file_select.c` (US behavior),
`src/game/save_file.c` (`save_file_copy`, `save_file_erase`, coin-score ages).

`assets/file_select/file_select_menus.gd` adds the three colored menu buttons,
submenu crosslinks and Return, using the existing file tiles, original wood
textures and menu font. Text and the cursor use uniform height-based scaling.
The existing 16-tick tile flip opens a submenu or score sheet; the score sheet
returns through the reverse flip. The orthographic Godot scene explicitly scales
the selected tile to reproduce the original perspective enlargement.

Copy selects an occupied source, then an empty destination. Clicking the source
again cancels. Occupied destinations and empty sources leave save data unchanged;
a full set of occupied files reports NO EMPTY FILE. Completion holds for 31 ticks
before returning to source selection. Erase selects an occupied file, then asks
SURE? YES NO. Only Yes erases; No or clicking the source cancels. The source zoom,
error/destination pulse, message fades and confirmation/completion sounds follow
the native phases. The menu calls it ERASE, as the decomp does.

Score displays all 15 course rows, act-star counts, a separate 100-coin-star badge,
castle secret stars and total stars. A/left-click switches MY SCORE and HI SCORE;
B/right-click or Start returns to the file list. High scores ignore courses with
no collected stars and resolve ties in favor of the older record. A small separate
menu metadata file persists the decomp's four per-course score ages. Copy and
erase make the destination the newest record, without changing the copied score.
Saving an improved course coin record updates its age.

SaveManager copies the entire committed dictionary, including unlocks and future
save fields. It refuses to overwrite an occupied destination. Erase writes the
existing empty-record format and clears a matching active cache/pending save.
Live-session lives and main-menu game entry keep their existing behavior.

Validation uses isolated `XDG_DATA_HOME` directories in `/tmp` so player files
are untouched:

- `tests/file_select_menus_regression.gd`: source/destination validation, cancel,
  full files, complete save copy, erase confirmation and cache, tile visuals,
  score navigation, act/coin-star separation, high-score ties and age persistence.
- `tests/file_select_regression.gd`: existing keyboard/mouse picking, selected
  tile enlargement, fade and castle entry.
- Run the submenu script with `-- --capture-menus` in a rendering Godot session
  to capture the main menu and score page in `/tmp/file-menu-*.png`.

## Visual accuracy pass

The first UI implementation used one small font throughout and attached captions
above or inside the tiles. The corrected renderer follows the distinct native
print paths: 16x16 colored HUD glyphs for headings/NEW/star totals, 8x16 dialog
glyphs for button captions/messages, and 8x8 menu glyphs for names/score rows.
`scripts/assets/extract_file_select.py` reproduces these atlases, original symbol
glyphs, and both 32x32 file-select hand states from the extracted local decomp.
The menu hand is separate from Goddard's title-screen hand.

Tiles follow the decomp's `check_clicked_button` projection and main/submenu
positions inside a centered 320x240 coordinate system. File names and star counts
sit to the right of portraits. Navigation captions sit below their tiles. The
main menu includes all four colored buttons; Stereo/Mono/Headset choices persist
in `menu_sound.cfg`. When the extension lacks native `set_sound_mode`, a single
persistent output-bus stereo effect provides mono/stereo/headset separation;
this fallback does not reproduce the native mixer's per-voice panning tables.

Score sheets use the file tile's dark-stone back, native small monochrome symbols,
and Mario-face record-owner symbols. Submenu Return shrinks the colored parent
back to its main-menu position; crosslinks shrink the previous parent before
growing the next. Text fades in over the native 25 ticks after a flip and is
suppressed during it. Reverse flips use the native opposite pitch direction.
Regression coverage also checks 4:3 and wide-window placement, font metrics,
hand sizes, sound choices and reverse transitions.

Opened boxes fit the actual camera viewport independently on X and Y rather than
using a uniform cover scale. Their final aspect therefore matches 4:3, 16:9, or
ultrawide windows without cropping an oversized box. The same fit is used for
reverse transitions and full-screen menu backgrounds; closed tiles retain their
native proportions. The fit is recalculated during animation if the window is
resized. Regression checks project the opened mesh bounds onto each viewport and
verify both its extent and aspect, then check that closing restores its transform.
