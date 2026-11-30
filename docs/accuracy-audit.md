# Accuracy audit — 2026-10-23

Interpolation reference: a local Render96ex checkout, specifically
`src/game/rendering_graph_node.c` and `src/engine/math_util.c`.

Verified corrections:

- `mtxf_scale_vec3f` scales object-axis columns. The visual interpolator now
  reconstructs rotated nonuniform scale with `Basis.scaled_local`, preserving
  the native rotation and scale independently. Added unequal-axis regression
  cases at the endpoints and midpoint.
- Render96 invalidates object interpolation timestamps outside the rendered
  view. The shared history now discards hidden poses when a visual reappears,
  including visibility inherited from its parents. Added a hide/move/show test.
  Godot frustum culling is not explicitly tracked by this helper.
- The castle grounds moat entry surface was 2.829548 metres below the actual
  landing floor. Raised the authored surface to put its top at Y=-18.15.
  The existing startup regression verifies native landing, the twenty-tick
  star wipe, loading VCUTM, and its airborne entrance action.

Validation: all 67 `tests/*regression.tscn` scenes passed across the broad run
and targeted reruns. Use a temporary `XDG_DATA_HOME` for save-writing tests.
The audio buffering regression passed with PulseAudio access; the headless
default audio run failed its stall timing assertion. Koopa's full 105-check
regression needs more than the broad runner's thirty-second timeout and passed
with a longer allowance, as well as with `--fixed-fps 60`.

These checks cover the existing regression suite and the corrections above;
they do not establish complete visual or gameplay parity for every level.
