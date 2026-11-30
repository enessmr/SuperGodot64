# Mobile screen-space lighting

`mobile_screen_space.tres` is one `CompositorEffect` attached to gameplay environments. It schedules three independent half-resolution raster shaders and one full-resolution composite:

| Pass | Shader | Controls |
| --- | --- | --- |
| Ambient occlusion | `ssao.glsl` | `ssao_enabled`, strength, radius, bias, sample count |
| Indirect light | `ssil.glsl` | `ssil_enabled`, strength, radius, maximum added light, sample count |
| Reflections | `ssr.glsl` | `ssr_enabled`, strength, ray distance, thickness, step count |
| Blend | `composite.glsl` | `resolution_scale` |

The `*_enabled` properties skip the corresponding shader draw entirely. If all three are off, the compositor skips resource setup and blending too. A zero strength also skips its pass. SSR's extra material roughness viewport is created only while SSR is enabled and stops updating when SSR is turned off. SSAO and SSIL need no second viewport. The effect requests neither motion vectors nor the normal/roughness prepass.

SSIL and SSR start disabled. SSIL uses current-frame color on Mobile; unlike Godot's Forward+ implementation, it has no reprojected, filtered previous-frame color. Its emitter-normal and depth-edge checks reduce character-shaped color leaks, but turn it on only when you want diffuse color bleed. The scene's native SSR/SSIL/SSAO flags are synchronized with these switches for desktop rendering, so an off switch does not leave a second built-in effect running.

These shaders adapt the radius falloff and horizon test from [Godot's SSAO shader](https://github.com/godotengine/godot/blob/master/servers/rendering/renderer_rd/shaders/effects/ssao.glsl), luminance compressed gathering from [Godot's SSIL shader](https://github.com/godotengine/godot/blob/master/servers/rendering/renderer_rd/shaders/effects/ssil.glsl), and roughness rejection and hit confidence from [Godot's SSR shader](https://github.com/godotengine/godot/blob/master/servers/rendering/renderer_rd/shaders/effects/screen_space_reflection.glsl). They use reconstructed normals from resolved reverse-Z depth because the Mobile renderer does not expose the same buffers as Forward+. They are simplified ports, so their image will differ from Forward+.

The composite uses the scene depth for a depth-aware 2×2 upscale. SSIL subtracts locally sampled scene color and clamps added light; SSR compresses bright samples and fades uncertain hits. These limits prevent the previous overexposure. All three shaders read only current on-screen geometry. `resolution_scale` can lower their resolution and cost; it does not reduce the cost of the main 3D scene.

## Depth and transparency

The effect runs at `PRE_TRANSPARENT`, on opaque color and resolved depth. Alpha-blended particles, trails, water and glass are drawn afterward, so lighting sampled from geometry behind them is not painted over them. Fully transparent surfaces still cannot supply screen-space occlusion or reflection hits without writing depth.

The composite upscales using reconstructed view-space distance rather than raw reverse-Z differences. Its push constants share `_pass_constants` with the effect passes. Roughness/depth masks use nearest sampling to avoid inventing blended depths at material boundaries.

Nearest depth values are reconstructed at their full-resolution texel centers, including samples taken by the lower-resolution passes. This prevents false self-occlusion bands on planar surfaces. Degenerate reconstructed normals return neutral lighting instead of NaNs.

`tests/mobile_screen_space_depth_regression.tscn` is a rendered regression scene (run with Mobile/Vulkan). It checks that AO affects opaque corners, preserves an alpha-rendered foreground panel, and leaves a distant flat-floor region free of self-occlusion striping.
