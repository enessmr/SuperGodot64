# Mario hand poses

The Linux native runtime and debug/release Godot bindings expose persistent,
per-Mario hand overrides. The carry patch is included in the rebuilt runtime.

Set the high-level property, including before Mario is created:

```gdscript
mario.hand_state = LibSM64.MARIO_HAND_PEACE_SIGN
mario.hand_state = LibSM64.MARIO_HAND_AUTOMATIC # restore action-controlled hands
```

The native API is `LibSM64.set_mario_hand_state(mario.id, pose)`;
`LibSM64.get_mario_hand_state(mario.id)` returns the current actual pose.
Values: automatic -1, fists 0, open 1, peace 2, holding cap 3,
holding wing cap 4, right open 5. The override is applied after Mario's action
logic and before mesh generation. Changing the property skips geometry blending
for one tick, since the hand meshes have different topology.

Restart the editor and game after replacing the libraries.

## Rebuild

Clone Brawmario/libsm64-godot recursively at
`7d7be1e28ba67b10a506dc25ae82f79ce6ed7c27` (the native submodule is
`fd11813208272b4271d92bd92feb8f3fdbe61be5`). With Python, SCons, make,
a C compiler and Clang installed:

```sh
python3 scripts/native/build_libsm64_hands.py /path/to/libsm64-godot /home/lfsuser/sm64
```

The builder applies the native and binding patches, imports Mario geometry from the local
decomp, compiles the native runtime and both Linux binding targets, and installs
them using atomic file replacement. Existing source changes are preserved;
incompatible patches fail rather than resetting the checkout.

Windows, macOS and Web bindings have not been updated with this API. This host's
Windows C++ cross compiler fails in its own cstdlib headers on quick_exit and
at_quick_exit, so the existing Windows binaries were retained.

Run `res://tests/mario_hand_regression.tscn` to check persistence, actual mesh
changes, automatic restoration, per-instance isolation and geometry interpolation.

## Combined cap rendering

The native cap display-list patch removes the generated N64 alpha commands from
the geometry adapter and removes its unconditional first-list skip. When Mario
holds the Metal Vanish Wing Cap, layer sorting puts wing geometry before the
alpha list. The old skip dropped those wings and interpreted the N64 state list
as adapter commands, reading beyond the buffer until it hung or crashed.
Godot materials continue to handle opacity and the unused metal wing textures.

The adapter tracks `G_TEXTURE_GEN` for the metal body. SM64 ignores the model's
regular face UVs in that mode; the adapter emits the transparent atlas sentinel
so Godot's metal material supplies reflections without a second flat texture
overlay. Wing lists retain explicit UVs and restore the body reflection state
afterward. The cap visual regression checks that metal body/face vertices do
not sample the atlas while the wing vertices still address their texture cells.

The binding also checks vertex counts and UV layouts before interpolation.
Cap/hand transitions use the current mesh when layouts differ; movement between
matching layouts still interpolates. This prevents textures stretching across
unrelated vertices, including transitions with equal vertex counts.

`res://tests/cap_combination_regression.tscn` runs every pickup order through the
actual cap animation with audio mixing. It checks mesh transitions and ordinary
interpolation over 2,700 native ticks. `res://tests/cap_render_stress.tscn` also runs
the real Bob-omb Battlefield scene with audio, cap pickups and MVWC movement.
Run the latter with a real rendering driver to cover rendering stalls; it writes
screenshots to `/tmp/cap-render-*.png`. Use a temporary `XDG_DATA_HOME` for tests
so the ROM cache and saves remain separate from gameplay.
