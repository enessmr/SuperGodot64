# SM64 dialogs and Toad conversations

Stand near a Toad, face it, and press Mario's configured B action to talk.
A or B advances pages and closes the last page. `ui_accept` also advances.
Conversation input uses the Input Map, including exported overrides on Mario.
Each Toad can override `talk_action`; an empty value uses Mario's B action.

The three Toads in the castle's first-floor scene use their original US messages:
133 (castle welcome), 134, and 135. The shared Toad scene defaults to 133.
Inspector settings include `dialog_id`, `custom_message`, `talk_distance`, and
`interaction_enabled`. Credits Toads do not start conversations. The closest
eligible Toad claims the talk input; airborne Mario and active cutscenes cannot
start a Toad conversation. Both characters turn toward each other, and Toad
resumes its standing behavior after closing.

The dialog overlay draws directly in the window canvas, using the original
coordinate system only as a layout reference. It uses the original
lowercase/uppercase bitmap glyphs and widths, native controller-button symbols,
translucent black box, rotating opening and closing, page arrows, and vertical
page scrolling. Its state machine runs at 30 Hz: twelve opening frames, eight
scrolling frames, and nine closing frames. Original messages retain their
explicit line and page breaks. Custom text wraps to the native box width,
including long words. A shared layout measures actual glyph extents, adds
consistent text padding and a dedicated arrow footer, and clamps the box inside
the window. The last page uses its remaining lines instead of empty page slots.
There is no typewriter delay; each page is shown at once.

Mario's simulation pauses while the overlay is open; the scene, animation,
and native audio player continue. One dialog owns Mario at a time. Closing or
removing the overlay restores the previous action and play mode, including an
existing pause. Conversation callbacks are `conversation_started` and
`conversation_finished` on Toad; the reusable overlay retains its `closed` signal.
Cannon Buddy and cap-switch messages use the same overlay.

```gdscript
var dialog = preload("res://assets/sm64_dialog.gd").new()
add_child(dialog)
dialog.show_dialog(mario, 133) # Original message and native layout.
# Or: dialog.show_message(mario, "Hello! Press [A] or [B] to continue.")
dialog.closed.connect(on_conversation_finished)
```

`show_dialog` and `show_message` return whether they acquired the player. Add
the overlay to the tree before calling either method. `show_message` accepts
an optional dictionary with `lines`, `left`, and `top`; `top` is the native
bottom-origin screen coordinate (200 places the text near the screen top).

All 170 US messages and the font atlas are reproducible locally:

```sh
python3 scripts/assets/extract_dialogs.py /path/to/sm64
```

The source checkout must already have its textures extracted from the user's
ROM. No runtime ROM text extraction is required. Tests are
`res://tests/dialog_regression.tscn` and `res://tests/toad_castle_regression.tscn`;
run with isolated `XDG_DATA_HOME` under `/tmp` to protect player saves.
