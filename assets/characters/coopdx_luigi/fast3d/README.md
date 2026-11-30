# Coop Deluxe Luigi Fast3D source

`model.inc.c` and `geo.inc.c` are the two files supplied by the user from
Coop Deluxe. They are staged here unchanged for the native libsm64 import.
The seven `custom_luigi_*.rgba16.png` textures came from the user's local
`sm64coopdx` checkout.

`scripts/native/prepare_coopdx_luigi_fast3d.py` adapts these sources for the
local libsm64 renderer during `build_libsm64_carry.py`: ROM vertex references
are resolved from Mario's source geometry, Luigi's geo is attached to the
Mario animation and hand-state helpers, and the seven custom textures are
placed in atlas cells 11–17. The native selector is exposed through
`LibSM64.set_use_luigi_model()`; the player uses it instead of the GLB overlay
when the extension provides the method.

The source's extra Fast3D combine/light commands are still represented through
the project's geometry adapter. Gameplay should be visually checked in the
Godot project after rebuilding the Linux extension.
