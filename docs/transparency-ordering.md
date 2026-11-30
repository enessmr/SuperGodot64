# Transparency ordering

The [Godot WOIT fork](https://github.com/enessmr/godot-WOIT) adds **Rendering > Transparency > Ordering (Mobile)**. SG64 sets it to **Weighted Order-Independent** in `project.godot`. Set it to **Sorted (Legacy)** to compare with stock Mobile rendering. Restart the project after changing it.

Weighted mode accumulates intersecting, ordinary alpha-mixed 3D surfaces without relying on their object sort order, then composites them over the opaque scene. It is approximate, not exact per-pixel sorting, and uses two extra render targets and passes. Custom additive, subtractive, multiplicative, screen-reading, depth-prepass, and stencil materials retain legacy ordering. Reflection probes, multiview, and 3D MSAA also use legacy rendering.

Build and run the Godot WOIT fork for this setting; stock Godot does not implement it.
